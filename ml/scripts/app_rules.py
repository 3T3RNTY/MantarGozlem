"""Measure and tune the rules the app applies on top of the shipped model, with the app's maths.

    cache       calibrated app logits of every val/test image: (head logits + tau * log prior) / T,
                averaged over the shipped test-time views (as app/lib/ml/prediction.dart does)
                -> $MANTAR_DATA/checkpoints/student_views/app_logits.npy (float16)
    safety      warnings on the test set: red = a deadly/poisonous species in the prediction set
                (app v1); orange = a set member of a genus with deadly species (`genus_risk`) or
                with a toxic lookalike (`toxic_lookalikes`, see build_kb.py)
    multiphoto  one photo vs several photos of the same FungiTastic observation, with their
                logits averaged (what the app does when photos are added to an identification);
                a temperature per photo count fitted on val observations.
                --write adds them to model_meta.json (`multi_photo_temperature`)
    month       month-of-year prior log p(month | species) from the training images, with a
                genus back-off for rare species; weight sweep on val, test report.
                --write exports it: app/assets/models/month_prior.bin + keys in model_meta.json

Runs on the CPU from the cached student embeddings (tune_inference.py embed). Example:
    uv run python scripts/app_rules.py cache
    uv run python scripts/app_rules.py safety
"""

import argparse
import json
import sqlite3

import numpy as np
import pandas as pd
import torch

from mantar.data import TTA_VIEWS, load_manifest, load_taxonomy
from mantar.metrics import softmax
from mantar.models import load_head
from mantar.paths import APP_ASSETS, CHECKPOINTS, EXPORTS, STUDENT_VIEWS
from mantar.uncertainty import conformal_threshold, fit_temperature, prediction_sets

META = EXPORTS / "model_meta.json"
APP_META = APP_ASSETS / "models" / "model_meta.json"
LOGITS = STUDENT_VIEWS / "app_logits.npy"
KB = APP_ASSETS / "species.sqlite"
TOXIC = {"deadly", "poisonous"}


def load_meta() -> dict:
    return json.loads(META.read_text())


def eval_frame() -> pd.DataFrame:
    """Val + test rows of the manifest, in the order of the cached embeddings."""
    full = load_manifest()
    df = full[full["split"].isin(["val", "test"])].rename_axis("row").reset_index()
    rows = np.load(STUDENT_VIEWS / "fungi_rows.npy")
    assert (rows == df["row"].to_numpy()).all(), "manifest changed: re-run tune_inference.py embed"
    return df


@torch.no_grad()
def cache(args: argparse.Namespace) -> None:
    meta = load_meta()
    ck = torch.load(CHECKPOINTS / f"{meta['student']}_best.pt", map_location="cpu",
                    weights_only=False)  # fmt: skip
    head, head_ck = load_head(CHECKPOINTS / f"{ck['head']}.pt")
    head.eval()
    prior = torch.as_tensor(meta["prior_tau"] * head_ck["log_prior"], dtype=torch.float32)
    idx = [TTA_VIEWS.index(v) for v in meta["views"]]
    emb = np.load(STUDENT_VIEWS / "fungi.npy", mmap_mode="r")
    out = np.lib.format.open_memmap(LOGITS, "w+", np.float16, (len(emb), meta["num_classes"]))
    for i in range(0, len(emb), args.batch):
        x = torch.from_numpy(np.ascontiguousarray(emb[i : i + args.batch][:, idx])).float()
        z = head(x.flatten(0, 1))[0].view(*x.shape[:2], -1).mean(1)
        out[i : i + len(x)] = ((z + prior) / meta["temperature"]).numpy()
    out.flush()
    print(f"wrote {LOGITS} {out.shape}")


def load_logits() -> np.ndarray:
    return np.load(LOGITS, mmap_mode="r")


def sets_in_batches(logits, meta: dict, qhat: float | None = None, bs: int = 4096) -> np.ndarray:
    """App prediction sets (deterministic RAPS) of float logits, as a boolean (N, C) mask."""
    qhat = meta["qhat"] if qhat is None else qhat
    out = np.empty(logits.shape, dtype=bool)
    for i in range(0, len(logits), bs):
        p = softmax(np.asarray(logits[i : i + bs], dtype=np.float32))
        out[i : i + bs] = prediction_sets(p, qhat, None, meta["raps_lambda"], meta["k_reg"])
    return out


