"""Calibrate the trained student and export it for the app.

Two steps (the LiteRT converter has no Windows wheels, so step 2 runs in WSL):

    calibrate  (Windows, GPU)  cached student embeddings (tune_inference.py embed), averaged over
               the test-time views -> temperature (val), deterministic RAPS threshold (val),
               mushroom-gate threshold (val) -> test report + $MANTAR_DATA/exports/model_meta.json
    litert     (WSL, CPU)      two LiteRT models + model_meta.json in app/assets/models, with a
               parity check against the PyTorch model:
                 mantar_backbone.tflite  NHWC pixels in [0, 1] -> feature map (1, h, w, F)
                 mantar_head.tflite      average-pooled features (1, F) -> [calibrated logits (C),
                                         mushroom-gate logit, visual-trait logits (K)]
               The app pools the feature map itself, so the head can also score feature maps with
               regions left out: that is the on-device heatmap ("where did the model look?",
               app/lib/ml/explain.dart). Per photo the app averages the views' head outputs and
               applies the softmax (app/lib/ml/prediction.dart). Trait probes come from
               train_traits.py.

Examples:
    uv run python scripts/tune_inference.py embed  # then: ... evaluate
    uv run python scripts/export_student.py calibrate --tau 0.5 --views center flip
    python scripts/export_student.py litert        # inside the WSL export env, see README
"""

import argparse
import copy
import json
import shutil
from datetime import date

import numpy as np
import torch
import torch.nn.functional as F
from tqdm import tqdm

from mantar.data import (
    TTA_VIEWS,
    load_image,
    load_manifest,
    load_taxonomy,
    student_transforms,
)
from mantar.metrics import classification_report, expected_calibration_error, softmax
from mantar.models import StudentEncoder, load_head
from mantar.paths import APP_ASSETS, CHECKPOINTS, EXPORTS, STUDENT_VIEWS
from mantar.uncertainty import (
    conformal_threshold,
    energy_score,
    fit_temperature,
    ood_report,
    prediction_sets,
)

META = EXPORTS / "model_meta.json"
# ai_edge_quantizer recipes: INT8 weights; "dynamic" also quantizes activations on the fly
# (fast integer matmuls on CPU), "weight" dequantizes weights to float at load time.
QUANT_RECIPES = {"dynamic_int8": "dynamic_wi8_afp32", "weight_int8": "weight_only_wi8_afp32"}


def load_student(name: str, device: str) -> tuple[StudentEncoder, dict]:
    ck = torch.load(CHECKPOINTS / f"{name}_best.pt", map_location=device, weights_only=False)
    student = StudentEncoder(ck["arch"], ck["out_dim"])
    student.load_state_dict(ck["state_dict"])
    return student.to(device).eval(), ck


@torch.no_grad()
def cached_outputs(head, emb: np.ndarray, views: list[str], gate: dict, bs: int = 8192):
    """(balanced logits averaged over `views`, mean gate logit) from cached (N, V, D) embeddings."""
    idx = [TTA_VIEWS.index(v) for v in views]
    w, b = torch.from_numpy(gate["weight"]).cuda(), gate["bias"]
    logits, g = [], []
    for i in range(0, len(emb), bs):
        x = torch.from_numpy(np.ascontiguousarray(emb[i : i + bs][:, idx])).cuda().float()
        logits.append(head(x.flatten(0, 1))[0].view(*x.shape[:2], -1).mean(1).cpu())
        g.append((F.normalize(x, dim=-1) @ w + b).mean(1).cpu())
    return torch.cat(logits).numpy(), torch.cat(g).numpy()


