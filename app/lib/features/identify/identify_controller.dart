import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/species_repository.dart';
import '../../ml/assessment.dart';
import '../../ml/classifier.dart';
import '../../ml/image_ops.dart';
import '../../ml/prediction.dart';

sealed class IdentifyState {
  const IdentifyState();
}

class IdentifyIdle extends IdentifyState {
  const IdentifyIdle();
}

class IdentifyBusy extends IdentifyState {
  const IdentifyBusy(this.photo);
  final Uint8List photo;
}

class IdentifyFailed extends IdentifyState {
  const IdentifyFailed({this.error, this.photo});

  /// Null when the photo couldn't be decoded; otherwise what went wrong during identification.
  final String? error;
  final Uint8List? photo;
}

class IdentifyDone extends IdentifyState {
  const IdentifyDone({
    required this.photo,
    required this.quality,
    this.assessment,
    this.features,
    this.photoAspect = 1,
  });
  final Uint8List photo;

  /// Width / height of the photo after EXIF rotation (the heatmap is laid over it).
  final double photoAspect;
  final ImageQuality quality;

  /// Null when no model is installed yet (quality check only).
  final Assessment? assessment;

  /// Backbone feature map of the whole-photo view, for the heatmap (explain.dart).
  final Float32List? features;
}

/// Photo -> quality check -> model -> prediction set -> safety assessment.
class IdentifyController extends Notifier<IdentifyState> {
  @override
  IdentifyState build() => const IdentifyIdle();

  void reset() => state = const IdentifyIdle();

  Future<void> identify(Uint8List photo) async {
    state = IdentifyBusy(photo);
    try {
      final classifier = await ref.read(classifierProvider.future);
      final size = classifier?.meta.inputSize ?? 224;
      final nchw = classifier?.meta.nchw ?? false;
      final views = classifier?.meta.views ?? const ['center'];

      // Decoding/resizing a 12 MP photo takes a while: keep it off the UI isolate.
      final prepared = await Isolate.run(() {
        final decoded = decodePhoto(photo);
        if (decoded == null) return null;
        return (
          measureQuality(decoded),
          toModelInputs(decoded, size, views, nchw: nchw),
          decoded.width / decoded.height,
        );
      });
      if (prepared == null) {
        state = IdentifyFailed(photo: photo);
        return;
      }
      final (quality, inputs, aspect) = prepared;
      if (classifier == null) {
        state = IdentifyDone(photo: photo, quality: quality, photoAspect: aspect);
        return;
      }

      final runs = [for (final input in inputs) await classifier.predict(input)];
      final (:probs, :gate, :traits) = combineViews([
        for (final r in runs) r.output,
      ], classifier.meta);
      // The heatmap is drawn over the whole photo, so keep the 'full' view's features.
      final full = views.indexOf('full');
      final repo = await ref.read(speciesRepositoryProvider.future);
      final genusOfClass = await ref.read(genusOfClassProvider.future);
      final assessment = await assess(
        probs,
        classifier.meta,
        lookup: repo.byClasses,
        genusOfClass: genusOfClass,
        gateLogit: gate,
        traits: traits,
      );
      state = IdentifyDone(
        photo: photo,
        quality: quality,
        assessment: assessment,
        features: runs[full < 0 ? 0 : full].features,
        photoAspect: aspect,
      );
    } catch (e) {
      state = IdentifyFailed(error: '$e', photo: photo);
    }
  }
}

final identifyProvider = NotifierProvider<IdentifyController, IdentifyState>(
  IdentifyController.new,
);

/// Genus name of every class index (for genus-level fallback answers).
final genusOfClassProvider = FutureProvider<List<String>>((ref) async {
  final repo = await ref.watch(speciesRepositoryProvider.future);
  return repo.genusOfAllClasses();
});
