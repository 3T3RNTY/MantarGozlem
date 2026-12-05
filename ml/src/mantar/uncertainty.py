"""Calibration, conformal prediction sets and OOD scoring on classifier logits."""

import numpy as np
import torch
from sklearn.metrics import roc_auc_score

from mantar.metrics import softmax


def fit_temperature(logits: np.ndarray, y: np.ndarray, iters: int = 200) -> float:
    """Temperature scaling (Guo et al. 2017): one scalar minimising NLL on a held-out set."""
    lg, t = torch.from_numpy(logits).float(), torch.from_numpy(y).long()
    log_t = torch.zeros(1, requires_grad=True)
    opt = torch.optim.LBFGS([log_t], lr=0.1, max_iter=iters)

    def closure():
        opt.zero_grad()
        loss = torch.nn.functional.cross_entropy(lg / log_t.exp(), t)
        loss.backward()
        return loss

    opt.step(closure)
    return float(log_t.detach().exp())


def aps_scores(
    probs: np.ndarray, rng: np.random.Generator | None, lam: float = 0.0, k_reg: int = 0
) -> np.ndarray:
    """APS conformity scores for *every* class (Romano et al. 2020).

    score[i, c] = mass of classes ranked above c + U * p[i, c]; smaller = more conforming.
    With lam > 0 this is RAPS (Angelopoulos et al. 2021): classes ranked below k_reg pay a
    penalty lam per rank, which keeps sets small. rng=None gives the deterministic variant
    (U = 0) that the app implements; its sets are slightly larger but need no random numbers.
    """
    order = np.argsort(-probs, axis=1)
    sorted_p = np.take_along_axis(probs, order, axis=1)
    cum = np.cumsum(sorted_p, axis=1) - sorted_p
    u = 0.0 if rng is None else rng.random((len(probs), 1))
    penalty = lam * np.maximum(0, np.arange(1, probs.shape[1] + 1) - k_reg)
    scores = np.empty_like(probs)
    np.put_along_axis(scores, order, cum + u * sorted_p + penalty, axis=1)
    return scores


def conformal_threshold(
    probs: np.ndarray,
    y: np.ndarray,
    alpha: float,
    seed: int | None = 0,
    lam: float = 0.0,
    k_reg: int = 0,
) -> float:
    """Calibrate the (R)APS threshold so sets contain the true class with prob >= 1 - alpha.

    seed=None calibrates the deterministic variant (see aps_scores)."""
    s = aps_scores(probs, _rng(seed), lam, k_reg)[np.arange(len(y)), y]
    n = len(s)
    return float(np.quantile(s, min(1.0, np.ceil((n + 1) * (1 - alpha)) / n), method="higher"))


def prediction_sets(
    probs: np.ndarray, qhat: float, seed: int | None = 1, lam: float = 0.0, k_reg: int = 0
) -> np.ndarray:
    """Boolean (N, C) membership mask; the top-1 class is always included."""
    sets = aps_scores(probs, _rng(seed), lam, k_reg) <= qhat
    sets[np.arange(len(probs)), probs.argmax(axis=1)] = True
    return sets


def _rng(seed: int | None) -> np.random.Generator | None:
    return None if seed is None else np.random.default_rng(seed)


def energy_score(logits: np.ndarray, t: float = 1.0) -> np.ndarray:
    """Negative free energy (Liu et al. 2020): higher = more in-distribution."""
    z = logits / t
    m = z.max(axis=1)
    return t * (m + np.log(np.exp(z - m[:, None]).sum(axis=1)))


def ood_report(known_scores: np.ndarray, unknown_scores: np.ndarray) -> dict[str, float]:
    """AUROC and FPR@95%TPR of separating known (positive) from unknown samples."""
    y = np.r_[np.ones(len(known_scores)), np.zeros(len(unknown_scores))]
    s = np.r_[known_scores, unknown_scores]
    thr = np.quantile(known_scores, 0.05)  # keep 95% of known samples
    return {
        "auroc": float(roc_auc_score(y, s)),
        "fpr_at_95tpr": float((unknown_scores >= thr).mean()),
        "threshold_95tpr": float(thr),
    }


def msp(logits: np.ndarray, t: float = 1.0) -> np.ndarray:
    return softmax(logits / t).max(axis=1)
