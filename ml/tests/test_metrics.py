import numpy as np

from mantar.metrics import classification_report, expected_calibration_error, topk_accuracy


def test_topk_accuracy():
    logits = np.array([[0.1, 0.9, 0.0], [0.5, 0.1, 0.4], [0.2, 0.3, 0.5]])
    y = np.array([1, 2, 0])
    assert topk_accuracy(logits, y, 1) == 1 / 3
    assert topk_accuracy(logits, y, 2) == 2 / 3
    assert topk_accuracy(logits, y, 3) == 1.0


def test_ece_perfectly_calibrated_is_zero():
    probs = np.array([[1.0, 0.0], [0.0, 1.0]])
    assert expected_calibration_error(probs, np.array([0, 1])) == 0.0


def test_safety_metrics():
    # species 0 poisonous, 1 edible, 2 unknown; genus: {0,1} -> 0, {2} -> 1
    genus_of = np.array([0, 0, 1])
    family_of = np.array([0, 0, 0])
    poisonous = np.array([1.0, 0.0, np.nan])
    y = np.array([0, 0, 0, 1])
    logits = np.eye(3)[[0, 1, 2, 1]] * 10  # predictions: 0, 1, 2, 1
    r = classification_report(logits, y, genus_of, family_of, poisonous)
    assert r["top1"] == 0.5
    assert r["genus_acc"] == 0.75
    assert r["toxic_recall"] == 1 / 3
    assert r["toxic_to_nontoxic"] == 1 / 3


def test_conformal_sets_reach_coverage():
    from mantar.uncertainty import conformal_threshold, prediction_sets

    rng = np.random.default_rng(0)
    logits = rng.normal(size=(4000, 20))
    y = np.array([rng.choice(20, p=softmax_row) for softmax_row in _softmax(logits)])
    probs = _softmax(logits)
    qhat = conformal_threshold(probs[:2000], y[:2000], alpha=0.1)
    sets = prediction_sets(probs[2000:], qhat)
    coverage = sets[np.arange(2000), y[2000:]].mean()
    assert 0.87 < coverage < 0.94


def _softmax(x):
    e = np.exp(x - x.max(axis=1, keepdims=True))
    return e / e.sum(axis=1, keepdims=True)


def test_deterministic_raps_matches_app_rule():
    # Same example as the Dart test (app/test/assessment_test.dart): ranked 1, 2, 3, 0.
    from mantar.uncertainty import prediction_sets

    probs = np.array([[0.05, 0.6, 0.25, 0.1]])
    for qhat, expected in ((0.7, {1, 2}), (0.9, {1, 2, 3}), (1.0, {0, 1, 2, 3})):
        assert set(np.flatnonzero(prediction_sets(probs, qhat, seed=None)[0])) == expected
    raps = prediction_sets(probs, 0.9, seed=None, lam=0.1, k_reg=2)
    assert set(np.flatnonzero(raps[0])) == {1, 2}
