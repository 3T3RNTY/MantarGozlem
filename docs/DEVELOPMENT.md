# Development guide

Practical notes for working on MantarGozlem. Start with the [README](../README.md) for setup and
[ARCHITECTURE.md](ARCHITECTURE.md) for how the parts fit together.

## Environments

| Part | Where it runs | Notes |
|---|---|---|
| Training, evaluation, knowledge base | Windows, native (not WSL) | `ml/.venv` from `uv sync`; PyTorch with CUDA 13. WSL can't read the ~650k images on `/mnt/c` fast enough |
| LiteRT export | WSL Ubuntu, CPU only | `litert-torch` has no Windows build. One-time setup: `wsl -d Ubuntu -- bash /mnt/c/<repo>/ml/scripts/setup_export_wsl.sh` |
| App | Flutter 3.47+, Android | `app/`; any machine with the Android SDK |

`uv` may not be on `PATH`; `py -m uv ...` or `ml/.venv/Scripts/python.exe` work everywhere.
`data/` can live elsewhere: set `MANTAR_DATA`, or make `data/` a directory junction.

## Retraining the student

`STUDENT=<name> bash ml/scripts/overnight.sh` (Git Bash, repo root) runs everything after the
one-time data steps; see the script header. Use a new name for a new model
(`student_mnv4m_v2`), so the shipped checkpoint stays untouched. The same steps by hand, from `ml/`:

```powershell
py -m uv run python scripts/train_student.py --size 256 --epochs 13 --extra --name <name>
py -m uv run python scripts/tune_inference.py embed --student <name>   # cache 3 views per val/test image
py -m uv run python scripts/tune_inference.py evaluate                 # prior/view sweep + mushroom gate
py -m uv run python scripts/export_student.py calibrate --student <name> --tau 0.5 --views center flip full --gate-keep 0.99
py -m uv run python scripts/app_rules.py cache
py -m uv run python scripts/app_rules.py multiphoto --write            # temperature per photo count
py -m uv run python scripts/app_rules.py month --write                 # month prior
py -m uv run python scripts/app_rules.py safety                        # red/orange warning report
py -m uv run python scripts/train_traits.py train                      # trait thresholds for this student
wsl -d Ubuntu -- bash -c "cd /mnt/c/<repo>/ml && PYTHONPATH=src ~/.venvs/mantar-export/bin/python scripts/export_student.py litert"
py -m uv run python scripts/build_kb.py
```

`export_student.py calibrate` rewrites `data/exports/model_meta.json`, so the `app_rules.py
--write` steps must follow it, and `litert` must come last (it copies the meta into the app).

## Known pitfalls

- **GPU memory on Windows**: the driver doesn't fail when the 8 GB fill up; it silently pages
  into system RAM and training gets ~20x slower (GPU "100 %" busy at ~30 W). `train_student.py`
  caps PyTorch's cache (`--vram-fraction 0.9`) and empties it after each evaluation, and logs the
  peak memory per epoch. Close games and Steam before training (they hold VRAM). To check:
  `Get-Counter '\GPU Process Memory(*)\Shared Usage'`.
- **Windows commit limit** (16 GB RAM): every DataLoader worker loads the CUDA DLLs (~2 GB of
  commit). Keep `--workers` ≤ 6, evaluate in the main process, and don't run Gradle or a second
  torch process during training. Symptoms: WinError 1455, odd CUDA OOMs.
- **Git Bash, not WSL bash**: `C:\Windows\System32\bash.exe` is WSL. `overnight.sh` refuses to
  run there.
- **WSL won't start** ("not enough system resources", HCS 0x800705aa): a stuck VM survives
  `wsl --shutdown`; reboot Windows.
- **LiteRT export**: keep `jax` at 0.11 with `litert-torch` 0.10 (pinned in
  `setup_export_wsl.sh`). The exported copy uses the tanh GELU (the converter can't lower erf).
  The app needs LiteRT ≥ 1.4.2 for INT8-weight models (flutter_litert 4.x bundles 2.x).
- **Class indices are fixed**: the head, the database, the photos and the app key on
  `class_idx`. Add training images through `add_extra_data.py`, never by rebuilding the manifest.

## Common tasks

**Change a safety or inference rule.** Implement it in `ml/scripts/app_rules.py` first and
measure it on the test set (`safety`, `multiphoto`, `month` report warning rates next to
accuracy), then mirror it in `app/lib/ml/assessment.dart` or `prediction.dart` with a unit test
in `app/test/`. Keep the two in sync: the Python version is the documentation of what the app does.

**Review species data.** Edit the CSVs in `knowledge_base/` and run `build_kb.py`:
- Edibility: change a value only when a source is clearly wrong; otherwise add a `note` and
  `note_tr` (every note needs both).
- Lookalikes: add `species,lookalike` pairs to `lookalikes.csv` (only well-documented confusions).
- Turkish names: fix `name_tr` and set `reviewed=yes`; leave `name_tr` empty to show English.
Re-run `app_rules.py safety` to see the effect on the warnings.

**Add a UI language.** Copy `app/lib/l10n/app_en.arb` to `app_<code>.arb`, translate, run
`flutter gen-l10n`, and add the language to `_LanguageMenu` in `identify_screen.dart` and to
`LanguageSelector`. Species names and summaries exist in English and Turkish only
(`Species.commonNames`, `Species.summary`).

**Change the launcher icon.** Edit and run `app/tool/make_launcher_icon.py` (uses Pillow from the
ml venv).

**Test on a phone.** `flutter test integration_test -d <device-id>` runs the bundled models
(prints latency) and checks every database row. It installs a debug build; uninstall a release
build first (different version codes), which also clears the app's settings. Latency varies
several-fold with the phone's power state; measure with the screen on.

**Build a release.** `flutter build apk --release --split-per-abi` →
`app/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk`.

## Conventions

- Python: `ruff check` and `ruff format` (line length 100), tests in `ml/tests/` (`pytest`).
  Each script starts with a docstring explaining what it does, its outputs and an example.
- Dart: `flutter analyze` clean, `dart format`, unit tests in `app/test/`.
- Line endings are LF in git (`.gitattributes`); `.ps1`/`.bat` stay CRLF.
- Large or regenerable files (datasets, checkpoints, `.tflite`, photos) stay out of git; the
  species database is the exception, so the encyclopedia works on a fresh clone.
- Results of every experiment that changed a decision go into `docs/RESULTS.md`.