def knowledge_base() -> pd.DataFrame:
    with sqlite3.connect(KB) as c:
        kb = pd.read_sql(
            "SELECT class_idx, scientific_name, genus, edibility, genus_risk, toxic_lookalikes "
            "FROM species",
            c,
        )
    return kb.set_index("class_idx").sort_index()


def warnings(sets: np.ndarray, kb: pd.DataFrame) -> tuple[np.ndarray, np.ndarray]:
    """The app's warnings per image (app/lib/ml/assessment.dart): red = a deadly/poisonous
    species in the prediction set; orange = a set member of a genus with deadly species, or one
    with a deadly/poisonous lookalike that isn't in the set itself."""
    toxic = kb["edibility"].isin(TOXIC).to_numpy()
    red = (sets & toxic).any(axis=1)
    orange = (sets & (kb["genus_risk"] == "deadly").to_numpy() & ~toxic).any(axis=1)
    idx = {n: i for i, n in zip(kb.index, kb["scientific_name"], strict=True)}
    for c, names in kb["toxic_lookalikes"].dropna().items():
        others = [idx[n] for n in names.split("; ")]
        orange |= sets[:, c] & ~sets[:, others].any(axis=1)
    return red, orange


def safety(args: argparse.Namespace) -> None:
    meta, df, kb = load_meta(), eval_frame(), knowledge_base()
    test = ((df["split"] == "test") & (df["class_idx"] >= 0)).to_numpy()
    y = df["class_idx"].to_numpy()[test]
    logits = load_logits()[np.flatnonzero(test)]
    sets = sets_in_batches(logits, meta)

    edib = kb["edibility"].to_numpy()[y]
    groups = {
        "deadly/poisonous": np.isin(edib, list(TOXIC)),
        "deadly": edib == "deadly",
        "edible": np.isin(edib, ["edible", "edible_cooked"]),
        "other": ~np.isin(edib, [*TOXIC, "edible", "edible_cooked"]),
    }
    print(f"test images (known species) {len(y):,}, by the true species' rating: " +
          ", ".join(f"{k} {v.sum():,}" for k, v in groups.items()))  # fmt: skip
    red, orange = warnings(sets, kb)
    no_genus = kb.assign(genus_risk=None)
    no_look = kb.assign(toxic_lookalikes=None)
    rows = {
        "red (v1)": red,
        "orange: risky genus": warnings(sets, no_look)[1],
        "orange: toxic lookalike": warnings(sets, no_genus)[1],
        "orange (both)": orange,
        "red or orange (v2)": red | orange,
    }
    table = pd.DataFrame(
        {r: {g: f"{w[m].mean():.1%}" for g, m in groups.items()} for r, w in rows.items()}
    ).T
    print("share of images with the warning, by the true species' rating:")
    print(table.to_string())

    miss = groups["deadly/poisonous"] & ~(red | orange)
    names = kb["scientific_name"].to_numpy()
    top1 = np.asarray(logits[miss], dtype=np.float32).argmax(1)
    print(f"\ntoxic images without any warning: {miss.sum()} - most common (true -> top-1):")
    print(pd.Series(names[y[miss]] + " -> " + names[top1]).value_counts().head(12).to_string())


def set_report(logits: np.ndarray, y: np.ndarray, meta: dict, qhat: float | None = None) -> dict:
    """top-1 / top-5, ECE and prediction-set coverage / size of calibrated logits."""
    probs = softmax(logits.astype(np.float32))
    sets = sets_in_batches(logits, meta, qhat)
    top5 = np.argpartition(-probs, 5, axis=1)[:, :5]
    conf, pred = probs.max(1), probs.argmax(1)
    bins = np.minimum((conf * 15).astype(int), 14)
    ece = sum(abs((pred == y)[bins == b].mean() - conf[bins == b].mean()) * (bins == b).mean()
              for b in range(15) if (bins == b).any())  # fmt: skip
    return {
        "top1": (pred == y).mean(),
        "top5": (top5 == y[:, None]).any(1).mean(),
        "ece": ece,
        "coverage": sets[np.arange(len(y)), y].mean(),
        "set_size": sets.sum(1).mean(),
    }


