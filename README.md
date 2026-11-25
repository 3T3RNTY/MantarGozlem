# MantarGozlem

Offline mushroom identification: take a photo and get the possible species (a calibrated
prediction set, not a single guess), with edibility warnings, how common each species is,
lookalikes and links. It runs entirely on the phone, since there's usually no signal in the forest.

> **Never eat a wild mushroom based on an app.** MantarGozlem is a learning/portfolio project.

Status: ML pipeline v0 (teacher model + uncertainty + knowledge base). The Flutter app is not
started yet. See [docs/PLAN.md](docs/PLAN.md) for the full plan and [docs/RESULTS.md](docs/RESULTS.md)
for the current numbers.

## Repository layout

```
ml/                      Python package `mantar` + pipeline scripts (uv project)
  src/mantar/
    paths.py             data locations (MANTAR_DATA, default: <repo>/data)
    http.py              cached JSON API calls, resumable downloads
    gbif.py              GBIF taxonomy matching, occurrence counts, common names
    data.py              manifest/taxonomy loading, image Dataset
    models.py            backbones (BioCLIP 2) and the hierarchical classifier head
    metrics.py           accuracy, macro-F1, ECE, safety metrics
    uncertainty.py       temperature scaling, conformal sets (APS/RAPS), OOD scores
  scripts/               one script per pipeline step (see below)
  tests/
knowledge_base/
  edibility_overrides.csv  manual edibility review + caution notes (tracked)
  species.sqlite           generated offline knowledge base (tracked, so clones work as-is)
docs/                    plan, results
data/                    datasets, features, checkpoints (ignored, ~20 GB)
```

## Setup (Windows, NVIDIA GPU)

```powershell
py -m pip install --user uv
cd ml
py -m uv sync                                   # Python 3.12 + CUDA 13 PyTorch into ml/.venv
py -m uv run python scripts/check_env.py
```

## Pipeline

Run from `ml/` with `py -m uv run python scripts/<step>.py`:

| Step | Script | Output (under `data/` unless noted) |
|---|---|---|
| 1. Download | `download.py fungitastic --metadata --subset full`, `download.py inat2021`, `download.py coco` | `raw/` |
| 2. Merge datasets | `build_manifest.py` | `processed/manifest.parquet`, `taxonomy.parquet` |
| 3. Knowledge base | `build_kb.py` | `knowledge_base/species.sqlite` |
| 4. Teacher embeddings | `extract_features.py` (~80 min on an RTX 4060) | `features/bioclip2/feats.npy` |
| 5. Classifier head | `train_head.py --hidden 2048 --dropout 0.3` (~1 min) | `checkpoints/head_*.pt`, results JSON |
| 6. Uncertainty | `eval_uncertainty.py --head head_bioclip2_mlp2048` | calibration / conformal / OOD JSON |

Tests and lint: `py -m uv run pytest` and `py -m uv run ruff check .`

## Data & licenses

FungiTastic (CC BY-SA), iNaturalist 2021 (per-image CC licenses), COCO (CC BY), GBIF, Wikidata
(CC0) and Wikipedia (CC BY-SA). Non-commercial use only; attributions will be listed in the app.
