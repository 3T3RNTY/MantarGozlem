#!/usr/bin/env bash
# Retrain the mobile student and re-export everything the app needs, unattended (overnight):
#   1 throughput benchmark -> epoch count     4 calibration + app rules (multi-photo, month)
#   2 student training                         5 visual-trait thresholds for the new student
#   3 test-time-view embeddings + gate         6 LiteRT export (WSL) + knowledge base
# Needs the data steps of the README pipeline done once (manifest, teacher embeddings, extra
# images, trait labels, reference photos). Training gets as many epochs (max 30) as fit in $HOURS.
#
# Run from Git Bash (not WSL's bash.exe) in the repo root, with the GPU to itself: no games or
# Steam (they take VRAM), no Gradle build, no second torch process (16 GB RAM machines hit the
# Windows commit limit):
#   STUDENT=student_mnv4m_v2 bash ml/scripts/overnight.sh
#   STUDENT=student_mnv4m_v2 HOURS=6 bash ml/scripts/overnight.sh
#
# Progress: runs/<student>_status.txt; each step logs to runs/<student>_<step>.log.
# Re-running the same command resumes: finished steps (runs/<student>_done.txt) are skipped and
# training continues from its last epoch checkpoint, with the epoch count fixed in
# runs/<student>_epochs.txt (the learning-rate schedule depends on it). Delete both to start over.
set -euo pipefail
case "$(uname -s)" in
  MINGW* | MSYS*) ;;
  *) echo "Run this from Git Bash, not WSL bash" >&2; exit 1 ;;
esac
cd "$(dirname "$0")/.."
PY=${PY:-.venv/Scripts/python.exe}  # overridable for a dry run with stand-in commands
HOURS=${HOURS:-8}
STUDENT=${STUDENT:?set STUDENT=<checkpoint name>, e.g. STUDENT=student_mnv4m_v2}
LOG=../runs
mkdir -p "$LOG"
L="$LOG/$STUDENT"
DONE="${L}_done.txt"
step() { echo "$(date '+%m-%d %H:%M') $1" | tee -a "${L}_status.txt"; }
# todo N "description": true if step N still has to run (and logs it), false if already done.
todo() {
  if grep -qx "$1" "$DONE" 2>/dev/null; then step "$1 already done, skipped"; return 1; fi
  step "$1 $2"
}
ok() { echo "$1" >> "$DONE"; }
trap 'step "FAILED (see the last log)"' ERR

if todo 1/6 "throughput benchmark at 256 px"; then
  $PY scripts/train_student.py --size 256 --extra --workers 5 --max-steps 300 \
    --name "${STUDENT}_bench" > "${L}_bench.log" 2>&1
  MIN_PER_EPOCH=$(grep -o -E '[0-9]+ min/epoch' "${L}_bench.log" | grep -o -E '^[0-9]+')
  # +3 min per epoch for evaluation and checkpoints, 75 min kept for the steps after training.
  EPOCHS=$(( (HOURS * 60 - 75) / (MIN_PER_EPOCH + 3) ))
  EPOCHS=$(( EPOCHS > 30 ? 30 : EPOCHS ))
  echo "$EPOCHS" > "${L}_epochs.txt"
  ok 1/6
fi
EPOCHS=$(cat "${L}_epochs.txt")
if todo 2/6 "train $STUDENT: $EPOCHS epochs (resumes from the last checkpoint)"; then
  $PY scripts/train_student.py --size 256 --epochs "$EPOCHS" --extra --workers 5 \
    --name "$STUDENT" >> "${L}_train.log" 2>&1
  ok 2/6
fi

if todo 3/6 "test-time-view embeddings + mushroom gate"; then
  $PY scripts/tune_inference.py embed --student "$STUDENT" > "${L}_embed.log" 2>&1
  $PY scripts/tune_inference.py evaluate > "${L}_evaluate.log" 2>&1
  ok 3/6
fi
if todo 4/6 "calibration + app rules"; then
  $PY scripts/export_student.py calibrate --student "$STUDENT" --tau 0.5 \
    --views center flip full --gate-keep 0.99 > "${L}_calibrate.log" 2>&1
  # calibrate rewrites model_meta.json: re-add the multi-photo temperatures and the month prior.
  { $PY scripts/app_rules.py cache && $PY scripts/app_rules.py multiphoto --write &&
    $PY scripts/app_rules.py month --write && $PY scripts/app_rules.py safety; } \
    > "${L}_app_rules.log" 2>&1
  ok 4/6
fi
if todo 5/6 "visual-trait thresholds for the new student"; then
  CUDA_VISIBLE_DEVICES= $PY scripts/train_traits.py train > "${L}_traits.log" 2>&1
  ok 5/6
fi
if todo 6/6 "LiteRT export (WSL, CPU) + knowledge base"; then
  WIN=$(pwd -W)  # C:/.../ml -> /mnt/c/.../ml
  WSL_DIR="/mnt/$(echo "${WIN:0:1}" | tr '[:upper:]' '[:lower:]')${WIN:2}"
  wsl -d Ubuntu -- bash -c "cd '$WSL_DIR' && \
    PYTHONPATH=src ~/.venvs/mantar-export/bin/python scripts/export_student.py litert" \
    > "${L}_export.log" 2>&1
  $PY scripts/build_kb.py > "${L}_kb.log" 2>&1
  ok 6/6
fi
step "done"