def observation_logits(df: pd.DataFrame, logits, split: str, k: int, use: int):
    """Mean logits of the first `use` photos of every FungiTastic observation with >= k photos
    (photos in a fixed random order), and the labels."""
    sel = df[(df["split"] == split) & (df["class_idx"] >= 0) & (df["source"] == "fungitastic")]
    sel = sel.reset_index().sample(frac=1, random_state=0)  # "index" = position in the cache
    sel = sel[sel.groupby("observation_id")["index"].transform("size") >= k]
    obs = sel.groupby("observation_id", sort=False)
    first = obs.head(use).sort_values("observation_id", kind="stable")
    z = np.asarray(logits[np.sort(first["index"].to_numpy())], dtype=np.float32)
    order = np.argsort(np.argsort(first["index"].to_numpy()))  # back to `first`'s order
    z = z[order].reshape(-1, use, z.shape[1]).mean(1)
    return z, first["class_idx"].to_numpy()[::use]


def multiphoto(args: argparse.Namespace) -> None:
    meta, df, kb = load_meta(), eval_frame(), knowledge_base()
    logits = load_logits()
    toxic = kb["edibility"].isin(TOXIC).to_numpy()

    def warned(z: np.ndarray, y: np.ndarray, qhat: float | None = None) -> str:
        red, orange = warnings(sets_in_batches(z, meta, qhat), kb)
        t = toxic[y]
        return f"warning on toxic: red {red[t].mean():.3f}, any {(red | orange)[t].mean():.3f}"

    temperatures = {}
    for k in (2, 3):
        # Averaged logits of different photos are flatter (under-confident): each photo count
        # gets its own temperature, fitted on val observations. The app keeps the single-photo
        # conformal threshold: a threshold refitted for k photos (90 % coverage) gives smaller
        # sets but warns on fewer toxic photos than one photo does.
        zv, yv = observation_logits(df, logits, "val", k, k)
        t = temperatures[str(k)] = fit_temperature(zv, yv)
        q90 = conformal_threshold(softmax(zv / t), yv, meta["alpha"], None, meta["raps_lambda"],
                                  meta["k_reg"])  # fmt: skip
        print(f"\ntest observations with >= {k} photos (val fit: T {t:.3f}):")
        for use in range(1, k + 1):
            z, y = observation_logits(df, logits, "test", k, use)
            r = set_report(z, y, meta)
            print(f"  {use} photo(s): " + " | ".join(f"{a} {b:.3f}" for a, b in r.items()))
            print(f"    {warned(z, y)}")
        for name, q in (("app", None), (f"refitted qhat {q90:.3f}", q90)):
            r = set_report(z / t, y, meta, q)
            print(f"  {k}, T + {name}: " + " | ".join(f"{a} {b:.3f}" for a, b in r.items()))
            print(f"    {warned(z / t, y, q)}")
    if args.write:
        for path in (META, APP_META):
            m = json.loads(path.read_text())
            path.write_text(json.dumps(m | {"multi_photo_temperature": temperatures}, indent=1))
        print(f"wrote multi_photo_temperature into {APP_META}")


def month_prior(train: pd.DataFrame, n_classes: int, genus_of: np.ndarray, k: float) -> np.ndarray:
    """log p(month | species), (12, C). Counts are smoothed over neighbouring months, then shrunk
    towards the genus (and the genus towards all species) with `k` pseudo-observations. Southern
    hemisphere observations are shifted by 6 months (few: < 1 % of the training images)."""
    m = (train["month"].to_numpy(dtype=int) - 1 + 6 * (train["latitude"] < 0).to_numpy()) % 12
    counts = np.zeros((n_classes, 12))
    np.add.at(counts, (train["class_idx"].to_numpy(), m), 1)
    counts = 0.5 * counts + 0.25 * (np.roll(counts, 1, 1) + np.roll(counts, -1, 1))
    overall = counts.sum(0) / counts.sum()
    n_genera = genus_of.max() + 1
    g_counts = np.zeros((n_genera, 12))
    np.add.at(g_counts, genus_of, counts)
    p_genus = (g_counts + k * overall) / (g_counts.sum(1, keepdims=True) + k)
    p = (counts + k * p_genus[genus_of]) / (counts.sum(1, keepdims=True) + k)
    return np.log(p).T.astype(np.float32)


