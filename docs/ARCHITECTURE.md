# Architecture

How MantarGozlem turns a photo into a safe, explained answer, and why it is built this way.
Numbers are in [RESULTS.md](RESULTS.md); day-to-day instructions in [DEVELOPMENT.md](DEVELOPMENT.md).

## Goals and constraints

| Goal | Consequence |
|---|---|
| Works without signal | Model, species database and photos are bundled in the app (~120 MB APK) |
| As many species as possible, worldwide | Several datasets merged under GBIF taxonomy: 2,929 species, 950 genera |
| Honest about uncertainty | Calibrated probabilities, conformal prediction sets, "genus only" / "not sure" / "not a mushroom" answers |
| Never pushes anyone towards eating something | Red/orange warnings computed from the whole prediction set; no "safe" state anywhere |
| Trainable on one laptop (RTX 4060, 8 GB VRAM, 16 GB RAM) | Frozen foundation model with cached embeddings; a small student trained by distillation |
| Shows modern computer-vision techniques (course project) | Foundation model, distillation, quantisation, calibration, conformal prediction, OOD gate, explainability |

## Overview

```
 Training (Windows + GPU, ml/)                         App (Android, app/)
 ──────────────────────────────                        ──────────────────────────────────────
 FungiTastic + iNat2021 + FGVCx ─► manifest            photo(s) ─► quality check (blur, light)
            │                                                  │
            ▼                                                  ▼  3 views: centre, mirrored, whole
 BioCLIP 2 (frozen) ─► cached 768-d embeddings          backbone.tflite ─► 8x8x960 feature map
            │                                                  │  average pool (in Dart)
            ▼                                                  ▼
 teacher head (MLP) ◄───── same head ─────────────────  head.tflite ─► class logits, gate, traits
            │                                                  │  average views (and photos)
            ▼                                                  ▼  + month prior, softmax
 student MobileNetV4 learns the teacher's embeddings    prediction set (RAPS) ─► verdict
            │                                                  │
            ▼                                                  ▼
 calibration, gate, traits, app rules ─► model_meta     safety rules ─► species.sqlite lookup ─► UI
 LiteRT export (WSL) ─► backbone/head.tflite                   └─► heatmap, traits, comparison
 knowledge base build ─► species.sqlite, photos
```

## Data (`ml/scripts/download.py`, `build_manifest.py`, `add_extra_data.py`)

- **FungiTastic** (Atlas of Danish Fungi): train ≤ 2021, val 2022, test 2023, so evaluation is on
  photos from later years. Its open-set files keep species unseen in training in val/test
  (class −1), which is how "unknown species" detection is measured.
- **iNaturalist 2021** (fungi only): adds worldwide photos and 151 non-Danish species.
- **FGVCx Fungi 2018**: extra *training* images, added in a separate manifest so class indices
  never change (the head, the database and the app all key on them). It comes from the same atlas
  as FungiTastic, so near-duplicates (teacher-embedding cosine ≥ 0.95) are dropped.
- **COCO val2017**: non-mushroom photos for the mushroom gate.
- Names are matched to GBIF accepted species; genus and family come from GBIF.

## Teacher (`extract_features.py`, `train_head.py`)

BioCLIP 2 (ViT-L/14, trained on the Tree of Life) stays frozen. Its embeddings for all ~650k
images are extracted once (~80 min) and cached, so every later experiment trains in seconds to
minutes. The head is a 2-layer MLP with species, genus and family outputs, trained with
logit-adjusted cross-entropy: its raw logits are class-balanced, and adding τ·log(prior) back
gives the prior-aware prediction. τ = 0.5 halves the prior, because the training data is mostly
Danish and the full prior hurts photos from elsewhere.

## Student (`train_student.py`)

MobileNetV4-Conv-Medium (ImageNet-12k pretrained) plus a linear projection learns to reproduce
the teacher's 768-d embedding: cosine loss + KL distillation through the frozen teacher head +
logit-adjusted cross-entropy. Because it lands in the teacher's embedding space, everything built
on that space (head, gate, trait probes) works on the student unchanged. 256 px input, random
resized crops, AdamW with cosine decay, EMA of the weights. Teacher targets come from the cache,
so training never runs the large model. Checkpoints after every epoch; reruns resume.

## Export (`export_student.py`)

`calibrate` (Windows) fits the temperature, the conformal threshold and the gate threshold on
val, then writes `model_meta.json`. `litert` (WSL, the converter has no Windows build) converts
two graphs with INT8 weights (17 MiB together) and checks them against PyTorch:

- `mantar_backbone.tflite`: NHWC pixels in [0, 1] → 8×8×960 feature map (normalisation inside).
- `mantar_head.tflite`: pooled 960 features → `[(logits + τ·log prior)/T (2,929), gate logit,
  trait logits (30)]`.

Splitting at the pool lets the app re-run only the cheap head with parts of the feature map left
out, which is how the heatmap is computed.

`app_rules.py` then adds what is measured on top of the model with the app's own maths: the
temperature per photo count (`multi_photo_temperature`), the month prior (`month_prior.bin`), and
the safety-rule report. `model_meta.json` is the contract between Python and Dart
(`app/lib/ml/model_meta.dart` documents every key).

