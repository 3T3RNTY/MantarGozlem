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

## Inference tuning + mushroom gate (2026-12-05, `tune_inference.py`, `export_student.py calibrate`)

Field tests: the right species was usually in the top 5 but often not top 1, and non-mushroom
photos got a "Not sure" answer with up to ~20 % for some species. Student embeddings were cached
for three test-time views (centre crop, mirrored centre crop, whole photo squashed to 224 px), then
the class-prior strength τ (logits + τ·log prior) and the view combination were swept, with the
temperature refitted on val for every setting. Test, known species, top-1 / top-5:

| views | τ | FungiTastic 2023 | iNat2021 (worldwide) |
|---|---|---|---|
| centre (v0 app) | 1.0 | 68.5 / 86.6 | 71.3 / 93.2 |
| centre | 0.5 | 68.8 / 86.3 | 73.7 / 92.9 |
| centre + flip | 0.5 | 69.3 / 86.6 | 73.6 / 93.4 |
| **centre + flip + full (shipped)** | **0.5** | **69.4 / 86.8** | **74.4 / 93.1** |

The full prior (τ = 1) favours species that are common in the mostly Danish training data. Halving
it helps the worldwide iNat test most. Calibration stays good (ECE 0.009). Low percentages
are honest: with 2,929 classes and look-alikes, the mean top-1 probability is 0.70, and 0.83 when
the answer is right. The result screen now also shows the genus total.

Shipped model (`calibrate --tau 0.5 --views center flip full --gate-keep 0.99`), all test images:
top-1 69.6, top-5 87.0, genus 78.7, toxic→non-toxic 17.3 % (v0 17.8), coverage 89.7 %, set size
mean 6.3 / median 2, toxic warning rate 96.6 % (v0 97.1), false toxic alarm 8.1 % (v0 9.9).

**Mushroom gate:** logistic regression on the L2-normalised student embedding (768 → 1), trained on
20k val fungi images (incl. unseen species) vs half of COCO val2017 and tested on the other half.
It is averaged over the views, and the threshold keeps 99 % of val mushrooms:

| score | AUROC | test mushrooms kept | unseen species kept | COCO rejected |
|---|---|---|---|---|
| **logistic regression (shipped)** | **0.9996** | **98.9 %** | **98.5 %** | **99.4 %** |
| energy | 0.936 | 99.0 % | 95.2 % | 4.1 % |
| max probability | 0.931 | 98.8 % | 94.8 % | 39.8 % |

Without the gate, non-mushroom photos got a mean top-1 probability of 14.8 %, which is what the
field test showed. Caveat: COCO has few nature scenes (leaves, moss, flowers). `download.py
negatives` (1 iNat image per non-fungi species) would add those, but the iNat S3 bucket served
~70 KB/s (≈ 34 h for the 8 GB archive), so it is not included yet.

Export: the app model now outputs `[(logits + τ·log prior) / T, gate logit]` (2,930 values) per view.
The app averages the views, then applies softmax and the gate. Weight-only INT8 is still 17.0 MiB,
top-1 agreement with PyTorch 96.6 %, max gate-logit difference 0.45. Shifting the threshold by
±0.45 changes the gate rates by < 0.5 points.

On-device (SM-G780G, debug integration test): ~350 ms per view for **both** the old and new model,
vs 36 ms measured on 2026-11-25. The prime core was capped at 1.75 GHz, so this looks like a phone
power profile, not the model. Re-measure before relying on it (3 views ≈ 3× one inference).

## Knowledge base: Turkish names (2026-12-05, `translate_names.py`)

The main English common name of species without a Turkish name was machine-translated with
Helsinki-NLP/opus-mt-tc-big-en-tr into `knowledge_base/common_names_tr_machine.csv` (tracked,
for manual review). Quality is mixed: some are right (*İstiridye mantarı*, *Bal mantarı*), some are
literal and wrong (Destroying angel → *Meleği yok etmek*, Turkey tail → *Türkiye kuyruğu*). The app
therefore marks them "(makine çevirisi)" and keeps the English names after them. Rows set to
`reviewed=yes` lose the label. Untranslated outputs are skipped. Turkish names now: 106 native,
1,024 machine-translated, 551 English fallback.

