"""Calibrate a trained head and evaluate its uncertainty outputs.

Fits temperature + conformal threshold on the val split (known species), then reports on test:
ECE before/after scaling, conformal coverage and set size, how often a truly poisonous sample's
set raises the toxic warning, and OOD separation of unseen species (FungiTastic open-set).

Example:
    uv run python scripts/eval_uncertainty.py --head head_bioclip2_linear
"""

import argparse
import json

import numpy as np
import torch

from mantar.data import load_manifest, load_taxonomy
from mantar.metrics import expected_calibration_error, softmax
from mantar.paths import CHECKPOINTS
from mantar.uncertainty import (
    conformal_threshold,
    energy_score,
    fit_temperature,
    msp,
    ood_report,
    prediction_sets,
)


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    p.add_argument("--head", default="head_bioclip2_linear")
    p.add_argument("--alpha", type=float, default=0.1, help="conformal miscoverage (0.1 = 90%%)")
    p.add_argument("--lam", type=float, default=0.01, help="RAPS penalty (0 = plain APS)")
    p.add_argument("--k-reg", type=int, default=5, help="RAPS: ranks below this are penalised")
    p.add_argument("--mode", choices=["prior", "balanced"], default="prior")
    args = p.parse_args()

    df = load_manifest()
    tax = load_taxonomy()
    z = np.load(CHECKPOINTS / f"{args.head}_logits.npz")
    rows, logits = z["rows"], z["logits"].astype(np.float32)
    if args.mode == "prior":
        logits += torch.load(CHECKPOINTS / f"{args.head}.pt", weights_only=False)["log_prior"]
    meta = df.iloc[rows].reset_index(drop=True)
    y = meta["class_idx"].to_numpy()
    val = (meta["split"] == "val").to_numpy()
    test = (meta["split"] == "test").to_numpy()
    known = y >= 0

    # Calibration on val known.
    t = fit_temperature(logits[val & known], y[val & known])
    p_test = softmax(logits[test & known] / t)
    y_test = y[test & known]
    res = {
        "temperature": t,
        "ece_raw": expected_calibration_error(softmax(logits[test & known]), y_test),
        "ece_scaled": expected_calibration_error(p_test, y_test),
    }

    # Conformal prediction sets.
    qhat = conformal_threshold(
        softmax(logits[val & known] / t), y[val & known], args.alpha, lam=args.lam, k_reg=args.k_reg
    )
    sets = prediction_sets(p_test, qhat, lam=args.lam, k_reg=args.k_reg)
    size = sets.sum(axis=1)
    res |= {
        "alpha": args.alpha,
        "raps_lambda": args.lam,
        "qhat": qhat,
        "coverage": float(sets[np.arange(len(y_test)), y_test].mean()),
        "set_size_mean": float(size.mean()),
        "set_size_median": float(np.median(size)),
        "singleton_rate": float((size == 1).mean()),
    }
    for src in ("fungitastic", "inat2021"):
        m = (meta.loc[test & known, "source"] == src).to_numpy()
        res[f"coverage_{src}"] = float(sets[m][np.arange(m.sum()), y_test[m]].mean())

    # Safety: does the set of a truly poisonous sample contain any poisonous species?
    tox = np.nan_to_num(tax["poisonous"].to_numpy(dtype=float), nan=0) == 1
    true_toxic = tox[y_test]
    if true_toxic.any():
        res["toxic_warning_rate"] = float((sets[true_toxic] & tox).any(axis=1).mean())
        res["toxic_warning_false_alarm"] = float((sets[~true_toxic] & tox).any(axis=1).mean())

    # OOD: test known vs test unseen species (FungiTastic open set).
    ft = (meta["source"] == "fungitastic").to_numpy()
    kn, un = test & known & ft, test & ~known & ft
    for name, score in (("msp", msp(logits, t)), ("energy", energy_score(logits, t))):
        for k, v in ood_report(score[kn], score[un]).items():
            res[f"ood_{name}_{k}"] = v

    for k, v in res.items():
        print(f"{k:28s} {v:.4f}")
    out = CHECKPOINTS / f"{args.head}_uncertainty_{args.mode}_lam{args.lam}.json"
    out.write_text(json.dumps(res, indent=1))
    print(f"saved {out.name}")


if __name__ == "__main__":
    main()
