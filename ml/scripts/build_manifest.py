"""Merge FungiTastic + iNat2021 (fungi) into one image manifest under a GBIF-backed taxonomy.

Outputs (in $MANTAR_DATA/processed):
    manifest.parquet  one row per image: path, source, split, observation, labels, metadata
    taxonomy.parquet  one row per classifier class: species, GBIF key, genus/family, counts

Splits:
    FungiTastic  train (<=2021), val (2022), test (2023), from the open-set files so that species
                 unseen in training stay in val/test with class_idx = -1 (for OOD evaluation)
    iNat2021     train_mini fungi -> train, minus `--inat-val-per-class` images -> val; val -> test

Example:
    uv run python scripts/build_manifest.py
"""

import argparse
import json

import numpy as np
import pandas as pd

from mantar.gbif import RANKS, accepted_taxon, match_names
from mantar.paths import PROCESSED, RAW

FT_META = RAW / "FungiTastic" / "metadata" / "FungiTastic"
FT_FILES = {
    "train": "FungiTastic-Train.csv",
    "val": "FungiTastic-OpenSet-Val.csv",
    "test": "FungiTastic-OpenSet-Test.csv",
}
INAT = RAW / "inat2021"


def load_fungitastic() -> pd.DataFrame:
    frames = []
    for split, fname in FT_FILES.items():
        df = pd.read_csv(FT_META / fname, low_memory=False)
        frames.append(
            pd.DataFrame(
                {
                    "path": f"raw/FungiTastic/FungiTastic/{split}/300p/" + df["filename"],
                    "source": "fungitastic",
                    "split": split,
                    "observation_id": "ft-" + df["observationID"].astype(str),
                    "name": df["species"],
                    "orig_category": df["category_id"],
                    "year": df["year"],
                    "month": df["month"],
                    "latitude": df["latitude"],
                    "longitude": df["longitude"],
                    "country": df["countryCode"],
                    "poisonous": df["poisonous"],
                }
            )
        )
    return pd.concat(frames, ignore_index=True)


def load_inat(val_per_class: int, seed: int) -> pd.DataFrame:
    frames = []
    for fname, split in (("train_mini.json", "train"), ("val.json", "test")):
        j = json.loads((INAT / fname).read_text(encoding="utf-8"))
        cats = {c["id"]: c for c in j["categories"] if c["kingdom"] == "Fungi"}
        images = {im["id"]: im for im in j["images"]}
        rows = []
        for a in j["annotations"]:
            c = cats.get(a["category_id"])
            if c is None:
                continue
            im = images[a["image_id"]]
            date = pd.to_datetime(im["date"], errors="coerce", utc=True)
            rows.append(
                {
                    "path": "raw/inat2021/" + im["file_name"],
                    "source": "inat2021",
                    "split": split,
                    "observation_id": f"inat-{im['id']}",
                    "name": f"{c['genus']} {c['specific_epithet']}",
                    "orig_category": c["id"],
                    "year": date.year if pd.notna(date) else np.nan,
                    "month": date.month if pd.notna(date) else np.nan,
                    "latitude": im["latitude"],
                    "longitude": im["longitude"],
                    "country": None,
                    "poisonous": np.nan,
                }
            )
        frames.append(pd.DataFrame(rows))
    df = pd.concat(frames, ignore_index=True)

    # Hold out a few train_mini images per class as validation.
    rng = np.random.default_rng(seed)
    train = df.index[df["split"] == "train"]
    for _, idx in df.loc[train].groupby("orig_category").groups.items():
        df.loc[rng.choice(idx, size=min(val_per_class, len(idx)), replace=False), "split"] = "val"
    return df


def attach_taxonomy(df: pd.DataFrame) -> pd.DataFrame:
    names = df["name"].dropna().unique().tolist()
    matches = match_names(names)
    resolved = {n: accepted_taxon(m) for n, m in matches.items()}
    unresolved = [n for n, t in resolved.items() if t is None]
    print(f"GBIF: {len(names) - len(unresolved)}/{len(names)} names resolved to a species")
    if unresolved:
        print("  kept under original name:", ", ".join(sorted(unresolved)[:20]))

    tax = pd.DataFrame.from_dict(
        {
            n: t or {"gbif_key": None, "species": n, "genus": n.split()[0]}
            for n, t in resolved.items()
        },
        orient="index",
    )
    tax = tax.reindex(columns=["gbif_key", *RANKS])
    tax["gbif_key"] = tax["gbif_key"].astype("Int64")
    return df.join(tax, on="name")


def assign_classes(df: pd.DataFrame, min_train: int) -> tuple[pd.DataFrame, pd.DataFrame]:
    train = df[df["split"] == "train"]
    counts = train.groupby("species").size()
    species = sorted(counts[counts >= min_train].index)
    genera = sorted(train["genus"].dropna().unique())
    families = sorted(train["family"].dropna().unique())

    sp_idx = {s: i for i, s in enumerate(species)}
    df["class_idx"] = df["species"].map(sp_idx).fillna(-1).astype(int)
    df["genus_idx"] = df["genus"].map({g: i for i, g in enumerate(genera)}).fillna(-1).astype(int)
    df["family_idx"] = df["family"].map({f: i for i, f in enumerate(families)}).fillna(-1)
    df["family_idx"] = df["family_idx"].astype(int)

    known = df[df["class_idx"] >= 0]
    taxonomy = (
        known.groupby("class_idx")
        .agg(
            species=("species", "first"),
            gbif_key=("gbif_key", "first"),
            genus=("genus", "first"),
            family=("family", "first"),
            order=("order", "first"),
            genus_idx=("genus_idx", "first"),
            family_idx=("family_idx", "first"),
            poisonous=("poisonous", "max"),
            sources=("source", lambda s: ",".join(sorted(s.unique()))),
        )
        .join(known[known["split"] == "train"].groupby("class_idx").size().rename("n_train"))
        .reset_index()
    )
    return df, taxonomy


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    p.add_argument("--min-train", type=int, default=5, help="min train images for a head class")
    p.add_argument("--inat-val-per-class", type=int, default=5)
    p.add_argument("--seed", type=int, default=0)
    args = p.parse_args()

    df = pd.concat(
        [load_fungitastic(), load_inat(args.inat_val_per_class, args.seed)], ignore_index=True
    )
    df = attach_taxonomy(df)
    df, taxonomy = assign_classes(df, args.min_train)

    PROCESSED.mkdir(parents=True, exist_ok=True)
    df.to_parquet(PROCESSED / "manifest.parquet", index=False)
    taxonomy.to_parquet(PROCESSED / "taxonomy.parquet", index=False)

    print(
        f"{len(df)} images, {len(taxonomy)} classes, {df['genus_idx'].max() + 1} genera, "
        f"{df['family_idx'].max() + 1} families"
    )
    print(
        df.groupby(["source", "split"]).agg(
            images=("path", "size"),
            unknown=("class_idx", lambda c: int((c < 0).sum())),
        )
    )


if __name__ == "__main__":
    main()