## Explanations: heatmap, visual traits, reference photos (2026-12-07)

**Split export.** The app model is now two LiteRT files: backbone (photo -> 7 x 7 x 960 feature
map, 0.83 G MACs) and head (pooled features -> logits, gate, traits; 9.8 M MACs). The app does
the average pool itself. Same total size (17.0 MiB, weight-only INT8), top-1 agreement with
PyTorch 97 % (200 val images), max trait-logit difference 0.40.

**Heatmap ("where did the model look").** Feature-space occlusion: leave one of the 49 cells
out of the pool and re-run only the head, then plot the drop in each candidate's log-probability.
"A vs B" plots the difference of the two logit drops. Exact for this non-linear head (CAM needs a
linear one), no gradients needed, about 50 head passes per photo.

**Visual traits** (`train_traits.py`). FungiTastic captions (VLM-written, ~630k) were parsed into
57 trait labels: colour next to cap/stem/gills, and structures (pores, spots, bracket, ...).
Negations are handled ("gills are not visible"), and only stem rings count as "ring" (captions
mostly mean colour zones). Then one logistic probe per trait on the BioCLIP 2 embedding. AUROC is
against caption labels on FungiTastic 2023, so it's a lower bound (captions omit visible things):

| trait | AUROC teacher | AUROC student | unseen species |
|---|---|---|---|
| cap red / yellow / orange / purple | 0.96 / 0.94 / 0.95 / 0.98 | 0.96 / 0.94 / 0.95 / 0.98 | 0.96 / 0.96 / 0.97 / 1.00 |
| stem white | 0.91 | 0.91 | 0.95 |
| gills / pores | 0.88 / 0.83 | 0.87 / 0.83 | 0.77 / 0.65 |
| bracket / on wood / honeycomb | 0.88 / 0.94 / 0.88 | 0.88 / 0.94 / 0.87 | 0.87 / 0.91 / 0.78 |
| spots / scales | 0.78 / 0.77 | 0.77 / 0.77 | 0.69 / 0.69 |

30 of 34 frequent traits pass AUROC >= 0.76 and are used for species profiles (the mean
probability over each species' training photos, e.g. *Amanita muscaria*: red cap 52 %, spots
50 %, white stem 32 %). Only the 28 with AUROC >= 0.82 are reported for a single photo. Spots
and scales are too noisy per photo: a visual spot check showed mostly plain caps. The display
threshold is the best F1 on val. In visual spot checks, "yellow cap" detections were about 11/12
right and "pores" about half.

**Reference photos** (`build_photos.py`). Two per species, 5,832 in all, 76.9 MiB at 320 px
WebP q75. The first is the training image closest to the species' mean embedding (its most
typical look), the second the most typical one with cosine < 0.85 to the first (another angle or
form). Photos with a named photographer are preferred (iNaturalist; FGVCx after deduplication).

## Mobile student v1: 256 px + FGVCx 2018 (2026-12-11, `overnight.sh`)

Same recipe as v0 with two changes: 256 px input (8 x 8 feature map) and extra training images
from FGVCx 2018. FGVCx is the same Danish atlas as FungiTastic, so its images were embedded with
BioCLIP 2 and dropped at cosine >= 0.95 to any FungiTastic photo: 13,713 of 85,463 kept.
13 epochs, ~470 img/s, ~20 min per epoch.

Val top-1 per epoch: 51.7 → 58.8 → 61.6 → 63.7 → 64.9 → 65.9 → 66.7 → 67.6 → 68.6 → 69.3 → 69.5
→ 69.9 → 69.8 (v0 ended at 68.8). The best epoch (12) is shipped.

