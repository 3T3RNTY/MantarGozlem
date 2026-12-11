# Results

All numbers are on held-out data: FungiTastic 2023 (Denmark, photos from a later year than
training) and iNaturalist 2021 val (worldwide), species seen in training unless stated. "Toxic"
means deadly or poisonous. Scripts named in each section reproduce the numbers
(`ml/scripts/`); [ARCHITECTURE.md](ARCHITECTURE.md) explains the components. The raw result files
behind these tables (per-epoch histories, sweeps, test reports of the teacher, student v0 and v1)
are archived in `data/reports/` (not in git).

## Shipped model (student v1, 2026-12-11)

| | |
|---|---|
| Model | MobileNetV4-Conv-Medium student of a frozen BioCLIP 2 teacher, 256 px, 2,929 species |
| Size / format | 17.0 MiB LiteRT, INT8 weights, backbone + head |
| top-1 / top-5, one photo | **70.6 % / 87.7 %** (FungiTastic 70.4 %, iNat 74.8 %) |
| genus / family correct | 79.7 % / 83.5 % |
| top-1, 2 / 3 photos of one mushroom | **80.8 % / 79.7 %** (vs 69.0 % / 61.5 % with one photo of the same observations) |
| calibration error (ECE) | 0.008 |
| prediction set: coverage, mean / median size | 89.7 %, 5.9 / 2 species (target 90 %) |
| toxic photos with a red or orange warning | **98.2 %** (deadly: 99.1 %) |
| mushroom gate: mushrooms kept / non-mushrooms rejected | 98.9 % / 99.2 % |
| unknown-species detection (AUROC) | 0.83 |
| on device (Snapdragon 865, CPU, 4 threads) | ~70 ms per view, 3 views per photo; heatmap ~0.3 s |

## Data (`build_manifest.py`, `add_extra_data.py`)

FungiTastic (full, 300 px) and iNat2021 train_mini fungi merged under GBIF accepted names
(4,550 of 4,558 names resolved).

| split | images | contents |
|---|---|---|
| train | 449,047 + 13,713 | FungiTastic ≤ 2021, iNat train_mini (minus 5/class); + FGVCx 2018 |
| val | 98,461 | FungiTastic 2022 (7,001 images of unseen species) + iNat 5/class |
| test | 100,961 | FungiTastic 2023 (5,539 images of unseen species) + iNat2021 val |

2,929 species, 950 genera, 310 families. FungiTastic is ~99 % Danish; iNat adds 151 species from
elsewhere. FGVCx 2018 comes from the same Danish atlas: of its 85,463 images, 13,713 were kept
after dropping near-duplicates of FungiTastic photos (teacher-embedding cosine ≥ 0.95).

## Teacher: frozen BioCLIP 2 + trained head (`extract_features.py`, `train_head.py`)

Embeddings extracted once (~80 min on an RTX 4060); heads train in about a minute.
Logit-adjusted cross-entropy, label smoothing 0.1, species + genus + family outputs.
Test, prior-aware logits:

| head | test set | top-1 | top-5 | macro-F1 | genus | toxic recall | toxic → non-toxic |
|---|---|---|---|---|---|---|---|
| linear | FungiTastic | 70.2 | 86.7 | 34.0 | 80.7 | 85.5 | 14.4 |
| **MLP 2048** | FungiTastic | **77.5** | **91.8** | **52.0** | **85.9** | **88.3** | **11.6** |
| MLP 2048 | iNat2021 | 85.1 | 97.2 | 62.3 | 92.5 | 86.9 | 12.3 |
| MLP 2048 | both | 77.8 | 92.0 | 54.4 | 86.1 | 88.2 | 11.6 |