def calibrate(args: argparse.Namespace) -> None:
    ck = torch.load(CHECKPOINTS / f"{args.student}_best.pt", map_location="cpu", weights_only=False)
    head, head_ck = load_head(CHECKPOINTS / f"{ck['head']}.pt")
    head = head.cuda()
    gate = torch.load(CHECKPOINTS / f"gate_{args.student}.pt", weights_only=False)
    tax = load_taxonomy()
    prior = args.tau * head_ck["log_prior"]

    full = load_manifest()
    df = full[full["split"].isin(["val", "test"])].rename_axis("row").reset_index()
    rows = np.load(STUDENT_VIEWS / "fungi_rows.npy")
    assert (rows == df["row"].to_numpy()).all(), "manifest changed: re-run tune_inference.py embed"
    emb = np.load(STUDENT_VIEWS / "fungi.npy", mmap_mode="r")
    logits, gate_logit = cached_outputs(head, emb, args.views, gate)
    logits += prior
    y = df["class_idx"].to_numpy()
    val = (df["split"] == "val").to_numpy()
    test = (df["split"] == "test").to_numpy()
    known = y >= 0

    t = fit_temperature(logits[val & known], y[val & known])
    probs = softmax(logits / t)
    qhat = conformal_threshold(
        probs[val & known], y[val & known], args.alpha, seed=None, lam=args.lam, k_reg=args.k_reg
    )
    tk = test & known
    sets = prediction_sets(probs[tk], qhat, seed=None, lam=args.lam, k_reg=args.k_reg)
    size = sets.sum(axis=1)
    tox = np.nan_to_num(tax["poisonous"].to_numpy(dtype=float), nan=0) == 1
    true_toxic = tox[y[tk]]

    # Gate threshold: accept `gate_keep` of the val mushrooms (known and unseen species alike).
    gate_thr = float(np.quantile(gate_logit[val], 1 - args.gate_keep))
    neg_emb = np.load(STUDENT_VIEWS / "negatives.npy")[gate["neg_test"]]  # unseen by the gate
    neg_logits, neg_gate = cached_outputs(head, neg_emb, args.views, gate)

    genus_of, family_of = tax["genus_idx"].to_numpy(), tax["family_idx"].to_numpy()
    poisonous = tax["poisonous"].to_numpy(dtype=float)
    report = classification_report(logits[tk], y[tk], genus_of, family_of, poisonous) | {
        "temperature": t,
        "ece_scaled": expected_calibration_error(probs[tk], y[tk]),
        "conf_top1": float(probs[tk].max(axis=1).mean()),
        "qhat": qhat,
        "coverage": float(sets[np.arange(tk.sum()), y[tk]].mean()),
        "set_size_mean": float(size.mean()),
        "set_size_median": float(np.median(size)),
        "toxic_warning_rate": float((sets[true_toxic] & tox).any(axis=1).mean()),
        "toxic_false_alarm": float((sets[~true_toxic] & tox).any(axis=1).mean()),
        "gate_accept_test_known": float((gate_logit[tk] >= gate_thr).mean()),
        "gate_accept_test_unseen": float((gate_logit[test & ~known] >= gate_thr).mean()),
        "gate_reject_negatives": float((neg_gate < gate_thr).mean()),
        "negatives_conf_top1": float(softmax((neg_logits + prior) / t).max(axis=1).mean()),
    }
    for source in ("fungitastic", "inat2021"):
        m = tk & (df["source"] == source).to_numpy()
        r = classification_report(logits[m], y[m], genus_of, family_of, poisonous)
        report |= {f"{source}_top1": r["top1"], f"{source}_top5": r["top5"]}
    ft = (df["source"] == "fungitastic").to_numpy()
    energy = energy_score(logits, t)
    ood = ood_report(energy[tk & ft], energy[test & ~known & ft])  # unseen FungiTastic species
    report |= {f"ood_energy_{k}": v for k, v in ood.items()}
    for k, v in report.items():
        print(f"{k:32s} {v:.4f}")

    meta = {
        "created": date.today().isoformat(),
        "student": args.student,
        "arch": ck["arch"],
        "teacher_head": ck["head"],
        "input_size": ck["size"],
        "layout": "NHWC",
        "input_range": [0.0, 1.0],
        "num_classes": len(tax),
        "output": "logits_gate",
        "views": args.views,
        "prior_tau": args.tau,
        "temperature": t,
        "alpha": args.alpha,
        "qhat": qhat,
        "raps_lambda": args.lam,
        "k_reg": args.k_reg,
        "gate_threshold": gate_thr,
        "gate_keep": args.gate_keep,
        "test_report": report,
    }
    EXPORTS.mkdir(parents=True, exist_ok=True)
    META.write_text(json.dumps(meta, indent=1))
    print(f"wrote {META}")


