#!/usr/bin/env bash
# CPU-only environment for the LiteRT export (litert-torch has no Windows wheels).
# Training stays on Windows; this env only runs `export_student.py litert`.
#
# Usage (from Windows):
#   wsl -d Ubuntu -- bash /mnt/c/<...>/MantarGozlem/ml/scripts/setup_export_wsl.sh
# Then:
#   wsl -d Ubuntu -- bash -lc 'cd /mnt/c/<...>/MantarGozlem/ml && \
#       PYTHONPATH=src ~/.venvs/mantar-export/bin/python scripts/export_student.py litert'
set -euo pipefail

export PATH="$HOME/.local/bin:$PATH"
if ! command -v uv >/dev/null; then
  curl -LsSf https://astral.sh/uv/install.sh | sh
fi

VENV="$HOME/.venvs/mantar-export"
[ -d "$VENV" ] || uv venv --python 3.12 "$VENV"
export VIRTUAL_ENV="$VENV"

uv pip install --index-url https://download.pytorch.org/whl/cpu torch torchvision
# jax 0.12 emits StableHLO ops (fma) that litert-torch 0.10's converter rejects.
uv pip install litert-torch "jax~=0.11.0" "jaxlib~=0.11.0" timm pandas pyarrow scikit-learn tqdm pillow

"$VENV/bin/python" - <<'EOF'
import importlib
for m in ("torch", "torchvision", "timm", "litert_torch"):
    mod = importlib.import_module(m)
    print(f"{m:14s} {getattr(mod, '__version__', 'ok')}")
EOF
