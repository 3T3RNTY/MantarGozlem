# MantarGozlem — Project Plan

Offline mobile app that identifies mushrooms from a photo, lists the possible species, and shows
information (edibility/toxicity, how common it is, lookalikes, links for further reading).

**Context:** visual-processing course project + portfolio piece.
**Hard requirements:** global species coverage, fully offline inference, honest uncertainty.

---

## 1. Requirements

| # | Requirement | Design consequence |
|---|---|---|
| R1 | As many species as possible, worldwide | Merge several datasets under one taxonomy (GBIF IDs); long-tail training; hierarchical fallback (species → genus → family) |
| R2 | Show *possible* species + info / links | Output a **prediction set** (conformal prediction), not a single answer; offline species knowledge base |
| R3 | Works with no signal | All models + knowledge base bundled on-device; size budget ≈ 60–120 MB |
| R4 | Modern visual-processing techniques | Foundation-model teacher, distillation, detection/segmentation, retrieval, OOD detection, explainability |
| R5 | Reliable / safe | Never says "safe to eat"; toxic-in-candidates warning; "unknown" answer; calibrated confidence |

---

## 2. System overview

```
 Photo(s) ──► [1] Quality check ──► [2] Mushroom detector ──► crop(s)
                (blur/exposure)        (YOLO-family, on-device)
                                              │
                                              ▼
                         [3] Embedding model (distilled ViT / MobileNetV4)
                                │                         │
                                ▼                         ▼
                   [4a] Classifier head          [4b] k-NN retrieval over
                   (species + genus + family)        reference-image gallery
                                │                         │
                                └──────────┬──────────────┘
                                           ▼
                [5] Fusion + metadata prior (month, coarse location)
                                           ▼
                [6] OOD / "not sure" gate  ──►  "Unknown / not a mushroom"
                                           ▼
                [7] Conformal prediction set (e.g. 90% coverage)
                                           ▼
                [8] Knowledge base lookup ──► Result screen
                    (edibility, rarity, lookalikes, links)   + Grad-CAM heatmap
                                                              + similar reference photos
```

---

## 3. Data

### 3.1 Image datasets

| Dataset | Content | Use |
|---|---|---|
| **FungiTastic (CVPR-W 2025)** | DF20 successor: ~350k observations, ~5–6k species, metadata, masks (Mini), few-shot + open-set splits; 300 px release ≈ 14.5 GB | **Core training set**; open-set / few-shot evaluation; Mini masks → detector training |
| **Danish Fungi 2020 (DF20)** | ~300k images, 1,604 species (contained in FungiTastic) | Literature comparison only |
| **iNaturalist 2021 — Fungi** | Global research-grade observations | Global coverage |
| **iNaturalist / GBIF research-grade exports** | Extra observations queried per taxon | Fill missing / non-European species (Americas, Asia, Türkiye, …) |
| **Mushroom Observer (MO106 + API)** | Community-verified, North America heavy | Extra coverage + external test set |
| **FGVCx Fungi 2018** | ~85k images | Optional extra data |
| Negatives (COCO/Open Images subsets: leaves, moss, rocks, hands, food) | Non-mushroom images | Train "not a mushroom" gate + OOD eval |

### 3.2 Data pipeline
1. **Download** via scripts (never commit raw images). Keep per-image license + attribution.
2. **Taxonomy unification:** map every label to a **GBIF backbone taxon ID**; resolve synonyms; keep
   `species → genus → family → order` for hierarchical labels.
3. **Cleaning:** dedupe (perceptual hash + embedding near-duplicates), drop tiny/corrupt images,
   drop non-mushroom photos (spore prints, microscopy) using a zero-shot CLIP/BioCLIP filter.
4. **Splitting:** split **by observation** (never the same specimen in train and test); additionally keep
   a **time-based test split** (newest year) as DF20 does, to measure real-world generalization.
5. **Species threshold:** species with ≥ N images (e.g. 20) go into the classifier head; rarer species
   still go into the **retrieval gallery** and the genus-level head, so coverage stays maximal.
6. **Auto-labeling for the detector:** generate bounding boxes / masks with **Grounding DINO + SAM 2**,
   spot-check a sample by hand, then train the on-device detector on them.

### 3.3 Knowledge base (offline, bundled as SQLite)
Per species (keyed by GBIF ID):
- Scientific name, common names (multi-language incl. Turkish where available), taxonomy
- **Edibility / toxicity** (edible, edible-with-caution, inedible, poisonous, deadly, unknown) + toxin type
- **Commonness** — derived from GBIF / iNaturalist observation counts (global + per continent)
- Season, habitat, distribution, key features, **known lookalikes** (esp. toxic ones)
- Short description (Wikipedia summary, CC BY-SA, attributed)
- **Links:** Wikipedia, iNaturalist taxon page, GBIF, MushroomExpert / First Nature when available
- Source + license for every field

