"""Tune how the app turns the student's output into an answer, and train the mushroom gate.

    embed     student embeddings of every val/test image and of the non-mushroom negatives
              (COCO val2017 + iNat2021 non-fungi, see download.py) for three test-time views:
              centre crop, its mirror image, and the whole photo squashed to a square
              -> $MANTAR_DATA/checkpoints/student_views/
    evaluate  - class-prior strength (tau) x view combination: top-1 / top-5 / confidence per
                source, with a temperature fitted on val for every setting
              - mushroom gate: max-probability and energy scores vs a logistic regression on the
                student embedding (positives: fungi incl. unseen species, negatives: COCO + iNat)
              -> checkpoints/gate_<student>.pt (used by export_student.py)

Examples:
    uv run python scripts/tune_inference.py embed
    uv run python scripts/tune_inference.py evaluate
"""

import argparse
import json

import numpy as np
import pandas as pd
import torch
import torch.nn.functional as F
from PIL import Image
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import roc_auc_score
from torch.utils.data import DataLoader, Dataset
from torchvision.transforms import v2 as T
from tqdm import tqdm

from mantar.data import TTA_VIEWS, load_manifest
from mantar.models import StudentEncoder, load_head
from mantar.paths import CHECKPOINTS, DATA_ROOT, RAW
from mantar.paths import STUDENT_VIEWS as OUT


class ViewDataset(Dataset):
    """uint8 (V, 3, size, size) stack of the test-time views of one image."""

    def __init__(self, paths: list[str], size: int):
        self.paths = paths
        self.center = T.Compose([T.ToImage(), T.Resize(size, antialias=True), T.CenterCrop(size)])
        self.full = T.Compose([T.ToImage(), T.Resize((size, size), antialias=True)])

    def __len__(self) -> int:
        return len(self.paths)

    def __getitem__(self, i: int) -> torch.Tensor:
        with Image.open(self.paths[i]) as im:
            im = im.convert("RGB")
        c = self.center(im)
        return torch.stack([c, c.flip(-1), self.full(im)])


def negative_paths() -> pd.DataFrame:
    coco = sorted((RAW / "coco" / "val2017").glob("*.jpg"))
    inat_dir = RAW / "inat2021_negatives"
    # Only a finished download: a partial one covers just the first few taxa (alphabetical).
    inat = sorted(inat_dir.glob("val/*/*.jpg")) if (inat_dir / ".val.tar.gz.done").exists() else []
    return pd.DataFrame(
        {
            "path": [str(p) for p in coco + inat],
            "source": ["coco"] * len(coco) + ["inat"] * len(inat),
        }
    )


@torch.no_grad()
def embed_paths(student, paths: list[str], size: int, workers: int) -> np.ndarray:
    loader = DataLoader(ViewDataset(paths, size), 128, num_workers=workers)
    out = []
    for x in tqdm(loader, desc="embed"):
        b, v = x.shape[:2]
        x = x.flatten(0, 1).cuda(non_blocking=True).float().div_(255)
        with torch.autocast("cuda", dtype=torch.bfloat16):
            emb = student(x.contiguous(memory_format=torch.channels_last))
        out.append(emb.float().view(b, v, -1).half().cpu())
    return torch.cat(out).numpy()


def embed(args: argparse.Namespace) -> None:
    ck = torch.load(
        CHECKPOINTS / f"{args.student}_best.pt", map_location="cuda", weights_only=False
    )
    student = StudentEncoder(ck["arch"], ck["out_dim"])
    student.load_state_dict(ck["state_dict"])
    student = student.cuda().eval().to(memory_format=torch.channels_last)
    OUT.mkdir(parents=True, exist_ok=True)

    neg = negative_paths()
    print(f"negatives: {neg['source'].value_counts().to_dict()}")
    np.save(
        OUT / "negatives.npy", embed_paths(student, neg["path"].tolist(), ck["size"], args.workers)
    )
    neg.to_csv(OUT / "negatives.csv", index=False)

    full = load_manifest()
    rows = np.flatnonzero(full["split"].isin(["val", "test"]).to_numpy())
    paths = [str(DATA_ROOT / p) for p in full["path"].to_numpy()[rows]]
    np.save(OUT / "fungi.npy", embed_paths(student, paths, ck["size"], args.workers))
    np.save(OUT / "fungi_rows.npy", rows)
    (OUT / "info.json").write_text(json.dumps({"student": args.student, "views": TTA_VIEWS}))
    print(f"wrote {OUT}")