Class-balanced logits were better for the linear head (72.0 top-1) but worse for the MLP (73.6).
"Toxic → non-toxic" counts top-1 answers only; the app warns from the whole prediction set (see
[Safety](#safety-red-and-orange-warnings-app_rulespy-safety)).

Calibration and prediction sets on the teacher (val 2022 → test 2023): temperature scaling took the
ECE from 0.127 to 0.006 (T = 0.77). Set methods at 90 % target coverage:

| method | coverage | mean / median set size | toxic warning rate | false toxic alarm |
|---|---|---|---|---|
| APS | 93.8 % | 12.7 / 1 | 98.1 % | 9.5 % |
| **RAPS λ = 0.01, k = 5 (used)** | 92.6 % | 4.3 / 1 | 97.8 % | 6.1 % |
| RAPS λ = 0.05, k = 5 | 91.8 % | 3.1 / 1 | 97.2 % | 4.7 % |

Unknown-species detection (FungiTastic open set, AUROC / FPR at 95 % TPR): max-softmax 0.862 /
65 %, energy 0.877 / 65 %: not usable as the "unknown" answer on its own.

## Student (`train_student.py`)

MobileNetV4-Conv-Medium (ImageNet-12k pretrained, 8.4 M parameters) + linear projection, trained
to reproduce the teacher's embedding (cosine + KD at T = 2 through the frozen head + logit-adjusted
CE). AdamW 2e-3, cosine decay, EMA with warm-up.

| | v0 (2026-11-25) | **v1 (shipped)** |
|---|---|---|
| input, data, epochs | 224 px, 12 epochs | 256 px, + FGVCx, 13 epochs |
| training time (RTX 4060) | ~2.5 h at ~740 img/s | ~4.3 h at ~470 img/s |
| best val top-1 | 68.8 | 69.9 |
| test top-1 / top-5 (shipped app settings) | 69.6 / 87.0 | **70.6 / 87.7** |
| genus / family | 78.7 / – | **79.7 / 83.5** |
| toxic warning rate (red) / false toxic alarm | 96.6 % / 8.1 % | 96.5 % / **7.6 %** |
| set size mean / median, coverage | 6.3 / 2, 89.7 % | **5.9** / 2, 89.7 % |
| ECE after scaling | 0.009 | **0.008** (T = 0.75) |
| unknown-species AUROC (energy) | 0.874 | 0.831 |
| LiteRT top-1 agreement with PyTorch | 96.6 % | **98.0 %** |

v1 val top-1 per epoch: 51.7 → 58.8 → 61.6 → 63.7 → 64.9 → 65.9 → 66.7 → 67.6 → 68.6 → 69.3 →
69.5 → 69.9 → 69.8; it levels off after ~11 epochs. The teacher is still 7 points ahead (77.8).

## Inference settings (`tune_inference.py`)

Student embeddings were cached for three test-time views, then the class-prior strength τ
(logits + τ·log prior) and the view combination were swept with a temperature refitted on val for
each setting. Test top-1 / top-5 (student v0, 224 px):

| views | τ | FungiTastic | iNat2021 |
|---|---|---|---|
| centre | 1.0 | 68.5 / 86.6 | 71.3 / 93.2 |
| centre | 0.5 | 68.8 / 86.3 | 73.7 / 92.9 |
| centre + mirrored | 0.5 | 69.3 / 86.6 | 73.6 / 93.4 |
| **centre + mirrored + whole photo (used)** | **0.5** | **69.4 / 86.8** | **74.4 / 93.1** |

The full prior favours species common in the Danish training data; halving it helps the worldwide
test most. Low percentages are honest: with 2,929 classes and look-alikes, the mean top-1
probability is 0.70 (0.83 when the answer is right), so the result screen also shows the genus
total.

## Mushroom gate (`tune_inference.py evaluate`)

Logistic regression on the L2-normalised student embedding, trained on 20k val fungi images
(including unseen species) vs half of COCO val2017, tested on the other half; averaged over the
views; threshold keeps 99 % of val mushrooms.

| score | AUROC | mushrooms kept | unseen species kept | COCO rejected |
|---|---|---|---|---|
| **logistic regression (used)** | **0.9996** | **98.9 %** | **98.5 %** | **99.4 %** |
| energy | 0.936 | 99.0 % | 95.2 % | 4.1 % |
| max probability | 0.931 | 98.8 % | 94.8 % | 39.8 % |

Without the gate, non-mushroom photos got a mean top-1 probability of 14.8 %. COCO has few nature
scenes (leaves, moss, flowers); iNat non-fungi photos (`download.py negatives`) would cover them.

## Safety: red and orange warnings (`app_rules.py safety`)

Red: a deadly/poisonous species is in the prediction set. Orange: a set member is in a genus with
deadly species (11 genera, 214 species), or has a deadly/poisonous lookalike outside the set
(37 hand-picked confusions + Wikidata). Share of test images with a warning, by the true species'
rating:

| | toxic (8,908) | deadly (1,133) | edible (24,096) | other (62,418) |
|---|---|---|---|---|
| red | 97.3 % | 97.2 % | 15.0 % | 11.4 % |
| orange: risky genus | 15.8 % | 32.8 % | 13.2 % | 10.4 % |
| orange: toxic lookalike | 5.5 % | 7.3 % | 22.0 % | 4.2 % |
| **red or orange** | **98.2 %** | **99.1 %** | 36.0 % | 17.9 % |

Deadly photos without any warning: 32 → 10. The extra cautions on edible photos are mostly edible
*Amanita* and *Cortinarius* species and edible species with a classic toxic lookalike (field
mushroom / death cap, honey fungus / *Galerina*, chanterelle / *Omphalotus*). The toxic photos
still missed are mostly species with a debatable "poisonous" rating (*Imleria badia*,
*Laetiporus sulphureus*, *Coprinellus micaceus*).

## Several photos (`app_rules.py multiphoto`)

FungiTastic observations often have several photos of one mushroom. The app averages the logits
of all views of up to 3 photos; averages of different photos are flatter, so a temperature per
photo count is fitted on val observations (T = 0.771 for 2, 0.704 for 3).

| test observations | photos | top-1 | top-5 | ECE | coverage | set size | toxic warned |
|---|---|---|---|---|---|---|---|
| ≥ 2 photos (25,014) | 1 | 69.0 | 87.1 | 0.012 | 89.3 % | 6.1 | 98.1 % |
| | **2** | **80.8** | **94.6** | 0.015 | 94.1 % | **3.7** | **98.5 %** |
| ≥ 3 photos (10,844) | 1 | 61.5 | 81.2 | 0.028 | 85.1 % | 7.7 | 97.4 % |
| | 2 | 74.9 | 91.3 | | | | |
| | **3** | **79.7** | **94.6** | 0.021 | 94.4 % | **4.0** | **98.8 %** |

Without the temperature, ECE is 0.09-0.13. A conformal threshold refitted for 2 photos would give
90 % coverage with 2.3 species, but warns on only 97.4 % of toxic photos, so the single-photo
threshold is kept.

## Month prior (`app_rules.py month`)

log p(month | species) from the training photos' dates (southern-hemisphere photos shifted by 6
months), smoothed over neighbouring months, shrunk towards the genus with 20 pseudo-observations,
added to the logits with weight 0.75 (swept on val). The month comes from the photo's EXIF date, or
today for camera shots.

