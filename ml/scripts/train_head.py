"""Train species/genus/family heads on cached frozen embeddings (the teacher's first version).

All features fit on the GPU, so an epoch over ~450k images takes seconds. Long-tail handling via
logit adjustment (Menon et al. 2021): the training loss sees logits + tau * log(prior), so the raw
logits are class-balanced; adding log(prior) back gives the prior-aware ("real world") prediction.

Example:
    uv run python scripts/train_head.py --features bioclip2 --hidden 0       # linear probe
    uv run python scripts/train_head.py --features bioclip2 --hidden 2048    # MLP head
"""

import argparse
import json

import numpy as np
import pandas as pd
import torch
import torch.nn.functional as F
from torch import nn

from mantar.data import load_manifest, load_taxonomy
from mantar.metrics import classification_report
from mantar.models import HierarchicalHead
from mantar.paths import CHECKPOINTS, FEATURES


def log_prior(labels: torch.Tensor, n: int) -> torch.Tensor:
    counts = torch.bincount(labels[labels >= 0], minlength=n).float() + 1
    return (counts / counts.sum()).log()


@torch.no_grad()
def predict(model: nn.Module, x: torch.Tensor, bs: int = 16384) -> np.ndarray:
    model.eval()
    return torch.cat([model(x[i : i + bs].float())[0] for i in range(0, len(x), bs)]).cpu().numpy()


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    p.add_argument("--features", default="bioclip2")
    p.add_argument("--hidden", type=int, default=0, help="0 = linear probe")
    p.add_argument("--dropout", type=float, default=0.2)
    p.add_argument("--epochs", type=int, default=30)
    p.add_argument("--batch-size", type=int, default=2048)
    p.add_argument("--lr", type=float, default=1e-3)
    p.add_argument("--wd", type=float, default=1e-4)
    p.add_argument("--tau", type=float, default=1.0, help="logit-adjustment strength")
    p.add_argument("--aux-weight", type=float, default=0.3, help="weight of genus/family losses")
    p.add_argument("--label-smoothing", type=float, default=0.1)
    p.add_argument("--seed", type=int, default=0)
    args = p.parse_args()
    torch.manual_seed(args.seed)

    df = load_manifest()
    tax = load_taxonomy()
    feats = np.load(FEATURES / args.features / "feats.npy", mmap_mode="r")
    dev = "cuda"

    def subset(mask: pd.Series) -> tuple[torch.Tensor, torch.Tensor]:
        idx = np.flatnonzero(mask.to_numpy())
        x = torch.from_numpy(np.ascontiguousarray(feats[idx])).to(dev)
        y = torch.from_numpy(df.loc[idx, ["class_idx", "genus_idx", "family_idx"]].to_numpy())
        return x, y.to(dev)

    known = df["class_idx"] >= 0
    x_tr, y_tr = subset((df["split"] == "train") & known)
    n_sp, n_ge, n_fa = len(tax), int(df["genus_idx"].max()) + 1, int(df["family_idx"].max()) + 1
    priors = [log_prior(y_tr[:, i], n) for i, n in enumerate((n_sp, n_ge, n_fa))]

    model = HierarchicalHead(x_tr.shape[1], n_sp, n_ge, n_fa, args.hidden, args.dropout).to(dev)
    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=args.wd)
    steps = args.epochs * (len(x_tr) // args.batch_size)
    sched = torch.optim.lr_scheduler.OneCycleLR(opt, args.lr, total_steps=steps, pct_start=0.05)

    for epoch in range(args.epochs):
        model.train()
        perm = torch.randperm(len(x_tr), device=dev)
        total = 0.0
        for i in range(0, len(perm) - args.batch_size + 1, args.batch_size):
            b = perm[i : i + args.batch_size]
            outs = model(x_tr[b].float())
            loss = 0.0
            for k, (logits, prior) in enumerate(zip(outs, priors, strict=True)):
                ce = F.cross_entropy(
                    logits + args.tau * prior,
                    y_tr[b, k],
                    ignore_index=-1,
                    label_smoothing=args.label_smoothing,
                )
                loss = loss + (1.0 if k == 0 else args.aux_weight) * ce
            opt.zero_grad(set_to_none=True)
            loss.backward()
            opt.step()
            sched.step()
            total += loss.item()
        print(f"epoch {epoch + 1:3d}  loss {total / (len(perm) // args.batch_size):.4f}")

    # Evaluate on known-class rows, per source and split, balanced vs prior-aware logits.
    genus_of = tax["genus_idx"].to_numpy()
    family_of = tax["family_idx"].to_numpy()
    poisonous = tax["poisonous"].to_numpy(dtype=float)
    sp_prior = priors[0].cpu().numpy()
    results = []
    for split in ("val", "test"):
        for source in ("fungitastic", "inat2021", "all"):
            m = (df["split"] == split) & known
            if source != "all":
                m &= df["source"] == source
            x, y = subset(m)
            logits = predict(model, x)
            y_np = y[:, 0].cpu().numpy()
            for mode, lg in (("balanced", logits), ("prior", logits + sp_prior)):
                r = classification_report(lg, y_np, genus_of, family_of, poisonous)
                results.append(
                    {"split": split, "source": source, "mode": mode, "n": len(y_np), **r}
                )
    res = pd.DataFrame(results)
    with pd.option_context("display.width", 200, "display.precision", 4):
        print(res.to_string(index=False))

    name = f"head_{args.features}_{'linear' if not args.hidden else f'mlp{args.hidden}'}"
    CHECKPOINTS.mkdir(parents=True, exist_ok=True)
    torch.save(
        {
            "state_dict": model.state_dict(),
            "config": model.config,
            "args": vars(args),
            "log_prior": sp_prior,
        },
        CHECKPOINTS / f"{name}.pt",
    )
    out = CHECKPOINTS / f"{name}_results.json"
    out.write_text(json.dumps(results, indent=1))

    # Balanced logits for every val/test row (incl. unknown species) for calibration / OOD.
    rows = np.flatnonzero(df["split"].isin(["val", "test"]).to_numpy())
    x = torch.from_numpy(np.ascontiguousarray(feats[rows])).to(dev)
    np.savez_compressed(
        CHECKPOINTS / f"{name}_logits.npz", rows=rows, logits=predict(model, x).astype(np.float16)
    )
    print(f"saved {name}")


if __name__ == "__main__":
    main()
