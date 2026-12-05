import 'dart:typed_data';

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
