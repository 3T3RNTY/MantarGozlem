"""Datasets over the merged image manifest (see scripts/build_manifest.py)."""

import pandas as pd
import torch
from PIL import Image, ImageFile
from torch.utils.data import Dataset

from mantar.paths import DATA_ROOT, PROCESSED

# A few dataset JPEGs are missing their last bytes; decode them anyway.
ImageFile.LOAD_TRUNCATED_IMAGES = True


def load_manifest(splits: list[str] | None = None, known_only: bool = False) -> pd.DataFrame:
    df = pd.read_parquet(PROCESSED / "manifest.parquet")
    if splits is not None:
        df = df[df["split"].isin(splits)]
    if known_only:
        df = df[df["class_idx"] >= 0]
    return df.reset_index(drop=True)


def load_taxonomy() -> pd.DataFrame:
    return pd.read_parquet(PROCESSED / "taxonomy.parquet")


class ManifestDataset(Dataset):
    """Yields (image, species_idx, genus_idx, family_idx); -1 marks an unknown label."""

    def __init__(self, df: pd.DataFrame, transform):
        self.paths = df["path"].tolist()
        self.labels = torch.tensor(df[["class_idx", "genus_idx", "family_idx"]].to_numpy())
        self.transform = transform

    def __len__(self) -> int:
        return len(self.paths)

    def __getitem__(self, i: int):
        with Image.open(DATA_ROOT / self.paths[i]) as im:
            img = self.transform(im.convert("RGB"))
        sp, genus, family = self.labels[i]
        return img, sp, genus, family
