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
  const IdentifyFailed(this.message, {this.photo});
  final String message;
  final Uint8List? photo;
}

class IdentifyDone extends IdentifyState {
  const IdentifyDone({required this.photo, required this.quality, this.assessment});
  final Uint8List photo;
  final ImageQuality quality;

  /// Null when no model is installed yet (quality check only).
  final Assessment? assessment;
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
        return (measureQuality(decoded), toModelInputs(decoded, size, views, nchw: nchw));
      });
      if (prepared == null) {
        state = IdentifyFailed('Could not read this image.', photo: photo);
        return;
      }
      final (quality, inputs) = prepared;
      if (classifier == null) {
        state = IdentifyDone(photo: photo, quality: quality);
        return;
      }

      final outputs = [for (final input in inputs) await classifier.predict(input)];
      final (:probs, :gate) = combineViews(outputs, classifier.meta);
      final repo = await ref.read(speciesRepositoryProvider.future);
      final genusOfClass = await ref.read(genusOfClassProvider.future);
      final assessment = await assess(
        probs,
        classifier.meta,
        lookup: repo.byClasses,
        genusOfClass: genusOfClass,
        gateLogit: gate,
      );
      state = IdentifyDone(photo: photo, quality: quality, assessment: assessment);
    } catch (e) {
      state = IdentifyFailed('Identification failed: $e', photo: photo);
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