Training pitfall: on Windows (WDDM) the 8 GB GPU does not run out of memory. The driver pages the
excess into shared system RAM instead, and training ran ~20x slower from the third epoch after each
start (GPU "100 %" busy at 33 W). PyTorch's cache grew at every evaluation. Fixed in
`train_student.py` with `--vram-fraction 0.9` and `empty_cache()` after evaluation: steady 7.0 GB.
`overnight.sh` now records finished steps and resumes after an interruption.

Test, all test images, shipped settings (`calibrate --tau 0.5 --views center flip full --gate-keep 0.99`):

| | v0 (shipped 12-05) | **v1** |
|---|---|---|
| top-1 / top-5 | 69.6 / 87.0 | **70.6 / 87.7** |
| FungiTastic 2023 / iNat2021 top-1 | 69.4 / 74.4 | **70.4 / 74.8** |
| genus / family acc | 78.7 / – | **79.7 / 83.5** |
| macro-F1 | – | 43.5 |
| toxic→non-toxic | 17.3 % | **16.8 %** |
| toxic warning rate / false toxic alarm | 96.6 % / 8.1 % | 96.5 % / **7.6 %** |
| conformal coverage, set size mean / median | 89.7 %, 6.3 / 2 | 89.7 %, **5.9** / 2 |
| ECE after temperature scaling | 0.009 | **0.008** (T = 0.75) |
| gate: mushrooms kept / unseen kept / COCO rejected | 98.9 / 98.5 / 99.4 % | 98.9 / 98.5 / 99.2 % |
| unseen-species OOD AUROC (energy) | 0.874 | **0.831** |

The student gains 1 point top-1 and its prediction sets get smaller. The teacher is still 7 points
ahead (77.8). Unseen-species detection by energy got worse, but the mushroom gate (a separate
classifier) is unchanged. Visual traits: 30 of 34 again pass AUROC >= 0.76 on the new student.

LiteRT (weight-only INT8, split backbone + head): 17.0 MiB, top-1 70.6 PyTorch vs 70.2 LiteRT,
**98 % top-1 agreement** (v0 96.6 %), max gate-logit difference 0.48.

On-device (SM-G780G, `flutter test integration_test`, plugged in over USB): backbone 46 ms, head
12 ms, **72 ms per view** through the app's isolate (≈ 0.2 s for the 3 views), occlusion heatmap
336 ms. The ~350 ms per view measured on 12-05 is not reproduced. The prime core was capped at
1.75 GHz in both runs, so the cause is still unknown (thermal state or a background load).

Reference photos rebuilt with FGVCx photographers: 5,811 photos (FungiTastic 2,946, FGVCx 2,444,
iNat 421), 91 MB. The arm64 release APK is now **121.5 MB** (v0: 59 MB), almost all of it photos.

## App rules: safety cautions, several photos, month prior (2026-12-11, `app_rules.py`)

Measured with the app's own maths (calibrated logits averaged over the shipped views, deterministic
RAPS sets) on cached student outputs, CPU only. "Toxic" below = deadly or poisonous in the
knowledge base, i.e. what the app's red warning uses.

**Safety cautions.** v1 shows the red warning when a deadly/poisonous species is in the prediction
set. v2 adds an orange caution when a set member belongs to a genus with deadly species (11
genera, 214 species: the 9 genera with a species rated deadly, plus *Conocybe* and *Pholiotina*,
which have amatoxin species) or has a deadly/poisonous lookalike outside the set
(`knowledge_base/lookalikes.csv`: 37 classic confusions such as *Kuehneromyces mutabilis* /
*Galerina marginata*, *Agaricus* / *Amanita phalloides*, chanterelle / *Omphalotus*). Test images
with a warning, by the true species' rating:

| | toxic (8,908) | deadly (1,133) | edible (24,096) | other (62,418) |
|---|---|---|---|---|
| red (v1) | 97.3 % | 97.2 % | 15.0 % | 11.4 % |
| orange: risky genus | 15.8 % | 32.8 % | 13.2 % | 10.4 % |
| orange: toxic lookalike | 5.5 % | 7.3 % | 22.0 % | 4.2 % |
| **red or orange (v2)** | **98.2 %** | **99.1 %** | 36.0 % | 17.9 % |