class HeadModel(torch.nn.Module):
    """Pooled backbone features (N, F) -> [(head logits + tau * log prior) / temperature,
    mushroom-gate logit, trait logits]. Exactly the student's own head (timm's conv_head + norm,
    then the projection into the teacher's embedding space), applied after the average pool."""

    def __init__(self, student, head, log_prior, meta: dict, gate: dict, traits: dict):
        super().__init__()
        self.student, self.head = student, head
        prior = meta["prior_tau"] * torch.as_tensor(log_prior, dtype=torch.float32)
        self.register_buffer("log_prior", prior)
        self.temperature = meta["temperature"]
        self.register_buffer("gate_w", torch.as_tensor(gate["weight"], dtype=torch.float32))
        self.gate_b = float(gate["bias"])
        self.register_buffer("trait_w", torch.as_tensor(traits["weight"], dtype=torch.float32))
        self.register_buffer("trait_b", torch.as_tensor(traits["bias"], dtype=torch.float32))

    def forward(self, pooled: torch.Tensor) -> torch.Tensor:
        x = self.student.backbone.forward_head(pooled[:, :, None, None], pre_logits=True)
        emb = self.student.proj(x)
        logits = (self.head(emb)[0] + self.log_prior) / self.temperature
        unit = F.normalize(emb, dim=-1)
        gate = unit @ self.gate_w + self.gate_b
        traits = unit @ self.trait_w.T + self.trait_b
        return torch.cat([logits, gate[:, None], traits], dim=-1)


class BackboneModel(torch.nn.Module):
    """NHWC pixels in [0, 1] -> NHWC feature map, before the average pool."""

    def __init__(self, student):
        super().__init__()
        self.student = student

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        s = self.student
        x = (x.permute(0, 3, 1, 2) - s.mean) / s.std
        return s.backbone.forward_features(x).permute(0, 2, 3, 1)


class AppModel(torch.nn.Module):
    """The reference for parity: backbone -> average pool -> head, for one test-time view."""

    def __init__(self, backbone: BackboneModel, head: HeadModel):
        super().__init__()
        self.backbone, self.head = backbone, head

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.head(self.backbone(x).mean(dim=(1, 2)))


def convert(model: torch.nn.Module, sample: torch.Tensor, name: str, quant: str):
    """PyTorch -> app/assets/models/<name>.tflite (optionally INT8 weights); returns the path."""
    import litert_torch  # only installed in the WSL export env (scripts/setup_export_wsl.sh)

    # The converter can't lower exact (erf) GELU; the tanh approximation differs by < 1e-3 per
    # activation. Only the exported copy uses it - parity is measured against the original.
    exported = copy.deepcopy(model)
    for m in exported.modules():
        if isinstance(m, torch.nn.GELU):
            m.approximate = "tanh"
    fp32_path = EXPORTS / f"{name}_fp32.tflite"
    litert_torch.convert(exported, (sample,)).export(str(fp32_path))

    final = APP_ASSETS / "models" / f"{name}.tflite"
    final.parent.mkdir(parents=True, exist_ok=True)
    if quant == "none":
        shutil.copyfile(fp32_path, final)
    else:
        from ai_edge_quantizer import quantizer, recipe

        qt = quantizer.Quantizer(str(fp32_path))
        qt.load_quantization_recipe(getattr(recipe, QUANT_RECIPES[quant])())
        final.unlink(missing_ok=True)
        qt.quantize().export_model(str(final))
    return final


def litert(args: argparse.Namespace) -> None:
    meta = json.loads(META.read_text())
    student, ck = load_student(meta["student"], "cpu")
    head, head_ck = load_head(CHECKPOINTS / f"{ck['head']}.pt")
    gate = torch.load(CHECKPOINTS / f"gate_{meta['student']}.pt", weights_only=False)
    traits = torch.load(CHECKPOINTS / "traits_probe.pt", weights_only=False)
    backbone = BackboneModel(student).eval()
    head_model = HeadModel(student, head, head_ck["log_prior"], meta, gate, traits).eval()
    model = AppModel(backbone, head_model).eval()
    size = meta["input_size"]
    with torch.no_grad():
        fmap = backbone(torch.rand(1, size, size, 3))

    paths = (
        convert(backbone, torch.rand(1, size, size, 3), "mantar_backbone", args.quant),
        convert(head_model, torch.rand(1, fmap.shape[-1]), "mantar_head", args.quant),
    )
    (APP_ASSETS / "models" / "mantar.tflite").unlink(missing_ok=True)  # old single-graph export
    parity = check_parity(model, paths, size, args.parity_images, len(traits["traits"]))
    size_mb = sum(p.stat().st_size for p in paths) / 2**20
    print(f"backbone + head ({args.quant}) {size_mb:.1f} MiB | " +
          " | ".join(f"{k} {v:.4g}" for k, v in parity.items()))  # fmt: skip

    app_meta = {k: v for k, v in meta.items() if k != "test_report"} | {
        "output": "split",
        "feature_size": fmap.shape[1],
        "feature_channels": fmap.shape[-1],
        "traits": [
            {k: t[k] for k in ("id", "en", "tr", "threshold", "photo")} for t in traits["traits"]
        ],
        "quantization": args.quant,
        "tflite_mib": round(size_mb, 1),
        "parity": parity,
    }
    (APP_ASSETS / "models" / "model_meta.json").write_text(json.dumps(app_meta, indent=1))
    print(f"wrote {APP_ASSETS / 'models'}")