## On-device inference (`app/lib/ml/`, `app/lib/features/identify/`)

1. **Decode** with EXIF rotation; read the EXIF date (month). Off the UI thread.
2. **Quality check**: variance of the Laplacian (blur) and mean brightness. Shown, not blocking.
3. **Three views** per photo: centre crop, its mirror image, and the whole photo squashed to a
   square (keeps mushrooms near the edges).
4. **Backbone + pool + head** for each view on a long-lived worker isolate (`classifier.dart`).
5. **Combine** (`prediction.dart`): average the head outputs over all views of all photos; divide
   the class logits by the temperature for that photo count; add the month prior; softmax.
6. **Mushroom gate**: a logistic regression on the embedding, averaged over views. Below the
   threshold (set to keep 99 % of val mushrooms) the answer is "doesn't look like a mushroom",
   with the closest species still available behind a tap.
7. **Prediction set** (deterministic RAPS, λ = 0.01, k = 5): species are added in order of
   probability until the set holds the true species ~90 % of the time on val.
8. **Verdict** (`assessment.dart`): one species / several possible / genus only (genus total
   ≥ 60 %) / not sure.
9. **Safety**: red if any set member is deadly or poisonous; orange if a set member is in a genus
   with deadly species, or has a toxic lookalike that isn't in the set. Unknown edibility is shown
   as "don't eat".
10. **Knowledge base lookup** (`species_repository.dart`) and the result screen.
11. **Explanation** on demand (`explain.dart`, `explain_screen.dart`): occlusion heatmap (drop of a
    candidate's log-probability when one of the 64 cells is left out of the pool), "A vs B"
    heatmaps, visual traits seen in the photo vs typical for each candidate, and the pipeline
    steps with this photo's numbers.

## Knowledge base (`build_kb.py` → `app/assets/species.sqlite`)

One row per class, keyed by `class_idx` (= the model's output index) and GBIF key. Built from
cached API responses (GBIF, Wikidata, Wikipedia) plus the hand-reviewed files in
`knowledge_base/`:

| File | What it does |
|---|---|
| `edibility_overrides.csv` | Corrects an edibility value only where a source is clearly wrong; adds caution notes (EN + TR), also for a whole genus; `genus_risk = deadly` marks genera with deadly species the data doesn't show |
| `lookalikes.csv` | Classic dangerous confusions (edible species → toxic lookalike); merged both ways with Wikidata "different from" |
| `common_names_tr_machine.csv` | Machine-translated Turkish names: `reviewed = yes` after a check, empty name = rejected (English is shown) |

Edibility is the most severe value any source reports. Derived columns used by the app:
`genus_risk`, `toxic_lookalikes`, `traits` (typical visual traits of the species' training photos)
and `photos` (bundled reference photos with credits).

## Design decisions

- **Frozen teacher + cached embeddings** instead of fine-tuning a large model: fits 8 GB of VRAM,
  and makes head/student/probe experiments cheap. A LoRA-tuned teacher was planned and dropped.
- **Prediction sets instead of a single answer**: look-alike species are the norm in fungi; a set
  with a coverage guarantee is the honest output, and the safety rules work on the whole set.
- **The single-photo conformal threshold is kept for several photos and for the month prior**:
  thresholds refitted for those cases give smaller sets but warn on fewer toxic photos.
- **No mushroom detector** (YOLO was in the original plan): the whole-photo view plus the heatmap
  covered most of what cropping would give, for far less work and app size.
- **Weak labels for traits**: FungiTastic's machine-written captions are noisy per photo but give
  ~630k labels for free; probes are only shown per photo where their AUROC is high.
- **Split export at the average pool**: enables an exact occlusion heatmap for a non-linear head
  without gradients, at no extra model size.

## Limitations

- Training data is ~99 % from Denmark. Worldwide accuracy (iNat test) is similar, but species
  coverage outside Europe is thin and the month prior reflects Danish seasons.
- 82 % of species have unknown edibility (no reliable source); they get no red warning of their
  own, only the orange rules and the "don't eat" badge.
- Detecting species that are not in the model is weak (AUROC 0.83); the gate only separates
  mushrooms from non-mushrooms.
- The APK is ~120 MB, mostly reference photos.
- Measured on test sets, not yet in a systematic field test.

## Further development

Roughly in order of value for effort:

1. **Smaller APK**: re-encode the reference photos smaller (`build_photos.py --size/--quality`),
   or one photo for rare species.
2. **Field test**: a labelled set of own photos, and accuracy per continent from the iNat test.
3. **Teacher targets on augmented crops**: the student sees random crops but learns the teacher's
   embedding of the whole image. Precomputing teacher embeddings for a few crops per image
   (one overnight run) should narrow the 7-point gap to the teacher.
4. **k-NN retrieval** over reference-photo embeddings: "similar photos" as evidence, and a
   distance-based unknown-species score.
5. **Natural-scene negatives for the gate** (`download.py negatives`): COCO has few leaves,
   moss or flowers.
6. **Region prior** (needs location permission) and more reviewed Turkish names and edibility
   data.
