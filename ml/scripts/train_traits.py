"""Visual traits ("red cap", "white spots", "ring on stem", "pores") for the app's explanations.

FungiTastic ships a VLM-written caption for almost every image. One caption can be wrong, but
over thousands of images they are a cheap weak label for what a photo *shows*:

    labels    parse every FungiTastic caption (train/val/test) into binary trait labels: colour
              words next to cap / stem / gills, and keywords for structures and shapes, skipping
              negated mentions ("no ring", "gills are not visible")
              -> $MANTAR_DATA/processed/trait_labels.parquet
    train     one logistic-regression probe per trait on the L2-normalised teacher embedding
              (train split), so it also works on the student's embedding (same space).
              Report: AUROC on FungiTastic 2023 for the teacher, the student (mean of the app's
              test-time views) and species never seen in training (the probe must read the
              image, not recognise the species). Each trait's display threshold is the best-F1
              one on val (student); traits below --min-auroc are dropped, and only traits with
              at least --photo-auroc are shown as "seen in your photo" (the others are too
              noisy for one image but fine averaged over a species). Species profiles = mean
              probe probability over each species' training images (all classes, also iNat-only
              ones without captions).
              -> checkpoints/traits_probe.pt, checkpoints/trait_profiles.parquet

Examples:
    uv run python scripts/train_traits.py labels
    uv run python scripts/train_traits.py train
"""

import argparse
import re
from multiprocessing import Pool

import numpy as np
import pandas as pd
import torch
import torch.nn.functional as F
from sklearn.metrics import precision_recall_curve, roc_auc_score

from mantar.data import TTA_VIEWS, load_manifest
from mantar.paths import CHECKPOINTS, FEATURES, PROCESSED, RAW, STUDENT_VIEWS

FT_META = RAW / "FungiTastic" / "metadata" / "FungiTastic"
FT_FILES = {
    "train": "FungiTastic-Train.csv",
    "val": "FungiTastic-OpenSet-Val.csv",
    "test": "FungiTastic-OpenSet-Test.csv",
}
LABELS = PROCESSED / "trait_labels.parquet"