def check_parity(model: AppModel, paths, size: int, n: int, n_traits: int) -> dict[str, float]:
    """The shipped backbone + head .tflite files, chained as in the app (average pool between
    them), vs the exact PyTorch model on real validation images preprocessed the same way as in
    the app (resize + centre crop, [0, 1], NHWC)."""
    from ai_edge_litert.interpreter import Interpreter

    backbone, head = (Interpreter(model_path=str(p)) for p in paths)
    backbone.allocate_tensors()
    head.allocate_tensors()

    def lite(x: np.ndarray) -> np.ndarray:
        backbone.set_tensor(backbone.get_input_details()[0]["index"], x)
        backbone.invoke()
        fmap = backbone.get_tensor(backbone.get_output_details()[0]["index"])
        head.set_tensor(head.get_input_details()[0]["index"], fmap.mean(axis=(1, 2)))
        head.invoke()
        return head.get_tensor(head.get_output_details()[0]["index"])

    full = load_manifest()
    df = full[(full["split"] == "val") & (full["class_idx"] >= 0)].sample(n, random_state=0)
    tf = student_transforms(size)[1]
    agree = hit_torch = hit_lite = 0
    max_diff = max_gate_diff = max_trait_diff = 0.0
    c = -1 - n_traits  # index of the gate logit
    for path, y in tqdm(zip(df["path"], df["class_idx"], strict=True), total=n, desc="parity"):
        x = load_image(path, tf).float().div(255).permute(1, 2, 0)[None]
        with torch.no_grad():
            o_torch = model(x)[0].numpy()
        o_lite = lite(x.numpy())[0]
        # One centre view; class probabilities = softmax over the class logits only.
        p_torch, p_lite = softmax(o_torch[None, :c])[0], softmax(o_lite[None, :c])[0]
        max_gate_diff = max(max_gate_diff, abs(float(o_lite[c]) - float(o_torch[c])))
        trait_diff = float(np.abs(o_lite[c + 1 :] - o_torch[c + 1 :]).max())
        max_trait_diff = max(max_trait_diff, trait_diff)
        agree += int(p_torch.argmax() == p_lite.argmax())
        hit_torch += int(p_torch.argmax() == y)
        hit_lite += int(p_lite.argmax() == y)
        max_diff = max(max_diff, float(np.abs(p_torch - p_lite).max()))
    return {
        "top1_agreement": agree / n,
        "top1_torch": hit_torch / n,
        "top1_litert": hit_lite / n,
        "max_prob_diff": max_diff,
        "max_gate_diff": max_gate_diff,
        "max_trait_diff": max_trait_diff,
    }


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    sub = p.add_subparsers(dest="step", required=True)
    c = sub.add_parser("calibrate", help="temperature + conformal threshold (Windows, GPU)")
    c.add_argument("--student", default="student_mnv4m")
    c.add_argument("--alpha", type=float, default=0.1)
    c.add_argument("--lam", type=float, default=0.01)
    c.add_argument("--k-reg", type=int, default=5)
    c.add_argument("--tau", type=float, default=1.0, help="class-prior strength (tune_inference)")
    c.add_argument("--views", nargs="+", choices=TTA_VIEWS, default=["center"])
    c.add_argument("--gate-keep", type=float, default=0.98, help="share of val mushrooms accepted")
    c.set_defaults(run=calibrate)
    lt = sub.add_parser("litert", help="convert to app/assets/models/*.tflite (WSL)")
    lt.add_argument("--parity-images", type=int, default=500)
    lt.add_argument("--quant", choices=["none", *QUANT_RECIPES], default="weight_int8")
    lt.set_defaults(run=litert)
    args = p.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