Sources: GBIF API, Wikidata (edibility / "mycological characteristic" properties), Wikipedia,
iNaturalist API. Edibility fields are reviewed manually for the most common and all deadly species.

---

## 4. Vision / ML techniques

| Stage | Technique | Why it's relevant |
|---|---|---|
| Teacher model | **Foundation models:** frozen BioCLIP 2 embeddings + trained head, then **LoRA / PEFT** fine-tuning of a ViT-B (BioCLIP / DINOv3) | State-of-the-art fine-grained biology recognition, fits 8 GB VRAM |
| Long-tail learning | Logit adjustment / balanced softmax, class-balanced sampling | Fungi data is extremely long-tailed |
| Augmentation | RandAugment/TrivialAugment, Mixup/CutMix, random-resized crop | Robustness to field photos |
| Hierarchical labels | Multi-head species/genus/family loss | Graceful fallback ("probably *Amanita* sp.") |
| Student (mobile) model | **Knowledge distillation** into MobileNetV4 / EfficientViT / MobileCLIP-S | Small fast model that keeps teacher accuracy |
| Compression | **INT8 quantization** (PTQ, then QAT if needed) | Size + speed on phones |
| Detection | **YOLO11n-class detector** trained on SAM 2-auto-labeled boxes | Crop the mushroom, ignore background |
| Retrieval | Embedding k-NN over a reference gallery (FAISS offline → compact on-device index) | Covers rare species; shows *visually similar reference photos* as evidence |
| Metadata fusion | Month + coarse region prior (as in DF20 paper) | Proven accuracy boost |
| Multi-view | Fuse predictions from several photos (cap, gills, stem) | Experts never ID from one angle |
| OOD / unknown | Energy score / Mahalanobis on embeddings + non-mushroom gate | Honest "I don't know" |
| Calibration | Temperature scaling | Displayed confidences mean something |
| Uncertainty output | **Conformal prediction sets** | "Possible species" list with a coverage guarantee |
| Explainability | CAM heatmaps on-device (feature map × head weights, no gradients needed); Grad-CAM / attention rollout for teacher analysis in the report | Shows *where* the model looked |
| Quality check | Blur (Laplacian variance), exposure checks | Classic image processing, fast feedback to user |

### 4.1 Evaluation
- Top-1 / Top-5 accuracy, macro-F1 (species, genus, family)
- **Toxic recall** and **toxic→edible confusion rate** (primary safety metric)
- Calibration error (ECE), conformal set coverage and average set size
- OOD AUROC (unknown species, non-mushroom images)
- On-device: model size, latency on a mid-range Android phone, memory
- Ablations for the report: teacher vs student, with/without detector, with/without metadata,
  FP32 vs INT8, classifier vs retrieval vs fused

---

## 5. Mobile app

- **Framework:** Flutter (Android first, iOS second)
- **Inference:** LiteRT (TFLite) via `tflite_flutter`, GPU/NNAPI delegate, run in an isolate.
  PyTorch → LiteRT export with Google AI Edge Torch (fallback: ONNX Runtime Mobile).
- **State / navigation:** Riverpod, go_router
- **Storage:** drift (SQLite) for knowledge base + user observations
- **Other:** `camera`, `image_picker`, `geolocator` (coarse, optional, on-device only), offline map tiles optional

### Screens
1. **Capture** — guided multi-photo capture (top / gills / stem), live blur warning
2. **Result** — prediction set with confidences, edibility badges, **toxic-lookalike warning**,
   heatmap toggle, similar reference photos, "not sure" state, fixed safety disclaimer
3. **Species detail** — description, commonness, season/habitat, lookalikes, external links
4. **Observations** — history with photos, date, location
5. **Encyclopedia** — browse/search the offline knowledge base
6. **About** — model card, dataset credits, licenses

### Safety rules (enforced in UI logic, not just text)
- No "edible" verdict without the disclaimer; never a green "safe" state.
- If **any** species in the prediction set is poisonous/deadly → red warning shown first.
- Low confidence or OOD → "Unknown", with genus-level hint if available.

---

## 6. Repository layout

```
MantarGozlem/
├── ml/
│   ├── scripts/            # one script per pipeline step (download → manifest → KB → train/eval)
│   ├── src/mantar/         # shared code: paths, http/GBIF, data, models, metrics, uncertainty
│   ├── notebooks/          # exploration + figures for the report
│   └── tests/
├── knowledge_base/         # build scripts output: species.sqlite (+ sources)
├── app/                    # Flutter project
├── docs/                   # PLAN.md, report, model card, results
└── .github/workflows/      # CI: Python lint/tests, Flutter analyze/test
```

