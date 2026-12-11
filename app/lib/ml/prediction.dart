import 'dart:math' as math;
import 'dart:typed_data';

import 'model_meta.dart';

/// Averages the model outputs for several views of one photo (test-time augmentation), or of
/// the views of several photos of one mushroom.
/// Returns calibrated class probabilities, the mean mushroom-gate logit (null if the model
/// has no gate) and the trait probabilities (empty if the model has no traits). Logits are
/// averaged before the softmax / sigmoid, as in ml/scripts/export_student.py; the mean class
/// logits are then divided by [temperature] (ModelMeta.multiPhotoTemperature for several
/// photos) and [prior] is added (the month prior, Classifier.monthPrior), as in
/// ml/scripts/app_rules.py.
({Float32List probs, double? gate, List<double> traits}) combineViews(
  List<Float32List> outputs,
  ModelMeta meta, {
  double temperature = 1,
  Float32List? prior,
}) {
  final n = meta.numClasses;
  final mean = Float64List(n);
  for (final o in outputs) {
    for (var i = 0; i < n; i++) {
      mean[i] += o[i] / outputs.length;
    }
  }
  if (meta.output == 'probs') {
    return (probs: Float32List.fromList(mean), gate: null, traits: const <double>[]);
  }
  for (var i = 0; i < n; i++) {
    mean[i] = mean[i] / temperature + (prior?[i] ?? 0);
  }
  var max = mean[0];
  for (final v in mean) {
    if (v > max) max = v;
  }
  var sum = 0.0;
  for (var i = 0; i < n; i++) {
    sum += mean[i] = math.exp(mean[i] - max);
  }
  final probs = Float32List(n);
  for (var i = 0; i < n; i++) {
    probs[i] = mean[i] / sum;
  }
  double meanAt(int i) => outputs.fold<double>(0, (a, o) => a + o[i]) / outputs.length;
  final traits = [
    for (var k = 0; k < meta.traits.length; k++) 1 / (1 + math.exp(-meanAt(n + 1 + k))),
  ];
  return (probs: probs, gate: meanAt(n), traits: traits);
}

/// Conformal prediction set (deterministic RAPS) over calibrated class probabilities.
///
/// Classes are added in order of probability while
///   (probability mass ranked above the class) + lambda * max(0, rank - kReg) <= qhat.
/// This is the non-randomised RAPS rule; `qhat` must be calibrated with the same rule
/// (ml/scripts/export_student.py does this), which guarantees >= 1 - alpha coverage.
/// The top-1 class is always included.
List<int> predictionSet(
  Float32List probs, {
  required double qhat,
  double lambda = 0,
  int kReg = 0,
}) {
  final order = List<int>.generate(probs.length, (i) => i)
    ..sort((a, b) => probs[b].compareTo(probs[a]));
  final out = <int>[order.first];
  var massAbove = probs[order.first];
  for (var rank = 2; rank <= order.length; rank++) {
    final penalty = lambda * (rank - kReg > 0 ? rank - kReg : 0);
    if (massAbove + penalty > qhat) break;
    final c = order[rank - 1];
    out.add(c);
    massAbove += probs[c];
  }
  return out;
}

/// Total probability per genus (for "probably `Genus` sp." when species-level is unsure).
Map<String, double> genusProbabilities(Float32List probs, List<String> genusOfClass) {
  final out = <String, double>{};
  for (var i = 0; i < probs.length; i++) {
    out.update(genusOfClass[i], (v) => v + probs[i], ifAbsent: () => probs[i]);
  }
  return out;
}