# Trait id -> (English, Turkish). Order = probe output order = app order.
PARTS = {"cap": ("cap", "şapka"), "stem": ("stem", "sap"), "gills": ("gills", "lameller")}
COLOURS = {
    "white": ("white", "beyaz"),
    "cream": ("cream", "krem"),
    "yellow": ("yellow", "sarı"),
    "orange": ("orange", "turuncu"),
    "red": ("red", "kırmızı"),
    "pink": ("pink", "pembe"),
    "purple": ("purple", "mor"),
    "brown": ("brown", "kahverengi"),
    "dark": ("dark", "koyu"),
    "grey": ("grey", "gri"),
    "green": ("green", "yeşil"),
    "blue": ("blue", "mavi"),
}
FEATURES_RE = {
    "spots": (
        r"spots|spotted|dots|dotted|warts|warty|flecks|speckles|speckled",
        "spots or warts",
        "benekler / siğiller",
    ),
    "scales": (r"scales|scaly|shaggy", "scaly or shaggy", "pullu / püsküllü"),
    # Captions use "ring" mostly for colour zones on the cap; only stem rings count.
    "ring": (
        r"annulus|skirt|ring (?:on|around|encircling|near the top of) (?:the|its|a) "
        r"(?:stem|stalk)|(?:stem|stalk) (?:has|with|bears) an? (?:\w+ )?ring",
        "ring on stem",
        "sapta halka",
    ),
    "volva": (r"volva|sac-like|cup-like base", "sac (volva) at base", "dipte çanak (volva)"),
    "gills": (r"(?<!false )gills|lamellae", "gills", "lameller"),
    "pores": (
        r"pores|porous|tubes|sponge-like underside|spongy underside",
        "pores underneath",
        "altta gözenekler",
    ),
    "teeth": (r"teeth|spines|spiny|tooth-like", "spines / teeth", "dikenler"),
    "ridges": (
        r"ridges|false gills|wrinkles|wrinkled",
        "ridges / wrinkles",
        "sırtlar / kırışıklar",
    ),
    "honeycomb": (r"honeycomb|pitted|pits", "honeycomb pits", "petek gibi çukurlar"),
    "slimy": (r"slimy|sticky|slick|viscid", "slimy or sticky", "kaygan / yapışkan"),
    "bracket": (
        r"bracket|brackets|shelf|shelves|shelf-like|fan-shaped|semicircular",
        "bracket / shelf",
        "raf (konsol) biçimi",
    ),
    "cluster": (
        r"cluster|clusters|clustered|clump|clumps|tufts?",
        "growing in clusters",
        "küme hâlinde",
    ),
    "funnel": (
        r"funnel|funnel-shaped|vase-shaped|trumpet|trumpet-shaped",
        "funnel shape",
        "huni biçimi",
    ),
    "conical": (r"conical|cone-shaped|bell-shaped", "conical / bell cap", "konik / çan şapka"),
    "ball": (r"puffballs?|spherical|ball-shaped|globular", "round ball", "yuvarlak top"),
    "coral": (
        r"coral|coral-like|branching|antler-like|finger-like",
        "coral-like branches",
        "mercan gibi dallar",
    ),
    "cup": (
        r"cup-shaped|disc-shaped|disk-shaped|saucer|bowl-shaped",
        "cup / disc shape",
        "kase / disk biçimi",
    ),
    "jelly": (r"jelly|jelly-like|gelatinous|translucent", "jelly-like", "jöle gibi"),
    "crust": (r"crust|crust-like|encrusting|resupinate", "crust on wood", "kabuk gibi yayılan"),
    "velvety": (r"velvety|fuzzy|hairy|downy|felty", "velvety / hairy", "kadifemsi / tüylü"),
}
WOOD_RE = re.compile(
    r"\b(?:on|from|attached to|growing out of|emerging from)\s+(?:a|an|the|some)?\s*(?:\w+\s+)?"
    r"(?:tree|trees|trunk|log|logs|wood|branch|branches|stump|bark|twig|twigs|timber)\b"
)
NEGATIONS = {"no", "not", "without", "lacks", "lacking", "absent", "none", "nor", "neither"}
COPULA = {"is", "are", "appears", "appear", "seems", "seem", "looks", "look", "has", "have"}
# Other things a colour word can belong to ("a white ring", "brown leaves").
OBJECTS = {"spots", "dots", "warts", "flecks", "patches", "scales", "ring", "base", "edge",
           "edges", "background", "leaves", "moss", "grass", "soil", "ground", "wood", "log",
           "underside", "rim", "margin", "center", "centre"}  # fmt: skip
# Words that end a "colour ... part" phrase.
STOP = OBJECTS | {"with", "on", "against", "of", "while", "but", "color", "colour", "colored",
                  "hue", "tone", "shade"} | set(PARTS) | {
                      "caps", "stems", "stalk", "stalks", "stipe"}  # fmt: skip
PART_WORDS = {"cap": "cap", "caps": "cap", "pileus": "cap", "stem": "stem", "stems": "stem",
              "stalk": "stem", "stalks": "stem", "stipe": "stem", "gills": "gills"}  # fmt: skip
# A colour phrase never reaches across these ("the cap is X and the stem is Y").
BREAKS = {"the", "its", "their", "this", "that", "which", "while", "but", "whereas"}
TOKEN = re.compile(r"[a-z]+(?:-[a-z]+)*")
FEATURE_PATTERNS = {k: re.compile(rf"\b(?:{p})\b") for k, (p, _, _) in FEATURES_RE.items()}
COLOUR_WORDS = {
    "white": "white", "whitish": "white", "cream": "cream", "creamy": "cream", "beige": "cream",
    "ivory": "cream", "buff": "cream", "off-white": "cream", "yellow": "yellow",
    "yellowish": "yellow", "golden": "yellow", "lemon": "yellow", "orange": "orange",
    "orangish": "orange", "red": "red", "reddish": "red", "scarlet": "red", "crimson": "red",
    "pink": "pink", "pinkish": "pink", "salmon": "pink", "purple": "purple",
    "purplish": "purple", "violet": "purple", "lilac": "purple", "lavender": "purple",
    "brown": "brown", "brownish": "brown", "tan": "brown", "ochre": "brown", "chestnut": "brown",
    "rust": "brown", "rusty": "brown", "caramel": "brown", "cinnamon": "brown", "black": "dark",
    "blackish": "dark", "charcoal": "dark", "chocolate": "dark", "grey": "grey", "gray": "grey",
    "greyish": "grey", "grayish": "grey", "green": "green", "greenish": "green",
    "olive": "green", "blue": "blue", "bluish": "blue",
}  # fmt: skip
DARKENS = {"brown", "grey", "red", "purple"}  # "dark brown" etc. -> dark