**Tooling:** Python 3.11+, PyTorch 2.x, timm, open_clip, PEFT, Ultralytics, FAISS, Weights & Biases
(or MLflow) for experiment tracking, DVC (optional) for data versioning. Model weights published on
Hugging Face Hub with a model card.

---

## 7. Compute budget

**Hardware:** Ryzen 7 7735HS, 16 GB RAM, RTX 4060 Laptop (8 GB VRAM). No paid cloud assumed;
Kaggle/Colab free GPUs are a backup only.

| Constraint | Decision |
|---|---|
| 8 GB VRAM | No full fine-tuning of ViT-L. BioCLIP 2 (ViT-L) used **frozen** for one-time embedding extraction; LoRA fine-tuning on ViT-B/16 at 224 px with bf16/fp16 AMP, gradient checkpointing, batch ≈ 32–64 (gradient accumulation if needed) |
| Training time | Cache teacher embeddings + logits to disk once → heads, probes, distillation and ablations train in minutes, not hours |
| Disk I/O / 16 GB RAM | Use the **downsampled (≈300 px) DF20** release; pre-resize everything else to 256 px short side; pack into WebDataset/LMDB shards; 4–6 dataloader workers |
| Windows | ~~Train inside WSL2~~ → **native Windows** (uv venv in `ml/.venv`, CUDA 13 PyTorch). Data stays in the git-ignored `data/` folder: reading it from WSL via `/mnt/c` was far too slow and C: had too little space to copy it into WSL (decided 2026-11-25) |
| Laptop thermals | Plugged in, performance mode; checkpoint every epoch so runs can resume |

Rough estimates on this GPU: embedding extraction over ~400k images with ViT-L ≈ several hours
(run once, overnight); ViT-B LoRA ≈ 20–40 min/epoch on DF20; student distillation from cached
targets ≈ 10–20 min/epoch.

---

## 8. Schedule (6 weeks)

| Week | ML track | App track |
|---|---|---|
| **1** | WSL2 + CUDA env, repo; download scripts; FungiTastic-Mini first, then full FungiTastic (300 px) + iNat/GBIF top-ups; GBIF taxonomy merge | Flutter project skeleton, navigation, theme; knowledge-base build script (GBIF + Wikidata + Wikipedia) |
| **2** | Cleaning, dedupe, observation/time splits; evaluation harness incl. safety metrics; **baseline** MobileNetV4 on DF20-Mini; extract BioCLIP 2 embeddings (overnight) → linear/MLP teacher head | KB v1 (`species.sqlite`): edibility, commonness, lookalikes, links |
| **3** | **Teacher:** ViT-B + LoRA, hierarchical heads, long-tail loss; detector: auto-label ~5–10k images with Grounding DINO + SAM 2, train YOLO11n | Camera + guided capture, blur check, LiteRT plugin wired up with a dummy model |
| **4** | **Student:** distillation into MobileNetV4/EfficientViT, INT8 quantization, LiteRT export + parity test; temperature scaling, OOD gate, conformal sets; retrieval gallery | Full on-device pipeline: detect → crop → classify → fuse → prediction set |
| **5** | Ablations for the report; per-continent accuracy; bug fixes from on-device testing | Result screen (warnings, CAM heatmap, similar photos), species detail, observations, encyclopedia, About/licenses |
| **6** | Field test with own photos; model card; publish weights on Hugging Face | Polish, README with demo GIF, signed release APK, course report & slides |

**Cut first if behind schedule** (in this order): iOS build, metadata prior, multi-view fusion,
Mushroom Observer / extra GBIF top-ups, LoRA teacher (keep frozen-BioCLIP 2 teacher), detector
(fall back to center crop + user crop UI).

---

## 9. Risks

| Risk | Mitigation |
|---|---|
| Wrong ID leads to poisoning | Safety rules above, toxic-recall metric, disclaimers, prediction sets |
| Europe-heavy data bias | GBIF/iNat top-ups for other continents; report per-continent accuracy |
| App too large | INT8, shared backbone for classifier + retrieval, compressed gallery embeddings, optional per-region packs |
| Edibility data incorrect | Multiple sources, manual review of deadly/common species, "unknown" by default |
| Dataset licenses (mostly CC BY-NC) | Non-commercial use only; attributions in About screen and README |
| Limited GPU (8 GB laptop) | Frozen-feature caching, LoRA on ViT-B, AMP, DF20-Mini for fast iteration, Kaggle/Colab as backup |
| 6-week deadline | Parallel ML/app tracks; explicit cut list (§8); MVP usable end of week 4 |
