"""Evaluation metrics: accuracy at each taxonomic level, calibration, and safety metrics."""

import numpy as np
from sklearn.metrics import f1_score


def topk_accuracy(logits: np.ndarray, y: np.ndarray, k: int) -> float:
    topk = np.argpartition(-logits, kth=min(k, logits.shape[1] - 1), axis=1)[:, :k]
    return float((topk == y[:, None]).any(axis=1).mean())


def expected_calibration_error(probs: np.ndarray, y: np.ndarray, bins: int = 15) -> float:
    conf = probs.max(axis=1)
    correct = probs.argmax(axis=1) == y
    edges = np.linspace(0, 1, bins + 1)
    ece = 0.0
    for lo, hi in zip(edges[:-1], edges[1:], strict=True):
        m = (conf > lo) & (conf <= hi)
        if m.any():
            ece += m.mean() * abs(correct[m].mean() - conf[m].mean())
    return float(ece)


def softmax(logits: np.ndarray) -> np.ndarray:
    z = logits - logits.max(axis=1, keepdims=True)
    e = np.exp(z)
    return e / e.sum(axis=1, keepdims=True)


def classification_report(
    logits: np.ndarray,
    y: np.ndarray,
    genus_of: np.ndarray,
    family_of: np.ndarray,
    poisonous: np.ndarray,
) -> dict[str, float]:
    """Metrics for known-class samples.

    `genus_of` / `family_of` map species index -> genus / family index, `poisonous` is a
    per-species 0/1 array (NaN = unknown). Genus/family accuracy is derived from the species
    prediction so that it measures how wrong the mistakes are.
    """
    pred = logits.argmax(axis=1)
    probs = softmax(logits)
    out = {
        "top1": float((pred == y).mean()),
        "top5": topk_accuracy(logits, y, 5),
        "macro_f1": float(f1_score(y, pred, average="macro")),
        "genus_acc": float((genus_of[pred] == genus_of[y]).mean()),
        "family_acc": float((family_of[pred] == family_of[y]).mean()),
        "ece": expected_calibration_error(probs, y),
    }

    # Safety: of the truly poisonous samples, how often does top-1 land on a poisonous species,
    # and how often on a species labelled non-poisonous ("toxic -> edible" confusion).
    tox = np.nan_to_num(poisonous, nan=-1)
    true_toxic = tox[y] == 1
    if true_toxic.any():
        out["toxic_recall"] = float((tox[pred[true_toxic]] == 1).mean())
        out["toxic_to_nontoxic"] = float((tox[pred[true_toxic]] == 0).mean())
    return out