def trait_names() -> dict[str, tuple[str, str]]:
    """{trait id: (English, Turkish)} for all candidate traits, in a fixed order."""
    out = {}
    for part, (p_en, p_tr) in PARTS.items():
        for c, (c_en, c_tr) in COLOURS.items():
            out[f"{part}_{c}"] = (f"{c_en} {p_en}", f"{c_tr} {p_tr}")
    for k, (_, en, tr) in FEATURES_RE.items():
        out[k] = (en, tr)
    out["on_wood"] = ("growing on wood", "odun üzerinde")
    return out


def colours(tokens: list[str]) -> list[str | None]:
    """Colour named by each token. Hyphenated words take their last part ("reddish-brown" is
    brown, "yellowish-white" white); "dark brown" / "dark-brown" / "black" count as dark only."""
    out: list[str | None] = []
    for i, t in enumerate(tokens):
        c = COLOUR_WORDS.get(t) or COLOUR_WORDS.get(t.split("-")[-1])
        dark_prefix = t.startswith("dark-") or (i > 0 and tokens[i - 1] == "dark")
        out.append("dark" if c in DARKENS and dark_prefix else c)
    return out


def negated(before: list[str], after: list[str]) -> bool:
    """True for "no ring", "without gills", "the gills are not visible" (5 words before and
    4 after the match)."""
    tail = " ".join(after[:4])
    return bool(NEGATIONS & set(before[-5:])) or bool(
        re.match(r"(?:\w+ )?(?:is|are) (?:not|barely|hardly)\b|(?:\w+ )?(?:aren|isn)\b", tail)
    )


def parse_caption(text: str) -> list[str]:
    """Trait ids mentioned (not negated) in one caption."""
    if not isinstance(text, str):
        return []
    found = set()
    for sentence in re.split(r"(?<=[.!?])\s+|\n+", text.lower()):
        for k, rx in FEATURE_PATTERNS.items():
            for m in rx.finditer(sentence):
                before = TOKEN.findall(sentence[: m.start()])
                if not negated(before, TOKEN.findall(sentence[m.end() :])):
                    found.add(k)
                    break
        tokens = TOKEN.findall(sentence)
        cols = colours(tokens)
        for i, t in enumerate(tokens):
            part = PART_WORDS.get(t)
            if part is None or negated(tokens[:i], tokens[i + 1 :]):
                continue
            # "red and white cap", "dark brown, glossy cap": colours just before the part.
            j = i - 1
            while j >= 0 and i - j <= 4 and tokens[j] not in STOP | BREAKS | {"a", "an"}:
                if cols[j]:
                    found.add(f"{part}_{cols[j]}")
                j -= 1
            # "the cap is bright red", "the stem appears to be pale yellow": after a copula.
            # Colours followed by another part belong to that one ("the cap is on a white stem").
            if i + 1 < len(tokens) and tokens[i + 1] in COPULA:
                after = set()
                for j in range(i + 2, min(len(tokens), i + 8)):
                    if tokens[j] in PART_WORDS or tokens[j] in OBJECTS:
                        after.clear()
                        break
                    if tokens[j] in STOP | BREAKS | NEGATIONS:
                        break
                    if cols[j]:
                        after.add(cols[j])
                found |= {f"{part}_{c}" for c in after}
        if WOOD_RE.search(sentence):
            found.add("on_wood")
    return sorted(found)


