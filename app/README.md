# MantarGozlem app

Flutter app (Android; iOS builds for testers) for offline mushroom identification and a species
encyclopedia. The model and the species data come from the ML pipeline in `../ml`; see the
[repository README](../README.md) and [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md).

```powershell
flutter pub get
flutter run                                    # phone with USB debugging
flutter test                                   # unit tests (prediction sets, safety rules, ...)
flutter test integration_test -d <device-id>   # bundled models + database on the phone
flutter build apk --release --split-per-abi    # release APKs per CPU type
```

## iOS (for testers)

`ios/` builds only on a Mac with Xcode, and LiteRT needs a real iPhone (it may not run in the
Simulator). Copy the assets that are not in git (models, photos) into `assets/` first, then:

1. `flutter pub get`, open `ios/Runner.xcworkspace` in Xcode, Runner target → Signing &
   Capabilities → pick your team (a free Apple ID works; the app then expires after 7 days).
2. `flutter run --release` with the iPhone connected (enable Developer Mode on the phone).

Already set up: camera and photo permission texts (`Info.plist`), English/Turkish, and
`STRIP_STYLE = non-global` so release builds keep the LiteRT symbols that Dart looks up.
tflite_flutter has no Swift Package Manager support, so Flutter falls back to CocoaPods for it
(`sudo gem install cocoapods` or `brew install cocoapods` if missing). iPhone HEIC photos are
converted to JPEG by image_picker with the EXIF date kept, so the month prior still works.

## Assets

| Asset | Made by | In git |
|---|---|---|
| `assets/species.sqlite` | `ml/scripts/build_kb.py` | yes (the encyclopedia works on a fresh clone) |
| `assets/models/mantar_backbone.tflite`, `mantar_head.tflite`, `model_meta.json` | `ml/scripts/export_student.py` | no (~18 MB) |
| `assets/models/month_prior.bin` + keys in `model_meta.json` | `ml/scripts/app_rules.py` | no |
| `assets/photos/<class_idx>_<n>.webp` | `ml/scripts/build_photos.py` | no (~90 MB) |

Without the model files the app still runs; identification shows a "no model" notice. Without
photos the encyclopedia shows no images.

## Code layout (`lib/`)

```
main.dart                     entry point: theme, router, language
app/                          router (3 tabs), theme + edibility colours, UI language setting
data/                         Species (one database row) and the read-only SQLite repository
ml/
  classifier.dart             LiteRT backbone + head on a worker isolate; loads model_meta + month prior
  model_meta.dart             the settings written by the Python export (documents every key)
  image_ops.dart              decode + EXIF, quality check, the three test-time views
  prediction.dart             combine views/photos -> probabilities; conformal prediction set
  assessment.dart             verdict + safety rules (red warning, orange caution)
  explain.dart                occlusion heatmap from the feature map
  traits.dart                 visual traits: seen in the photo vs typical for a species
features/
  identify/                   start screen, controller (photo -> answer), result, explanation
  encyclopedia/               search/filter list and species detail
  about/                      language, disclaimer, model facts, credits
widgets/                      safety banners and badges, species photo with credit
l10n/                         app_en.arb, app_tr.arb -> generated AppLocalizations
```

The flow of one identification: `IdentifyScreen` picks a photo → `IdentifyController` decodes it
off the UI thread, runs the views through `Classifier`, combines them (`combineViews`, with the
multi-photo temperature and month prior) → `assess` builds the prediction set, verdict and
warnings → `ResultView`. More photos of the same mushroom go through `addPhoto` and are combined
with the earlier ones.

## Working on it

- **Strings**: edit `lib/l10n/app_en.arb` (template) and `app_tr.arb`, then `flutter gen-l10n`
  (the generated files are committed).
- **Rules** in `prediction.dart` / `assessment.dart` mirror `ml/scripts/app_rules.py`, which
  measures them on the test set. Change both together and add a unit test in `test/`.
- **Launcher icon**: `tool/make_launcher_icon.py` draws it (run with the ml venv's Python).
- `flutter analyze` must stay clean; format with `dart format`.
