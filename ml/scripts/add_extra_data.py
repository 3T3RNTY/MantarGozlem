"""Extra training images for the species the model already has (class indices stay fixed).

Rebuilding the manifest would renumber the classes and invalidate the head, the knowledge base and
the app, so extra datasets go into a separate, train-only manifest instead:

    prepare   FGVCx Fungi 2018 (train + val) -> names matched to GBIF species as in
              build_manifest.py, only species already in taxonomy.parquet, resized to 300 px short
              side like the FungiTastic release -> $MANTAR_DATA/processed/extra_manifest.parquet
    dedupe    FGVCx and FungiTastic both come from the Atlas of Danish Fungi, so many photos are the
              same picture at another resolution. Needs the teacher embeddings of the extra images
              (extract_features.py --manifest extra). An extra image is a duplicate when its
              cosine similarity to a training image of the same species is >= --threshold;
              duplicates get keep = False.

Examples:
    uv run python scripts/add_extra_data.py prepare
    uv run python scripts/extract_features.py --manifest extra
    uv run python scripts/add_extra_data.py dedupe
"""

import argparse
import json
from concurrent.futures import ProcessPoolExecutor

import numpy as np
import pandas as pd
import torch
import torch.nn.functional as F
from PIL import Image, ImageFile
from tqdm import tqdm

from mantar.data import load_manifest, load_taxonomy
from mantar.gbif import accepted_taxon, match_names
from mantar.paths import DATA_ROOT, FEATURES, PROCESSED, RAW

ImageFile.LOAD_TRUNCATED_IMAGES = True
FGVCX = RAW / "fgvcx2018"
EXTRA = PROCESSED / "extra_manifest.parquet"


def _resize(job: tuple[str, str]) -> bool:
    src, dst = job
    try:
        with Image.open(src) as im:
            im = im.convert("RGB")
            scale = 300 / min(im.size)
            if scale < 1:
                im = im.resize((round(im.width * scale), round(im.height * scale)), Image.BICUBIC)
            im.save(dst, quality=90)
        return True
    except OSError:
        return False


def prepare(args: argparse.Namespace) -> None:
    rows = []
    for fname in ("train.json", "val.json"):
        j = json.loads((FGVCX / fname).read_text(encoding="utf-8"))
        cats = {c["id"]: c["name"] for c in j["categories"]}
        images = {im["id"]: im for im in j["images"]}
        for a in j["annotations"]:
            im = images[a["image_id"]]
            rows.append(
                {
                    "orig_path": im["file_name"],
                    "name": cats[a["category_id"]],
                    "rights_holder": im.get("rights_holder"),
                }
            )
    df = pd.DataFrame(rows)
    names = df["name"].unique().tolist()
    taxa = {n: accepted_taxon(m) for n, m in match_names(names).items()}
    df["species"] = df["name"].map(lambda n: (taxa[n] or {}).get("species"))

    tax = load_taxonomy()
    df = df.join(
        tax.set_index("species")[["class_idx", "genus_idx", "family_idx"]], on="species"
    ).dropna(subset=["class_idx"])
    df[["class_idx", "genus_idx", "family_idx"]] = df[
        ["class_idx", "genus_idx", "family_idx"]
    ].astype(int)
    print(f"FGVCx: {len(rows)} images, {len(df)} of {df['class_idx'].nunique()} known species")

    df["path"] = "raw/fgvcx2018/300p/" + df["orig_path"].str.removeprefix("images/")
    jobs = []
    for src, dst in zip(df["orig_path"], df["path"], strict=True):
        out = DATA_ROOT / dst
        if not out.exists():
            out.parent.mkdir(parents=True, exist_ok=True)
            jobs.append((str(FGVCX / src), str(out)))
    with ProcessPoolExecutor(args.workers) as pool:
        ok = list(tqdm(pool.map(_resize, jobs, chunksize=64), total=len(jobs), desc="resize"))
    bad = {dst for (_, dst), good in zip(jobs, ok, strict=True) if not good}
    df = df[~df["path"].map(lambda p: str(DATA_ROOT / p) in bad)]

    df = df.assign(source="fgvcx2018", split="train", keep=True).drop(columns="orig_path")
    df.reset_index(drop=True).to_parquet(EXTRA, index=False)
    print(f"wrote {EXTRA} ({len(df)} images, {len(bad)} unreadable skipped)")


@torch.no_grad()
def dedupe(args: argparse.Namespace) -> None:
    extra = pd.read_parquet(EXTRA)
    e_feats = np.load(FEATURES / args.features / "extra_feats.npy")
    full = load_manifest()
    train = np.flatnonzero(((full["split"] == "train") & (full["class_idx"] >= 0)).to_numpy())
    t_feats = np.load(FEATURES / args.features / "feats.npy", mmap_mode="r")
    t_cls = full["class_idx"].to_numpy()[train]

    best = np.zeros(len(extra), dtype=np.float32)
    by_cls = pd.Series(np.arange(len(train))).groupby(t_cls).apply(np.asarray)
    for c, idx in tqdm(extra.groupby("class_idx").groups.items(), desc="dedupe"):
        if c not in by_cls.index:
            continue
        t = torch.from_numpy(np.ascontiguousarray(t_feats[train[by_cls[c]]])).cuda().float()
        e = torch.from_numpy(e_feats[idx]).cuda().float()
        sim = F.normalize(e, dim=-1) @ F.normalize(t, dim=-1).T
        best[idx] = sim.max(dim=1).values.cpu().numpy()

    print("max cosine to a training image of the same species, quantiles:")
    for q in (0.1, 0.25, 0.5, 0.75, 0.9):
        print(f"  {q:.2f}: {np.quantile(best, q):.3f}")
    extra["max_sim"] = best
    extra["keep"] = best < args.threshold
    extra.to_parquet(EXTRA, index=False)
    print(f"kept {extra['keep'].sum()} / {len(extra)} (threshold {args.threshold})")


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    sub = p.add_subparsers(dest="step", required=True)
    pr = sub.add_parser("prepare")
    pr.add_argument("--workers", type=int, default=8)
    pr.set_defaults(run=prepare)
    d = sub.add_parser("dedupe")
    d.add_argument("--features", default="bioclip2")
    d.add_argument("--threshold", type=float, default=0.95)
    d.set_defaults(run=dedupe)
    args = p.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