def labels(args: argparse.Namespace) -> None:
    frames = []
    for split, fname in FT_FILES.items():
        df = pd.read_csv(FT_META / fname, usecols=["filename", "captions"], low_memory=False)
        df["path"] = f"raw/FungiTastic/FungiTastic/{split}/300p/" + df["filename"]
        frames.append(df)
    df = pd.concat(frames, ignore_index=True)
    with Pool(args.workers) as pool:
        found = pool.map(parse_caption, df["captions"].tolist(), chunksize=2000)
    names = list(trait_names())
    y = np.zeros((len(df), len(names)), dtype=bool)
    col = {n: i for i, n in enumerate(names)}
    for r, traits in enumerate(found):
        for t in traits:
            y[r, col[t]] = True
    out = pd.DataFrame(y, columns=names)
    out.insert(0, "path", df["path"])
    out.insert(1, "has_caption", df["captions"].notna().to_numpy())
    out.to_parquet(LABELS, index=False)
    prev = out[names][out["has_caption"]].mean().sort_values(ascending=False)
    print(prev.to_string(float_format=lambda v: f"{100 * v:.1f}%"))
    print(f"wrote {LABELS}")


# Unit-length embeddings are multiplied by this before the probe (folded into the saved
# weights), otherwise the logits need huge weights and the probe underfits.
SCALE = 16.0


