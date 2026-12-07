#!/usr/bin/env bash
# Unattended student pipeline: extra data -> student training -> calibration -> traits ->
# LiteRT export -> photos + knowledge base. Training gets as many epochs (max 30) as fit in
# $HOURS. Needs the GPU to itself: no games, no Gradle, no second torch process (16 GB RAM
# laptops hit the Windows commit limit). Run from Git Bash in the repo root:
#   bash ml/scripts/overnight.sh                     # HOURS=8 STUDENT=student_mnv4m_v1
#   HOURS=7 STUDENT=student_x bash ml/scripts/overnight.sh
# Progress: runs/<student>_status.txt; each step logs to runs/<student>_<step>.log.
set -euo pipefail
cd "$(dirname "$0")/.."
PY=.venv/Scripts/python.exe
HOURS=${HOURS:-8}
STUDENT=${STUDENT:-student_mnv4m_v1}
LOG=../runs
mkdir -p "$LOG"
L="$LOG/$STUDENT"
step() { echo "$(date '+%m-%d %H:%M') $1" | tee -a "${L}_status.txt"; }
trap 'step "FAILED (see the last log)"' ERR

step "1/9 teacher embeddings of the FGVCx images"
$PY scripts/extract_features.py --manifest extra > "${L}_extract.log" 2>&1
step "2/9 drop FGVCx duplicates of FungiTastic photos"
$PY scripts/add_extra_data.py dedupe > "${L}_dedupe.log" 2>&1
step "3/9 reference photos (now with FGVCx photographers)"
$PY scripts/build_photos.py > "${L}_photos.log" 2>&1

step "4/9 throughput benchmark at 256 px"
$PY scripts/train_student.py --size 256 --extra --workers 5 --max-steps 300 \
  --name "${STUDENT}_bench" > "${L}_bench.log" 2>&1
MIN_PER_EPOCH=$(grep -o -E '[0-9]+ min/epoch' "${L}_bench.log" | grep -o -E '^[0-9]+')
# +3 min per epoch for evaluation and checkpoints, 75 min kept for the steps after training.
EPOCHS=$(( (HOURS * 60 - 75) / (MIN_PER_EPOCH + 3) ))
EPOCHS=$(( EPOCHS > 30 ? 30 : EPOCHS ))
step "5/9 train $STUDENT: $EPOCHS epochs x ~$MIN_PER_EPOCH min"
$PY scripts/train_student.py --size 256 --epochs "$EPOCHS" --extra --workers 5 \
  --name "$STUDENT" > "${L}_train.log" 2>&1

step "6/9 test-time-view embeddings + mushroom gate"
$PY scripts/tune_inference.py embed --student "$STUDENT" > "${L}_embed.log" 2>&1
$PY scripts/tune_inference.py evaluate > "${L}_evaluate.log" 2>&1
step "7/9 calibration + test report"
$PY scripts/export_student.py calibrate --student "$STUDENT" --tau 0.5 \
  --views center flip full --gate-keep 0.99 > "${L}_calibrate.log" 2>&1
step "8/9 trait thresholds for the new student"
CUDA_VISIBLE_DEVICES= $PY scripts/train_traits.py train > "${L}_traits.log" 2>&1
step "9/9 LiteRT export (WSL, CPU) + knowledge base"
WIN=$(pwd -W)  # C:/.../ml -> /mnt/c/.../ml
WSL_DIR="/mnt/$(echo "${WIN:0:1}" | tr '[:upper:]' '[:lower:]')${WIN:2}"
wsl -d Ubuntu -- bash -c "cd '$WSL_DIR' && \
  PYTHONPATH=src ~/.venvs/mantar-export/bin/python scripts/export_student.py litert" \
  > "${L}_export.log" 2>&1
$PY scripts/build_kb.py > "${L}_kb.log" 2>&1
step "done"
