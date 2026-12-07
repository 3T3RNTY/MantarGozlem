"""Extract frozen image embeddings for every manifest row (run once, reused by all heads).

Writes $MANTAR_DATA/features/<name>/feats.npy (float16, row-aligned with manifest.parquet) and
a progress file, so an interrupted run resumes where it stopped.

Example:
    uv run python scripts/extract_features.py                      # BioCLIP 2 (ViT-L/14)
    uv run python scripts/extract_features.py --batch-size 128 --workers 8
    uv run python scripts/extract_features.py --manifest extra   # add_extra_data.py images
"""

import argparse
import json

import numpy as np
import pandas as pd
import torch
from torch.utils.data import DataLoader, Subset
from tqdm import tqdm

from mantar.data import ManifestDataset, load_manifest
from mantar.models import BACKBONES, load_backbone
from mantar.paths import FEATURES, PROCESSED


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    p.add_argument("--model", choices=BACKBONES, default="bioclip2")
    p.add_argument("--batch-size", type=int, default=128)
    p.add_argument("--workers", type=int, default=4, help="each costs ~2 GB Windows commit")
    p.add_argument("--save-every", type=int, default=50, help="batches between progress saves")
    p.add_argument(
        "--manifest",
        choices=["main", "extra"],
        default="main",
        help="extra = processed/extra_manifest.parquet -> extra_feats.npy",
    )
    args = p.parse_args()

    model, preprocess = load_backbone(args.model)
    model = model.cuda().half()

    prefix = "" if args.manifest == "main" else "extra_"
    if args.manifest == "main":
        df = load_manifest()
    else:
        df = pd.read_parquet(PROCESSED / "extra_manifest.parquet")
    out_dir = FEATURES / args.model
    out_dir.mkdir(parents=True, exist_ok=True)
    feats_path = out_dir / f"{prefix}feats.npy"
    progress_path = out_dir / f"{prefix}progress.json"

    with torch.no_grad():
        dim = model.encode_image(torch.zeros(1, 3, 224, 224, device="cuda").half()).shape[1]
    start = 0
    if feats_path.exists() and progress_path.exists():
        feats = np.load(feats_path, mmap_mode="r+")
        assert feats.shape == (len(df), dim), "manifest changed - delete the features dir"
        start = json.loads(progress_path.read_text())["done"]
    else:
        feats = np.lib.format.open_memmap(feats_path, "w+", np.float16, (len(df), dim))
    print(f"{args.model}: {len(df)} images, dim {dim}, resuming at {start}")

    ds = Subset(ManifestDataset(df, preprocess), range(start, len(df)))
    loader = DataLoader(
        ds, args.batch_size, num_workers=args.workers, pin_memory=True, persistent_workers=True
    )
    pos = start
    with torch.no_grad():
        for b, (img, *_) in enumerate(tqdm(loader, desc="embed")):
            emb = model.encode_image(img.cuda(non_blocking=True).half())
            feats[pos : pos + len(emb)] = emb.cpu().numpy()
            pos += len(emb)
            if (b + 1) % args.save_every == 0:
                feats.flush()
                progress_path.write_text(json.dumps({"done": pos}))
    feats.flush()
    progress_path.write_text(json.dumps({"done": pos, "complete": True}))
    print(f"wrote {feats_path}")


if __name__ == "__main__":
    main()
