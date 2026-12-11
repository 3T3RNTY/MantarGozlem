import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/species_repository.dart';
import '../../ml/assessment.dart';
import '../../ml/classifier.dart';
import '../../ml/image_ops.dart';
import '../../ml/prediction.dart';

/// Photos of one mushroom that are combined into one answer (cap, underside, stem). On the
/// test set, 2 photos raise top-1 accuracy from 69 % to 81 % (docs/RESULTS.md).
const maxPhotos = 3;

sealed class IdentifyState {
  const IdentifyState();
}

/// No photo yet: the start screen.
class IdentifyIdle extends IdentifyState {
  const IdentifyIdle();
}

/// A photo is being analysed (shown with a progress indicator).
class IdentifyBusy extends IdentifyState {
  const IdentifyBusy(this.photo);
  final Uint8List photo;
}

/// The photo couldn't be read, or identification threw.
class IdentifyFailed extends IdentifyState {
  const IdentifyFailed({this.error, this.photo});

  /// Null when the photo couldn't be decoded; otherwise what went wrong during identification.
  final String? error;
  final Uint8List? photo;
}

/// The answer for one to [maxPhotos] photos of the same mushroom.
class IdentifyDone extends IdentifyState {
  const IdentifyDone({
    required this.photo,
    required this.quality,
    this.photos = const [],
    this.assessment,
    this.features,
    this.photoAspect = 1,
    this.month,
    this.addFailed = false,
  });

  /// The first photo: shown large, and the one the heatmap is drawn over.
  final Uint8List photo;

  /// All photos of this mushroom, the first one included.
  final List<Uint8List> photos;

  /// Width / height of the first photo after EXIF rotation (the heatmap is laid over it).
  final double photoAspect;

  /// Quality of the first photo with a problem, else of the first photo.
  final ImageQuality quality;

  /// Null when no model is installed yet (quality check only).
  final Assessment? assessment;

  /// Backbone feature map of the first photo's whole-photo view, for the heatmap (explain.dart).
  final Float32List? features;

  /// Month the photos were taken (EXIF date, or today for camera shots); null = unknown, so no
  /// month prior was used.
  final int? month;

  /// The last added photo couldn't be read; the result is unchanged.
  final bool addFailed;

  bool get canAddPhoto => assessment != null && photos.length < maxPhotos;
}

/// One analysed photo: its quality, the model outputs of its views and the full view's features.
class _Photo {
  const _Photo(this.bytes, this.quality, this.aspect, this.month, this.outputs, this.features);
  final Uint8List bytes;
  final ImageQuality quality;
  final double aspect;
  final int? month;
  final List<Float32List> outputs;
  final Float32List? features;
}

/// Photo(s) -> quality check -> model -> prediction set -> safety assessment.
class IdentifyController extends Notifier<IdentifyState> {
  final List<_Photo> _photos = [];

  @override
  IdentifyState build() => const IdentifyIdle();

  void reset() {
    _photos.clear();
    state = const IdentifyIdle();
  }

  /// Starts a new identification. [fromCamera]: a photo taken just now, so today's month
  /// applies when it has no EXIF date.
  Future<void> identify(Uint8List photo, {bool fromCamera = false}) async {
    _photos.clear();
    state = IdentifyBusy(photo);
    try {
      final p = await _analyse(photo, fromCamera);
      if (p == null) {
        state = IdentifyFailed(photo: photo);
        return;
      }
      _photos.add(p);
      state = await _result();
    } catch (e) {
      state = IdentifyFailed(error: '$e', photo: photo);
    }
  }

  /// Adds another photo of the same mushroom (e.g. the underside or the stem) to the answer.
  Future<void> addPhoto(Uint8List photo, {bool fromCamera = false}) async {
    final previous = state;
    if (previous is! IdentifyDone || !previous.canAddPhoto) return;
    state = IdentifyBusy(photo);
    try {
      final p = await _analyse(photo, fromCamera);
      if (p == null) {
        state = IdentifyDone(
          photo: previous.photo,
          photos: previous.photos,
          quality: previous.quality,
          assessment: previous.assessment,
          features: previous.features,
          photoAspect: previous.photoAspect,
          month: previous.month,
          addFailed: true,
        );
        return;
      }
      _photos.add(p);
      state = await _result();
    } catch (e) {
      state = IdentifyFailed(error: '$e', photo: photo);
    }
  }

  Future<_Photo?> _analyse(Uint8List photo, bool fromCamera) async {
    final classifier = await ref.read(classifierProvider.future);
    final size = classifier?.meta.inputSize ?? 224;
    final views = classifier?.meta.views ?? const ['center'];

    // Decoding/resizing a 12 MP photo takes a while: keep it off the UI isolate.
    final prepared = await Isolate.run(() {
      final decoded = decodePhoto(photo);
      if (decoded == null) return null;
      return (
        measureQuality(decoded),
        toModelInputs(decoded, size, views),
        decoded.width / decoded.height,
        photoMonth(decoded),
      );
    });
    if (prepared == null) return null;
    final (quality, inputs, aspect, exifMonth) = prepared;
    final month = exifMonth ?? (fromCamera ? DateTime.now().month : null);
    if (classifier == null) return _Photo(photo, quality, aspect, month, const [], null);

    final runs = [for (final input in inputs) await classifier.predict(input)];
    // The heatmap is drawn over the whole photo, so keep the 'full' view's features.
    final full = views.indexOf('full');
    return _Photo(photo, quality, aspect, month, [
      for (final r in runs) r.output,
    ], runs[full < 0 ? 0 : full].features);
  }

  Future<IdentifyDone> _result() async {
    final first = _photos.first;
    final quality = _photos
        .map((p) => p.quality)
        .firstWhere((q) => !q.isOk, orElse: () => first.quality);
    final month = _photos.map((p) => p.month).firstWhere((m) => m != null, orElse: () => null);
    final photos = [for (final p in _photos) p.bytes];
    final classifier = await ref.read(classifierProvider.future);
    if (classifier == null) {
      return IdentifyDone(
        photo: first.bytes,
        photos: photos,
        quality: quality,
        photoAspect: first.aspect,
      );
    }

    final meta = classifier.meta;
    final (:probs, :gate, :traits) = combineViews(
      [for (final p in _photos) ...p.outputs],
      meta,
      temperature: meta.multiPhotoTemperature[_photos.length] ?? 1,
      prior: classifier.monthPrior(month),
    );
    final repo = await ref.read(speciesRepositoryProvider.future);
    final genusOfClass = await ref.read(genusOfClassProvider.future);
    final assessment = await assess(
      probs,
      meta,
      lookup: repo.byClasses,
      genusOfClass: genusOfClass,
      gateLogit: gate,
      traits: traits,
    );
    return IdentifyDone(
      photo: first.bytes,
      photos: photos,
      quality: quality,
      assessment: assessment,
      features: first.features,
      photoAspect: first.aspect,
      month: month,
    );
  }
}

/// The identify tab's state; kept while the user browses other tabs.
final identifyProvider = NotifierProvider<IdentifyController, IdentifyState>(
  IdentifyController.new,
);

/// Genus name of every class index (for genus-level fallback answers).
final genusOfClassProvider = FutureProvider<List<String>>((ref) async {
  final repo = await ref.watch(speciesRepositoryProvider.future);
  return repo.genusOfAllClasses();
});