| test | top-1 | top-5 | ECE | coverage | set size | toxic warned |
|---|---|---|---|---|---|---|
| FungiTastic | 70.4 → **71.3** | 87.5 → 88.1 | 0.008 → 0.013 | 89.6 → 89.8 % | 5.9 → **5.4** | 98.2 → 98.2 % |
| iNat2021 | 74.8 → 75.0 | 93.8 → 93.6 | 0.021 → 0.025 | 93.3 → 93.3 % | 4.5 → 4.6 | 98.1 → 98.6 % |

A small gain on the Danish test, neutral worldwide. The conformal threshold refitted with the
prior moves from 0.8897 to 0.8904, so one threshold is used.

## Explanations (`train_traits.py`, `app/lib/ml/explain.dart`)

**Visual traits.** FungiTastic's ~630k machine-written captions were parsed into 57 trait labels
(colours of cap/stem/gills, structures such as pores, spots, bracket), handling negations. One
logistic probe per trait on the embedding. AUROC against caption labels on FungiTastic 2023 (a
lower bound: captions omit visible things), measured with student v0:

| trait | teacher | student | unseen species |
|---|---|---|---|
| cap red / yellow / orange / purple | 0.96 / 0.94 / 0.95 / 0.98 | 0.96 / 0.94 / 0.95 / 0.98 | 0.96 / 0.96 / 0.97 / 1.00 |
| stem white | 0.91 | 0.91 | 0.95 |
| gills / pores | 0.88 / 0.83 | 0.87 / 0.83 | 0.77 / 0.65 |
| bracket / on wood / honeycomb | 0.88 / 0.94 / 0.88 | 0.88 / 0.94 / 0.87 | 0.87 / 0.91 / 0.78 |
| spots / scales | 0.78 / 0.77 | 0.77 / 0.77 | 0.69 / 0.69 |