@torch.no_grad()
def head_logits(head, emb: np.ndarray, bs: int = 8192) -> torch.Tensor:
    """(N, V, D) embeddings -> (N, V, C) balanced logits, float16 on the GPU."""
    out = []
    for i in range(0, len(emb), bs):
        x = torch.from_numpy(np.ascontiguousarray(emb[i : i + bs])).cuda().float()
        out.append(head(x.flatten(0, 1))[0].view(x.shape[0], x.shape[1], -1).half())
    return torch.cat(out)


def fit_temperature(z: torch.Tensor, y: torch.Tensor) -> float:
    log_t = torch.zeros(1, device=z.device, requires_grad=True)
    opt = torch.optim.LBFGS([log_t], lr=0.1, max_iter=200)

    def closure():
        opt.zero_grad()
        loss = F.cross_entropy(z / log_t.exp(), y)
        loss.backward()
        return loss

    opt.step(closure)
    return float(log_t.detach().exp())


@torch.no_grad()
def scores(z: torch.Tensor, y: torch.Tensor) -> dict[str, float]:
    p = z.softmax(-1)
    conf, pred = p.max(-1)
    top5 = z.topk(5, -1).indices
    correct = (pred == y).float()
    bins = torch.linspace(0, 1, 16, device=z.device)
    idx = torch.bucketize(conf, bins[1:-1])
    ece = sum(
        (idx == b).float().mean() * (correct[idx == b].mean() - conf[idx == b].mean()).abs()
        for b in range(15)
        if (idx == b).any()
    )
    return {
        "top1": correct.mean().item(),
        "top5": (top5 == y[:, None]).any(-1).float().mean().item(),
        "conf_top1": conf.mean().item(),
        "conf_when_right": conf[pred == y].mean().item(),
        "p_true": p.gather(1, y[:, None]).mean().item(),
        "ece": float(ece),
    }