Deadly photos without any warning: 32 → 10. The extra cautions on edible photos are mostly
edible *Amanita* (*A. rubescens*, *A. fulva*) and *Cortinarius* species, and edible species with
a classic toxic lookalike, i.e. exactly where a photo shouldn't be trusted. They are orange, not
red. The toxic photos still missed are mostly species whose "poisonous" rating is debatable
(*Imleria badia*, *Laetiporus sulphureus*, *Coprinellus micaceus*). "Toxic→non-toxic 16.8 %" in
the tables above is top-1 only; the app warns from the whole prediction set.

Also in the app: unknown edibility is shown as "Edibility unknown – don't eat" (light orange),
and 14 garbled machine translations of poisonous species' names (e.g. "Kokulu" = fragrant for
"Stinking Dapperling") were rejected, so the English name is shown instead.

**Several photos of one mushroom.** FungiTastic test observations often have several photos
(cap, gills, stem). The app now lets the user add up to 3 photos and averages the logits of all
their views. Averages of different photos are flatter, so a temperature per photo count is fitted
on val observations (T = 0.771 for 2, 0.704 for 3); the single-photo conformal threshold is kept.

| test observations | photos | top-1 | top-5 | ECE | coverage | set size | toxic warned |
|---|---|---|---|---|---|---|---|
| ≥ 2 photos (25,014) | 1 | 69.0 | 87.1 | 0.012 | 89.3 % | 6.1 | 98.1 % |
| | **2** | **80.8** | **94.6** | 0.015 | 94.1 % | **3.7** | **98.5 %** |
| ≥ 3 photos (10,844) | 1 | 61.5 | 81.2 | 0.028 | 85.1 % | 7.7 | 97.4 % |
| | 2 | 74.9 | 91.3 | – | – | – | – |
| | **3** | **79.7** | **94.6** | 0.021 | 94.4 % | **4.0** | **98.8 %** |

(Without the temperature the average is under-confident: ECE 0.09-0.13. A conformal threshold
refitted for 2 photos gives 90 % coverage with 2.3 species, but warns on only 97.4 % of toxic
photos, so the app keeps the more conservative single-photo threshold.) Several photos are by far
the largest accuracy gain available: +12 points with 2 photos, +18 with 3.

**Month prior.** log p(month | species) from the training images' dates (southern-hemisphere
photos shifted by 6 months), smoothed over neighbouring months and shrunk towards the genus with
20 pseudo-observations; added to the logits with weight 0.75 (val sweep: weights 0-1 x shrinkage
5-100). The month comes from the photo's EXIF date, or today for camera shots; without a date
the app skips it. 137 KiB (`month_prior.bin`).

| test | top-1 | top-5 | ECE | coverage | set size | toxic warned |
|---|---|---|---|---|---|---|
| FungiTastic, without | 70.4 | 87.5 | 0.008 | 89.6 % | 5.9 | 98.2 % |
| FungiTastic, **with month** | **71.3** | **88.1** | 0.013 | 89.8 % | **5.4** | 98.2 % |
| iNat2021 (worldwide), without | 74.8 | 93.8 | 0.021 | 93.3 % | 4.5 | 98.1 % |
| iNat2021, with month | 75.0 | 93.6 | 0.025 | 93.3 % | 4.6 | 98.6 % |

A small gain on the (Danish) FungiTastic test and neutral worldwide. The conformal threshold
refitted with the prior is 0.8904 vs 0.8897, so the app keeps one threshold. Caveat: the prior
is learned mostly from Denmark; seasons elsewhere (e.g. Turkey's autumn/spring peaks) can differ,
which is why its weight is below 1.

`overnight.sh` re-runs these steps after calibration (calibrate rewrites model_meta.json).