30 of 34 frequent traits pass AUROC ≥ 0.76 (also with student v1) and describe each species'
typical look; only those with AUROC ≥ 0.82 are reported for a single photo. In visual spot checks,
"yellow cap" detections were ~11/12 right and "pores" about half.

**Heatmap.** Feature-space occlusion: leave one cell of the 8×8 feature map out of the average
pool, re-run only the head, and plot the drop in each candidate's log-probability ("A vs B": the
difference of two drops). Exact for the non-linear head, no gradients, ~65 head passes per photo.

## Export and on-device performance (`export_student.py litert`)

| file (v0, 500 val images) | size | top-1 PyTorch / LiteRT | agreement |
|---|---|---|---|
| float32 | 64.9 MiB | – | 100 % (max Δp 3e-4) |
| dynamic-range INT8 | 17.0 MiB | 68.2 / 67.6 | 95.4 % |
| **weight-only INT8 (used)** | **17.0 MiB** | 68.2 / **68.0** | **96.8 %** |

v1 (backbone + head): 17.0 MiB, top-1 70.6 / 70.2, 98.0 % agreement, max gate-logit difference
0.48 (moves the gate rates by < 0.5 points).

Samsung S20 FE (SM-G780G, Snapdragon 865), CPU/XNNPACK, 4 threads, `integration_test`: backbone
46 ms, head 12 ms, 72 ms per view through the app's worker isolate, heatmap 336 ms. Repeated runs
varied up to ~6x (350-470 ms per view) with the phone's power state (locked, charging); measure
with the screen on. Release APK (arm64): 121.8 MB, of which ~90 MB are reference photos.

## Knowledge base (`build_kb.py`, `translate_names.py`, `build_photos.py`)

Edibility (most severe value over Wikidata and the FungiTastic poisonous flag, then manual
review): 2,403 unknown, 289 edible, 100 inedible, 87 poisonous, 16 edible when cooked, 14 deadly,
11 caution, 9 psychoactive. The review changes a value only where a source is clearly wrong (e.g.
*Gyromitra esculenta* "edible when cooked" → deadly) and otherwise adds caution notes (387
species).

Names: 1,673 species with English common names. Turkish: 106 native names, 1,010 machine
translations (Helsinki-NLP opus-mt-tc-big-en-tr, labelled in the app), the rest in English. Machine
translations are often literal (Destroying angel → *Meleği yok etmek*); 14 garbled names of
poisonous species were rejected. Wikipedia summaries: 1,311 English, 68 Turkish.

Reference photos: 2 per species (5,811), 320 px WebP. The first is the training photo closest to
the species' mean embedding (its most typical look), the second the most typical one that looks
clearly different (often gills or stem). Photos with a named photographer are preferred.

## Lessons from training on a laptop

- Windows doesn't report "out of GPU memory": it pages into system RAM, ~20x slower. PyTorch's
  cache grew at each evaluation until it spilled; capping it (90 % of VRAM) and emptying it after
  evaluation kept training at a steady 7.0 GB.
- Unattended runs must be resumable: training checkpoints every epoch, and `overnight.sh` records
  finished steps and keeps the learning-rate schedule's length fixed.
