"""Download the datasets into $MANTAR_DATA/raw. Idempotent: finished archives leave a
`.<archive>.done` marker and are skipped on re-runs.

    fungitastic  FungiTastic (DF20 successor), https://github.com/BohemianVRA/FungiTastic
                 resumable downloads of the official zips
    inat2021     iNaturalist 2021 train_mini + val, *fungi only*: the 42 + 8 GB archives are
                 streamed and only the fungi folders are written (~2 GB on disk)
    coco         COCO val2017 (5k images): non-mushroom negatives for the OOD gate
    negatives    iNat2021 val, one image per *non-fungi* species (~9.4k plants, animals, ...):
                 natural-scene negatives for the mushroom gate (streams the 8 GB archive)

Examples:
    uv run python scripts/download.py fungitastic --metadata --masks --subset full
    uv run python scripts/download.py fungitastic --subset mini
    uv run python scripts/download.py inat2021
    uv run python scripts/download.py coco
    uv run python scripts/download.py negatives
"""

import argparse
import tarfile
import zipfile
from collections.abc import Callable
from pathlib import Path

import requests
from tqdm import tqdm

from mantar.http import HEADERS, download
from mantar.paths import RAW

FUNGITASTIC_URL = "https://cmp.felk.cvut.cz/datagrid/FungiTastic/shared/download"
FUNGITASTIC_SUBSETS = {"full": None, "fewshot": "FewShot", "mini": "Mini"}
INAT_URL = "https://ml-inat-competition-datasets.s3.amazonaws.com/2021"
COCO_URL = "http://images.cocodataset.org/zips"


def fetch_archive(url: str, target: Path, keep_archive: bool = False) -> None:
    """Download a zip / tar.gz (resumable) and extract it into `target`."""
    name = url.rsplit("/", 1)[-1]
    marker = target / f".{name}.done"
    if marker.exists():
        print(f"skip {name} (done)")
        return
    target.mkdir(parents=True, exist_ok=True)
    archive = target / name
    if not archive.exists():
        download(url, archive)
    print(f"extracting {name} ...")
    if name.endswith(".zip"):
        with zipfile.ZipFile(archive) as zf:
            zf.extractall(target)
    else:
        with tarfile.open(archive) as tf:
            tf.extractall(target, filter="data")
    marker.touch()
    if not keep_archive:
        archive.unlink()


def stream_tar_filtered(url: str, target: Path, keep: Callable[[str], bool]) -> None:
    """Extract only matching members of a remote .tar.gz while streaming it (no local copy).

    Not resumable: an interrupted run starts over (already-written files are overwritten).
    """
    name = url.rsplit("/", 1)[-1]
    marker = target / f".{name}.done"
    if marker.exists():
        print(f"skip {name} (done)")
        return
    target.mkdir(parents=True, exist_ok=True)
    with requests.get(url, headers=HEADERS, stream=True, timeout=60) as r:
        r.raise_for_status()
        r.raw.decode_content = True
        with tarfile.open(fileobj=r.raw, mode="r|gz") as tf:
            kept = 0
            for member in tqdm(tf, desc=name, unit=" files"):
                if member.isfile() and keep(member.name):
                    tf.extract(member, target, filter="data")
                    kept += 1
    print(f"{name}: kept {kept} files")
    marker.touch()


def fungitastic(args: argparse.Namespace) -> None:
    out = RAW / "FungiTastic"
    if args.metadata:
        fetch_archive(f"{FUNGITASTIC_URL}/metadata.zip", out / "metadata", args.keep_archive)
    if args.masks:
        fetch_archive(f"{FUNGITASTIC_URL}/masks.zip", out, args.keep_archive)
    if args.subset:
        size = "fullsize" if args.size == "fullsize" else f"{args.size}p"
        sub = FUNGITASTIC_SUBSETS[args.subset]
        prefix = "FungiTastic" if sub is None else f"FungiTastic-{sub}"
        splits = ["train", "val", "test"] + (["dna-test"] if args.subset != "fewshot" else [])
        for split in splits:
            fetch_archive(f"{FUNGITASTIC_URL}/{prefix}-{split}-{size}.zip", out, args.keep_archive)


def inat2021(args: argparse.Namespace) -> None:
    out = RAW / "inat2021"
    for split in ("train_mini", "val"):
        fetch_archive(f"{INAT_URL}/{split}.json.tar.gz", out)
        stream_tar_filtered(f"{INAT_URL}/{split}.tar.gz", out, lambda n: "_Fungi_" in n)


def coco(args: argparse.Namespace) -> None:
    fetch_archive(f"{COCO_URL}/val2017.zip", RAW / "coco")


def negatives(args: argparse.Namespace) -> None:
    """Downloaded to disk first (resumable): a single 8 GB stream rarely survives in one piece."""
    target = RAW / "inat2021_negatives"
    marker = target / ".val.tar.gz.done"
    if marker.exists():
        print("skip val.tar.gz (done)")
        return
    target.mkdir(parents=True, exist_ok=True)
    archive = target / "val.tar.gz"
    download(f"{INAT_URL}/val.tar.gz", archive)
    seen: set[str] = set()
    with tarfile.open(archive, mode="r|gz") as tf:
        for member in tqdm(tf, desc="val.tar.gz", unit=" files"):
            parts = member.name.split("/")  # val/<class folder>/<image>.jpg
            if member.isfile() and len(parts) == 3 and "_Fungi_" not in parts[1]:
                if parts[1] not in seen:
                    seen.add(parts[1])
                    tf.extract(member, target, filter="data")
    print(f"val.tar.gz: kept {len(seen)} files")
    marker.touch()
    archive.unlink()


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    sub = p.add_subparsers(dest="dataset", required=True)

    ft = sub.add_parser("fungitastic", help="FungiTastic images, metadata, masks")
    ft.add_argument("--subset", choices=FUNGITASTIC_SUBSETS)
    ft.add_argument("--size", choices=["300", "500", "720", "fullsize"], default="300")
    ft.add_argument("--metadata", action="store_true")
    ft.add_argument("--masks", action="store_true")
    ft.add_argument("--keep-archive", action="store_true")
    ft.set_defaults(run=fungitastic)
    sub.add_parser("inat2021", help="iNat2021 train_mini + val, fungi only").set_defaults(
        run=inat2021
    )
    sub.add_parser("coco", help="COCO val2017 negatives").set_defaults(run=coco)
    sub.add_parser("negatives", help="iNat2021 val, 1 image per non-fungi species").set_defaults(
        run=negatives
    )

    args = p.parse_args()
    if args.dataset == "fungitastic" and not (args.metadata or args.masks or args.subset):
        p.error("nothing to download: pass --metadata, --masks and/or --subset")
    args.run(args)


if __name__ == "__main__":
    main()
