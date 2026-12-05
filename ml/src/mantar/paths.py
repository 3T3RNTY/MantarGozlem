"""Central data locations.

Datasets default to the git-ignored `data/` folder at the repo root (training runs natively on
Windows). Override the root with the MANTAR_DATA environment variable.
"""

import os
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[3]
DATA_ROOT = Path(os.environ.get("MANTAR_DATA", REPO_ROOT / "data"))

RAW = DATA_ROOT / "raw"  # untouched downloads
PROCESSED = DATA_ROOT / "processed"  # manifest, taxonomy
FEATURES = DATA_ROOT / "features"  # cached teacher embeddings
CHECKPOINTS = DATA_ROOT / "checkpoints"  # trained heads, logits, result JSONs
EXPORTS = DATA_ROOT / "exports"  # LiteRT / ONNX models for the app
STUDENT_VIEWS = CHECKPOINTS / "student_views"  # student embeddings per test-time view
HTTP_CACHE = DATA_ROOT / "cache" / "http"  # API responses (GBIF, Wikidata, Wikipedia)

KNOWLEDGE_BASE = REPO_ROOT / "knowledge_base"  # manual review inputs (tracked)
APP_ASSETS = REPO_ROOT / "app" / "assets"  # species.sqlite (tracked) + models/ (exported)


def ensure_dirs() -> None:
    for p in (RAW, PROCESSED, FEATURES, CHECKPOINTS, EXPORTS, HTTP_CACHE):
        p.mkdir(parents=True, exist_ok=True)