def fit_probe(x: torch.Tensor, y: torch.Tensor, epochs: int, wd: float) -> torch.nn.Linear:
    torch.manual_seed(0)
    x = x * SCALE
    probe = torch.nn.Linear(x.shape[1], y.shape[1])
    opt = torch.optim.AdamW(probe.parameters(), lr=1e-2, weight_decay=wd)
    bs = 8192
    steps = epochs * (len(x) // bs)
    sched = torch.optim.lr_scheduler.OneCycleLR(opt, 1e-2, total_steps=steps, pct_start=0.1)
    for _ in range(epochs):
        perm = torch.randperm(len(x))
        for i in range(0, len(perm) - bs + 1, bs):
            b = perm[i : i + bs]
            loss = F.binary_cross_entropy_with_logits(probe(x[b]), y[b])
            opt.zero_grad()
            loss.backward()
            opt.step()
            sched.step()
    with torch.no_grad():
        probe.weight *= SCALE  # now applies to unit-length embeddings directly
    return probe.eval()


@torch.no_grad()
def probs(probe: torch.nn.Linear, x: np.ndarray, bs: int = 65536) -> np.ndarray:
    out = []
    for i in range(0, len(x), bs):
        xb = F.normalize(torch.from_numpy(np.ascontiguousarray(x[i : i + bs])).float(), dim=-1)
        out.append(torch.sigmoid(probe(xb)).numpy())
    return np.concatenate(out)


def train(args: argparse.Namespace) -> None:
    lab = pd.read_parquet(LABELS)
    names = [n for n in trait_names() if lab.loc[lab["has_caption"], n].mean() >= args.min_prev]
    full = load_manifest().rename_axis("row").reset_index()
    df = full.merge(lab[lab["has_caption"]], on="path", how="inner")
    feats = np.load(FEATURES / args.features / "feats.npy", mmap_mode="r")

    tr = df[df["split"] == "train"]
    x_tr = F.normalize(torch.from_numpy(np.ascontiguousarray(feats[tr["row"]])).float(), dim=-1)
    y_tr = torch.from_numpy(tr[names].to_numpy(dtype=np.float32))
    probe = fit_probe(x_tr, y_tr, args.epochs, args.wd)

    # Student embeddings (cached by tune_inference.py embed) for val/test, mean over views.
    s_rows = np.load(STUDENT_VIEWS / "fungi_rows.npy")
    s_emb = np.load(STUDENT_VIEWS / "fungi.npy", mmap_mode="r")
    pos = pd.Series(np.arange(len(s_rows)), index=s_rows)
    view_idx = [TTA_VIEWS.index(v) for v in args.views]

    def student_probs(sub: pd.DataFrame) -> np.ndarray:
        e = np.asarray(s_emb[pos[sub["row"]].to_numpy()][:, view_idx], dtype=np.float32)
        e = e / np.linalg.norm(e, axis=-1, keepdims=True)
        return probs(probe, e.mean(axis=1))

    va, te = df[df["split"] == "val"], df[df["split"] == "test"]
    p_va_s, p_te_s = student_probs(va), student_probs(te)
    p_te_t = probs(probe, feats[te["row"]])
    unseen = (te["class_idx"] < 0).to_numpy()

    rows, keep = [], []
    for k, n in enumerate(names):
        y_va, y_te = va[n].to_numpy(), te[n].to_numpy()
        auc_t = roc_auc_score(y_te, p_te_t[:, k])
        auc_s = roc_auc_score(y_te, p_te_s[:, k])
        auc_u = roc_auc_score(y_te[unseen], p_te_s[unseen, k]) if y_te[unseen].any() else np.nan
        # Threshold: best F1 on val. Captions often leave out what is visible, so precision and
        # recall against them are lower bounds.
        prec, rec, thr = precision_recall_curve(y_va, p_va_s[:, k])
        f1 = 2 * prec[:-1] * rec[:-1] / np.maximum(prec[:-1] + rec[:-1], 1e-9)
        thr_k = float(thr[f1.argmax()])
        shown = p_te_s[:, k] >= thr_k
        rows.append(
            {"trait": n, "prevalence": y_te.mean(), "auroc_teacher": auc_t,
             "auroc_student": auc_s, "auroc_unseen_species": auc_u, "threshold": thr_k,
             "test_precision": y_te[shown].mean() if shown.any() else np.nan,
             "test_recall": shown[y_te].mean()}
        )  # fmt: skip
        if auc_s >= args.min_auroc:
            keep.append(k)
    rep = pd.DataFrame(rows)
    with pd.option_context("display.width", 200, "display.precision", 3):
        print(rep.to_string(index=False))
    kept = [names[k] for k in keep]
    print(f"kept {len(kept)}/{len(names)} traits (student AUROC >= {args.min_auroc})")

    # Species profiles over each class's training images (teacher embeddings; all sources).
    train_rows = full[(full["split"] == "train") & (full["class_idx"] >= 0)]
    p_all = probs(probe, feats[train_rows["row"].to_numpy()])[:, keep]
    prof = pd.DataFrame(p_all, columns=kept).groupby(train_rows["class_idx"].to_numpy()).mean()
    prof.index.name = "class_idx"
    prof.reset_index().to_parquet(CHECKPOINTS / "trait_profiles.parquet", index=False)

    tn = trait_names()
    torch.save(
        {
            "weight": probe.weight.detach()[keep].numpy(),
            "bias": probe.bias.detach()[keep].numpy(),
            "traits": [
                {
                    "id": n,
                    "en": tn[n][0],
                    "tr": tn[n][1],
                    "threshold": rep.loc[k, "threshold"],
                    "auroc": rep.loc[k, "auroc_student"],
                    "photo": bool(rep.loc[k, "auroc_student"] >= args.photo_auroc),
                }
                for k, n in zip(keep, kept, strict=True)
            ],  # fmt: skip
            "report": rep.to_dict("records"),
        },
        CHECKPOINTS / "traits_probe.pt",
    )
    rep.to_csv(CHECKPOINTS / "traits_report.csv", index=False)
    print(f"wrote {CHECKPOINTS / 'traits_probe.pt'} and trait_profiles.parquet")


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    sub = p.add_subparsers(dest="step", required=True)
    lb = sub.add_parser("labels")
    lb.add_argument("--workers", type=int, default=8)
    lb.set_defaults(run=labels)
    t = sub.add_parser("train")
    t.add_argument("--features", default="bioclip2")
    t.add_argument("--views", nargs="+", choices=TTA_VIEWS, default=list(TTA_VIEWS))
    t.add_argument("--min-prev", type=float, default=0.003, help="min share of captions")
    t.add_argument("--min-auroc", type=float, default=0.76)
    t.add_argument("--photo-auroc", type=float, default=0.82)
    t.add_argument("--epochs", type=int, default=30)
    t.add_argument("--wd", type=float, default=1e-4)
    t.set_defaults(run=train)
    args = p.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