def month(args: argparse.Namespace) -> None:
    meta, df = load_meta(), eval_frame()
    tax = load_taxonomy()
    genus_of, n = tax["genus_idx"].to_numpy(), len(tax)
    full = load_manifest()
    train = full[(full["split"] == "train") & (full["class_idx"] >= 0)]
    known = (df["class_idx"] >= 0).to_numpy()
    month_idx = df["month"].to_numpy(dtype=int) - 1
    logits = load_logits()

    def subset(split: str, source: str | None = None, max_n: int = 40000) -> np.ndarray:
        m = known & (df["split"] == split).to_numpy()
        if source:
            m &= (df["source"] == source).to_numpy()
        idx = np.flatnonzero(m)
        return np.random.default_rng(0).choice(idx, min(max_n, len(idx)), replace=False)

    val = subset("val")
    y_val, z_val = df["class_idx"].to_numpy()[val], np.asarray(logits[val], dtype=np.float32)
    print("val (40k images): weight x shrinkage k -> top-1 / ECE")
    best = (0.0, 0.0, -1.0)
    for k in args.ks:
        lp = month_prior(train, n, genus_of, k)
        for w in args.weights:
            r = set_report(z_val + w * lp[month_idx[val]], y_val, meta)
            print(f"  w {w:.2f} k {k:5.0f}: top1 {r['top1']:.4f} ece {r['ece']:.4f}")
            if r["top1"] > best[2]:
                best = (w, k, r["top1"])
    w, k, _ = best
    print(f"best: weight {w}, k {k}")
    lp = month_prior(train, n, genus_of, k)

    # The app keeps its conformal threshold: refitted on val with the prior it barely moves.
    val_all = subset("val", max_n=10**9)
    probs = softmax(np.asarray(logits[val_all], dtype=np.float32) + w * lp[month_idx[val_all]])
    q = conformal_threshold(probs, df["class_idx"].to_numpy()[val_all], meta["alpha"], None,
                            meta["raps_lambda"], meta["k_reg"])  # fmt: skip
    print(f"qhat refitted with the month prior: {q:.4f} (app: {meta['qhat']:.4f})")
    kb = knowledge_base()
    toxic = kb["edibility"].isin(TOXIC).to_numpy()
    for source in ("fungitastic", "inat2021"):
        idx = subset("test", source, max_n=10**9)
        y, z = df["class_idx"].to_numpy()[idx], np.asarray(logits[idx], dtype=np.float32)
        print(f"test {source} ({len(idx):,}):")
        for name, zz in (("without", z), ("with month", z + w * lp[month_idx[idx]])):
            r = set_report(zz, y, meta)
            red, orange = warnings(sets_in_batches(zz, meta), kb)
            r["toxic_warned"] = (red | orange)[toxic[y]].mean()
            print(f"  {name:10s} " + " | ".join(f"{a} {b:.4f}" for a, b in r.items()))

    if args.write:
        out = APP_ASSETS / "models" / "month_prior.bin"
        (w * lp).astype("<f4").tofile(out)  # (12, C) row-major, weight already applied
        for path in (META, APP_META):
            m = json.loads(path.read_text())
            m |= {"month_prior": {"file": out.name, "weight": w, "shrinkage": k}}
            path.write_text(json.dumps(m, indent=1))
        print(f"wrote {out} ({out.stat().st_size / 1024:.0f} KiB) and month_prior in {APP_META}")


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    sub = p.add_subparsers(dest="cmd", required=True)
    c = sub.add_parser("cache", help="calibrated app logits of every val/test image")
    c.add_argument("--batch", type=int, default=4096)
    sub.add_parser("safety", help="red/orange warning rules on the test set")
    mp = sub.add_parser("multiphoto", help="1 vs 2-3 photos per FungiTastic observation")
    mp.add_argument("--write", action="store_true", help="export per-count temperatures")
    mo = sub.add_parser("month", help="month-of-year prior: sweep, report, --write")
    mo.add_argument("--weights", type=float, nargs="+", default=[0, 0.25, 0.5, 0.75, 1.0])
    mo.add_argument("--ks", type=float, nargs="+", default=[5, 20, 100])
    mo.add_argument("--write", action="store_true", help="export the best setting for the app")
    args = p.parse_args()
    cmds = {"cache": cache, "safety": safety, "multiphoto": multiphoto, "month": month}
    cmds[args.cmd](args)


if __name__ == "__main__":
    main()
