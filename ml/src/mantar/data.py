"""Datasets over the merged image manifest (see scripts/build_manifest.py)."""

import pandas as pd
import torch
from PIL import Image, ImageFile
from torch.utils.data import Dataset
from torchvision.transforms import v2 as T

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


def load_image(path: str, transform):
    """Load a manifest image (path relative to DATA_ROOT) as RGB and apply `transform`."""
    with Image.open(DATA_ROOT / path) as im:
        return transform(im.convert("RGB"))


class ManifestDataset(Dataset):
    """Yields (image, species_idx, genus_idx, family_idx); -1 marks an unknown label."""

    def __init__(self, df: pd.DataFrame, transform):
        self.paths = df["path"].tolist()
        self.labels = torch.tensor(df[["class_idx", "genus_idx", "family_idx"]].to_numpy())
        self.transform = transform

    def __len__(self) -> int:
        return len(self.paths)

    def __getitem__(self, i: int):
        img = load_image(self.paths[i], self.transform)
        sp, genus, family = self.labels[i]
        return img, sp, genus, family


def student_transforms(size: int) -> tuple[T.Compose, T.Compose]:
    """(train, test) transforms for the mobile student. They return uint8 CHW tensors (cheap to
    decode and to pass between DataLoader workers); see `to_input` and StudentEncoder for the
    rest. Test geometry matches the teacher: resize short side + centre crop."""
    train = T.Compose(
        [
            T.ToImage(),
            T.RandomResizedCrop(size, scale=(0.35, 1.0), antialias=True),
            T.RandomHorizontalFlip(),
        ]
    )
    test = T.Compose([T.ToImage(), T.Resize(size, antialias=True), T.CenterCrop(size)])
    return train, test


# Test-time views of one photo, in the order cached by scripts/tune_inference.py and as named in
# the app (image_ops.toModelInputs): centre crop, its mirror image, whole photo squashed.
TTA_VIEWS = ("center", "flip", "full")


def to_input(img: torch.Tensor, device: str = "cuda") -> torch.Tensor:
    """uint8 batch -> float [0, 1] on `device` (normalisation happens inside StudentEncoder)."""
    img = img.to(device, non_blocking=True).float().div_(255)
    return img.contiguous(memory_format=torch.channels_last)


class IndexedDataset(ManifestDataset):
    """ManifestDataset that also returns the manifest row (`row` column), e.g. to look up the
    teacher's cached embedding for that image."""

    def __init__(self, df: pd.DataFrame, transform):
        super().__init__(df, transform)
        self.rows = torch.from_numpy(df["row"].to_numpy().copy())

    def __getitem__(self, i: int):
        img, sp, *_ = super().__getitem__(i)
        return img, sp, self.rows[i]