def evaluate(args: argparse.Namespace) -> None:
    info = json.loads((OUT / "info.json").read_text())
    ck = torch.load(
        CHECKPOINTS / f"{info['student']}_best.pt", map_location="cpu", weights_only=False
    )
    head, head_ck = load_head(CHECKPOINTS / f"{ck['head']}.pt")
    head = head.cuda()
    lp = torch.from_numpy(head_ck["log_prior"]).cuda().float()

    full = load_manifest()
    rows = np.load(OUT / "fungi_rows.npy")
    df = full.iloc[rows].reset_index(drop=True)
    emb = np.load(OUT / "fungi.npy", mmap_mode="r")
    known = (df["class_idx"] >= 0).to_numpy()
    rng = np.random.default_rng(0)
    is_val = (df["split"] == "val").to_numpy()
    val_idx = rng.permutation(np.flatnonzero(known & is_val))[: args.val_n]
    test_idx = np.flatnonzero(known & ~is_val)

    # ---- prior strength x views --------------------------------------------------------------
    lg_val, lg_test = head_logits(head, emb[np.sort(val_idx)]), head_logits(head, emb[test_idx])
    y_val = torch.from_numpy(df["class_idx"].to_numpy()[np.sort(val_idx)]).cuda()
    y_test = torch.from_numpy(df["class_idx"].to_numpy()[test_idx]).cuda()
    src = df["source"].to_numpy()[test_idx]
    combos = {"center": [0], "center+flip": [0, 1], "full": [2], "center+flip+full": [0, 1, 2]}
    results = []
    for name, views in combos.items():
        zv, zt = lg_val[:, views].float().mean(1), lg_test[:, views].float().mean(1)
        for tau in args.taus:
            t = fit_temperature(zv + tau * lp, y_val)
            z = (zt + tau * lp) / t
            for source in ("fungitastic", "inat2021"):
                m = torch.from_numpy(src == source).cuda()
                results.append({"views": name, "tau": tau, "T": t, "source": source,
                                **scores(z[m], y_test[m])})  # fmt: skip
        del zv, zt
    res = pd.DataFrame(results)
    with pd.option_context("display.width", 200, "display.precision", 3, "display.max_rows", 200):
        print(res.to_string(index=False))
    res.to_csv(CHECKPOINTS / f"{info['student']}_tuning.csv", index=False)
    del lg_val, lg_test

    # ---- mushroom gate -----------------------------------------------------------------------
    neg = pd.read_csv(OUT / "negatives.csv")
    neg_emb = np.load(OUT / "negatives.npy").astype(np.float32)
    neg_train = np.zeros(len(neg), bool)
    for _, g in neg.groupby("source"):  # half of each source for training, half for testing
        neg_train[rng.permutation(g.index.to_numpy())[: len(g) // 2]] = True
    pos_train = rng.permutation(np.flatnonzero(is_val))[: args.gate_pos]  # incl. unseen species
    pos_test = np.flatnonzero(~is_val)

    def norm(x: np.ndarray) -> np.ndarray:
        return x / np.linalg.norm(x, axis=-1, keepdims=True)

    # Train on centre + mirror views (cheap augmentation); score = mean logit over the views.
    x_tr = np.concatenate([norm(emb[np.sort(pos_train)][:, :2].astype(np.float32)).reshape(-1, 768),
                           norm(neg_emb[neg_train][:, :2]).reshape(-1, 768)])  # fmt: skip
    y_tr = np.r_[np.ones(len(pos_train) * 2), np.zeros(neg_train.sum() * 2)]
    clf = LogisticRegression(C=args.gate_c, max_iter=2000, class_weight="balanced").fit(x_tr, y_tr)
    w = torch.from_numpy(clf.coef_[0]).float().cuda()
    b = float(clf.intercept_[0])

    @torch.no_grad()
    def gate_and_energy(e: np.ndarray, views: list[int], tau: float, t: float):
        g, en, mp = [], [], []
        for i in range(0, len(e), 8192):
            x = torch.from_numpy(np.ascontiguousarray(e[i : i + 8192][:, views])).cuda().float()
            g.append((F.normalize(x, dim=-1) @ w + b).mean(1))
            z = (head(x.flatten(0, 1))[0].view(*x.shape[:2], -1).mean(1) + tau * lp) / t
            en.append(t * z.logsumexp(-1))
            mp.append(z.softmax(-1).max(-1).values)
        return [torch.cat(v).cpu().numpy() for v in (g, en, mp)]

    best = res[res["source"] == "inat2021"].sort_values("top1").iloc[-1]
    views, tau, t = combos[best["views"]], best["tau"], best["T"]
    print(f"\ngate, scored with views={best['views']} tau={tau} T={t:.3f}")
    pos_val_scores = gate_and_energy(emb[np.sort(pos_train)], views, tau, t)
    pos_scores = gate_and_energy(emb[pos_test], views, tau, t)
    neg_scores = gate_and_energy(neg_emb[~neg_train], views, tau, t)
    unseen = df["class_idx"].to_numpy()[pos_test] < 0
    neg_src = neg["source"].to_numpy()[~neg_train]
    gate_report = {}
    for k, name in enumerate(("logreg", "energy", "max_prob")):
        pv, ps, ns = pos_val_scores[k], pos_scores[k], neg_scores[k]
        auroc = roc_auc_score(np.r_[np.ones(len(ps)), np.zeros(len(ns))], np.r_[ps, ns])
        line = f"{name:9s} AUROC {auroc:.4f}"
        for keep in (0.99, 0.98, 0.95):
            thr = float(np.quantile(pv, 1 - keep))  # accept `keep` of val mushrooms
            line += (f" | keep {keep:.0%}: test fungi {np.mean(ps >= thr):.3f}"
                     f" unseen sp. {np.mean(ps[unseen] >= thr):.3f}"
                     f" rejects coco {np.mean(ns[neg_src == 'coco'] < thr):.3f}"
                     f" inat {np.mean(ns[neg_src == 'inat'] < thr):.3f}")  # fmt: skip
            gate_report[f"{name}_{keep}"] = thr
        print(line)

    torch.save(
        {"weight": clf.coef_[0].astype(np.float32), "bias": b, "views": best["views"], "tau": tau,
         "neg_test": ~neg_train,  # negatives the gate never saw (for export_student's report)
         "thresholds": {k.removeprefix("logreg_"): v for k, v in gate_report.items()
                        if k.startswith("logreg")}},
        CHECKPOINTS / f"gate_{info['student']}.pt",
    )  # fmt: skip
    print(f"saved gate_{info['student']}.pt")


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    sub = p.add_subparsers(dest="step", required=True)
    e = sub.add_parser("embed", help="cache student embeddings for each test-time view")
    e.add_argument("--student", default="student_mnv4m")
    e.add_argument("--workers", type=int, default=4)
    e.set_defaults(run=embed)
    ev = sub.add_parser("evaluate", help="prior strength / views sweep + mushroom gate")
    ev.add_argument("--taus", type=float, nargs="+", default=[0.0, 0.25, 0.5, 0.75, 1.0])
    ev.add_argument("--val-n", type=int, default=30000, help="val images for the temperature")
    ev.add_argument("--gate-pos", type=int, default=20000, help="fungi images to train the gate")
    ev.add_argument("--gate-c", type=float, default=1.0)
    ev.set_defaults(run=evaluate)
    args = p.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
