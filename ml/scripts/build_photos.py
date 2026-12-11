"""Two offline reference photos per species for the app's encyclopedia.

Picked from the training images with the teacher embeddings (no hand curation):
    1st  the image closest to the species' mean embedding = its most typical look
    2nd  the most typical image that looks clearly different from the 1st (cosine < --max-sim),
         often another angle (gills, stem) or age
Photos with a named photographer and a licence that allows sharing (iNaturalist 2021,
FGVCx 2018) are preferred when a species has at least --min-credited of them; otherwise
FungiTastic images are used, credited to the Atlas of Danish Fungi. NoDerivatives licences
are skipped since the photos are resized and re-encoded.

Outputs:
    app/assets/photos/<class_idx>_<n>.webp   (n = 0, 1; --size px long side, WebP)
    $MANTAR_DATA/processed/photos.parquet    credits, read by build_kb.py

Example:
    uv run python scripts/build_photos.py
"""

import argparse
import json

import numpy as np
import pandas as pd
from PIL import Image
from tqdm import tqdm

from mantar.data import load_manifest
from mantar.paths import APP_ASSETS, DATA_ROOT, FEATURES, PROCESSED, RAW

OUT = APP_ASSETS / "photos"
CREDITS = PROCESSED / "photos.parquet"
FT_CREDIT = ("Atlas of Danish Fungi (FungiTastic)", "CC BY-SA 4.0")
LICENCES = {0: "CC BY 4.0", 1: "CC BY-NC 4.0", 3: "CC BY-NC-SA 4.0", 4: "CC0", 6: "CC BY-SA 4.0"}


def inat_credits() -> pd.DataFrame:
    j = json.loads((RAW / "inat2021" / "train_mini.json").read_text(encoding="utf-8"))
    return pd.DataFrame(
        {
            "path": ["raw/inat2021/" + im["file_name"] for im in j["images"]],
            "author": [im.get("rights_holder") for im in j["images"]],
            "licence": [LICENCES.get(im.get("license")) for im in j["images"]],
        }
    )


def candidates(features: str) -> tuple[pd.DataFrame, np.ndarray]:
    """Training images of known species with credits, and their (unit) teacher embeddings."""
    full = load_manifest().rename_axis("row").reset_index()
    df = full[(full["split"] == "train") & (full["class_idx"] >= 0)]
    df = df[["row", "path", "source", "class_idx"]].merge(inat_credits(), on="path", how="left")
    ft = df["source"] == "fungitastic"
    df.loc[ft, "author"], df.loc[ft, "licence"] = FT_CREDIT
    feats = np.load(FEATURES / features / "feats.npy", mmap_mode="r")
    emb = np.asarray(feats[df["row"].to_numpy()], dtype=np.float32)

    extra_path = PROCESSED / "extra_manifest.parquet"
    extra_feats = FEATURES / features / "extra_feats.npy"
    if extra_path.exists() and extra_feats.exists():
        extra = pd.read_parquet(extra_path)
        extra = extra.assign(licence="CC BY-NC 4.0").rename(columns={"rights_holder": "author"})
        df = pd.concat([df, extra[["path", "source", "class_idx", "author", "licence"]]])
        emb = np.concatenate([emb, np.load(extra_feats).astype(np.float32)])
    else:
        print("no FGVCx embeddings yet (extract_features.py --manifest extra): skipping FGVCx")
    df = df.reset_index(drop=True)
    keep = df["licence"].notna().to_numpy()
    emb /= np.linalg.norm(emb, axis=1, keepdims=True)
    return df[keep].reset_index(drop=True), emb[keep]


def pick(emb: np.ndarray, max_sim: float) -> list[int]:
    """Indices of the most typical image and of the most typical clearly different one."""
    mean = emb.mean(axis=0)
    score = emb @ (mean / np.linalg.norm(mean))
    first = int(score.argmax())
    different = np.flatnonzero(emb @ emb[first] < max_sim)
    if len(different) == 0:
        return [first]
    return [first, int(different[score[different].argmax()])]


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    p.add_argument("--features", default="bioclip2")
    p.add_argument("--size", type=int, default=320, help="long side in pixels")
    p.add_argument("--quality", type=int, default=75)
    p.add_argument("--max-sim", type=float, default=0.85)
    p.add_argument("--min-credited", type=int, default=4)
    args = p.parse_args()

    df, emb = candidates(args.features)
    # Replace the old photos but keep the folder's .gitkeep: pubspec.yaml lists assets/photos/,
    # so a fresh clone needs the (otherwise empty) folder to build.
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.glob("*.webp"):
        old.unlink()
    rows = []
    for c, idx in tqdm(df.groupby("class_idx").groups.items(), desc="photos"):
        idx = np.asarray(idx)
        credited = idx[(df.loc[idx, "source"] != "fungitastic").to_numpy()]
        if len(credited) >= args.min_credited:
            idx = credited
        for n, i in enumerate(pick(emb[idx], args.max_sim)):
            r = df.loc[idx[i]]
            with Image.open(DATA_ROOT / r["path"]) as im:
                im = im.convert("RGB")
                im.thumbnail((args.size, args.size), Image.LANCZOS)
                name = f"{c}_{n}.webp"
                im.save(OUT / name, "WEBP", quality=args.quality, method=6)
            rows.append(
                {"class_idx": c, "n": n, "file": name, "author": r["author"],
                 "licence": r["licence"], "source": r["source"]}
            )  # fmt: skip
    credits = pd.DataFrame(rows)
    credits.to_parquet(CREDITS, index=False)
    mib = sum(f.stat().st_size for f in OUT.iterdir()) / 2**20
    print(f"{len(credits)} photos for {credits['class_idx'].nunique()} species, {mib:.1f} MiB")
    print(credits["source"].value_counts().to_string())


if __name__ == "__main__":
    main()
