# Results log

## Data (2026-11-25)

`ml/scripts/build_manifest.py` merges FungiTastic (full, 300 px) and iNat2021 train_mini fungi under
GBIF accepted names (4,550 / 4,558 names resolved; FungiTastic synonym categories merged).

| | images | notes |
|---|---|---|
| train | 449,047 | FungiTastic ≤ 2021 + iNat train_mini (minus 5/class) |
| val | 98,461 | FungiTastic 2022 (7,001 unseen-species images) + iNat 5/class |
| test | 100,961 | FungiTastic 2023 (5,539 unseen-species images) + iNat2021 val |

2,929 classifier species, 950 genera, 310 families. FungiTastic is ~99 % Danish; iNat adds 151
species not in FungiTastic, from around the world.

## Teacher v0: frozen BioCLIP 2 (ViT-L/14) + trained head

Embeddings extracted once (`extract_features.py`, ~80 min on the RTX 4060). Heads train in about a
minute (`train_head.py`): logit-adjusted CE, label smoothing 0.1, species + genus + family heads.
Test set, known species, *prior-aware* logits:

| head | source | top-1 | top-5 | macro-F1 | genus acc | toxic recall | toxic→non-toxic |
|---|---|---|---|---|---|---|---|
| linear | FungiTastic 2023 | 70.2 | 86.7 | 34.0 | 80.7 | 85.5 | 14.4 |
| MLP 2048 | FungiTastic 2023 | **77.5** | **91.8** | **52.0** | **85.9** | **88.3** | **11.6** |
| MLP 2048 | iNat2021 | 85.1 | 97.2 | 62.3 | 92.5 | 86.9 | 12.3 |

Class-balanced logits are better for the linear head (72.0 top-1) but worse for the MLP (73.6).

## Uncertainty (MLP 2048, `eval_uncertainty.py`)

Calibrated on val 2022 and reported on test 2023:

- Temperature scaling: T = 0.77, ECE 0.127 → **0.006**
- Conformal sets, target 90 % coverage:

| method | coverage | mean set size | median set size | toxic warning rate | false toxic alarm |
|---|---|---|---|---|---|
| APS | 93.8 | 12.7 | 1 | 98.1 | 9.5 |
| RAPS λ=0.01, k=5 (default) | 92.6 | 4.3 | 1 | 97.8 | 6.1 |
| RAPS λ=0.05, k=5 | 91.8 | 3.1 | 1 | 97.2 | 4.7 |

"Toxic warning rate" = share of truly poisonous test images whose prediction set contains at
least one poisonous species, i.e. the red warning would be shown.

- Detecting unseen species (FungiTastic open-set test, AUROC / FPR at 95 % TPR):
  max-softmax 0.862 / 65 %, energy score **0.877 / 65 %**. Not yet good enough to be the
  "unknown" gate on its own → next: k-NN / Mahalanobis on embeddings, plus a separate non-mushroom gate.

## Mobile student v0: MobileNetV4-Conv-Medium (`train_student.py`)

ImageNet-12k-pretrained MobileNetV4-M (8.4 M params) plus a linear projection, trained to reproduce the
teacher's 768-d BioCLIP 2 embedding (cosine loss). It is scored by the teacher's frozen MLP head
(KD at T=2 + logit-adjusted CE), so head, calibration and future retrieval are shared. 224 px,
random-resized crop + flip, AdamW 2e-3, cosine, 12 epochs, EMA with warm-up. Took ~2.5 h on the
RTX 4060 at ~740 img/s.

Val top-1 per epoch: 50.3 → 57.1 → 60.2 → 62.3 → 63.7 → 64.9 → 66.2 → 67.3 → 68.2 → 68.7 → 68.7 → 68.8.

Test (FungiTastic 2023 + iNat, known species, prior-aware, `export_student.py calibrate`):

| model | top-1 | top-5 | macro-F1 | genus acc | family acc | toxic recall | toxic→non-toxic |
|---|---|---|---|---|---|---|---|
| teacher (BioCLIP 2 + MLP) | 77.8 | 92.0 | 54.4 | 86.1 | 89.1 | 88.2 | 11.6 |
| **student (MNV4-M)** | **68.6** | **86.9** | **41.1** | **77.9** | **81.8** | **82.1** | **17.8** |

Student uncertainty (calibrated on val 2022, deterministic RAPS λ=0.01, k=5, as implemented in the app):
T = 0.866, ECE 0.060 → **0.014**, coverage **89.9 %** (target 90), set size mean 6.4 / median 2,
**toxic warning rate 97.1 %** (false alarm 9.9 %), unseen-species OOD AUROC 0.874 (FPR@95 64 %).

LiteRT export (`export_student.py litert`, 500 val images, the shipped .tflite file vs exact PyTorch):

| file | size | top-1 (PyTorch) | top-1 (LiteRT) | top-1 agreement |
|---|---|---|---|---|
| float32 (200 images) | 64.9 MiB | – | – | 100 % (max Δp 3e-4) |
| dynamic-range INT8 | 17.0 MiB | 68.2 | 67.6 | 95.4 % |
| **weight-only INT8 (shipped)** | **17.0 MiB** | 68.2 | **68.0** | **96.8 %** |

On device (Samsung S20 FE, Snapdragon 865, CPU/XNNPACK, 4 threads, `integration_test/model_test.dart`):
**36 ms** per inference (44 ms through the app's worker isolate), first run ~210 ms. Needs LiteRT
≥ 1.4.2. The 1.4.0 runtime bundled by tflite_flutter fails on INT8-weight models ("Input tensor
lacks data").

Export notes: the head's exact GELU is replaced by the tanh approximation in the exported copy
(the converter can't lower erf), and JAX must stay below 0.12 with litert-torch 0.10.

Gap to the teacher: ~9 points top-1. Ways to close it if needed: train longer, use a larger input
(256 px), compute teacher targets on the student's augmented crops, or MobileNetV4-Hybrid.

## Knowledge base v0 (`build_kb.py` → `app/assets/species.sqlite`, 1.9 MiB)

Edibility is the most severe value over all sources (Wikidata P789, FungiTastic poisonous flag),
then the manual review in `knowledge_base/edibility_overrides.csv`. That review changes a value
only where the source is clearly wrong (e.g. *Gyromitra esculenta* "edible when cooked" → deadly;
*Gyromitra infula*, two *Scleroderma*, *Lepiota cristata* → poisonous). Otherwise it adds caution
notes, including genus-wide ones (*Amanita*, *Cortinarius*, *Lepiota*, …): 363 species have a note.

Counts: 2,403 unknown, 289 edible, 100 inedible, 87 poisonous, 16 edible-when-cooked,
14 deadly, 11 caution, 9 psychoactive.

Names: 1,673 species have English common names (Wikidata + GBIF vernacular names). 106 have
Turkish names; 1,575 more use the English names as a fallback (`common_names_tr_is_fallback`).
Wikipedia summaries: 1,311 English, 68 Turkish.
