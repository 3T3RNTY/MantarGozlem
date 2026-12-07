import 'dart:typed_data';

import '../data/species.dart';
import 'model_meta.dart';
import 'prediction.dart';

enum Verdict {
  /// One species clearly stands out (prediction set of size 1).
  single,

  /// Several species are possible; show the whole set.
  possible,

  /// Too uncertain for species; a genus is likely.
  genusOnly,

  /// Not confident at all (possibly not a mushroom / species not in the model).
  unknown,

  /// The mushroom gate says this photo doesn't show a mushroom.
  notMushroom,
}

class Candidate {
  const Candidate(this.species, this.probability);
  final Species species;
  final double probability;
}

/// Everything the result screen needs, with the safety rules already applied.
class Assessment {
  const Assessment({
    required this.verdict,
    required this.candidates,
    required this.toxicCandidates,
    required this.coverage,
    this.genus,
    this.genusProbability = 0,
    this.traits = const [],
    this.gateLogit,
  });

  final Verdict verdict;

  /// Prediction-set members, most likely first.
  final List<Candidate> candidates;

  /// Deadly/poisonous species anywhere in the prediction set. Non-empty => red warning first,
  /// whatever the verdict is.
  final List<Candidate> toxicCandidates;
  final String? genus;
  final double genusProbability;

  /// Calibrated probability that the true species is in [candidates] (1 - alpha).
  final double coverage;

  /// Probability of each visual trait (ModelMeta.traits order) in the photo; empty without a
  /// trait-capable model.
  final List<double> traits;

  /// Mean mushroom-gate logit (null without a gate); compared with ModelMeta.gateThreshold.
  final double? gateLogit;

  bool get showToxicWarning => toxicCandidates.isNotEmpty;
}

/// Turns calibrated probabilities into a safe, explainable answer.
Future<Assessment> assess(
  Float32List probs,
  ModelMeta meta, {
  required Future<List<Species>> Function(List<int> classIdx) lookup,
  required List<String> genusOfClass,
  double? gateLogit,
  List<double> traits = const [],
}) async {
  final set = predictionSet(probs, qhat: meta.qhat, lambda: meta.rapsLambda, kReg: meta.kReg);
  final species = await lookup(set);
  final candidates = [for (final s in species) Candidate(s, probs[s.classIdx])];
  final toxic = candidates.where((c) => c.species.edibility.isToxic).toList();

  final genera = genusProbabilities(probs, genusOfClass).entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final topGenus = genera.first;

  final top = candidates.first.probability;
  final threshold = meta.gateThreshold;
  final Verdict verdict;
  if (threshold != null && gateLogit != null && gateLogit < threshold) {
    verdict = Verdict.notMushroom;
  } else if (top >= meta.minTopProbability && set.length == 1) {
    verdict = Verdict.single;
  } else if (top >= meta.minTopProbability && set.length <= meta.maxSetSize) {
    verdict = Verdict.possible;
  } else if (topGenus.value >= meta.minGenusProbability) {
    verdict = Verdict.genusOnly;
  } else {
    verdict = Verdict.unknown;
  }
  return Assessment(
    verdict: verdict,
    candidates: candidates,
    toxicCandidates: toxic,
    coverage: 1 - meta.alpha,
    genus: topGenus.key,
    genusProbability: topGenus.value,
    traits: traits,
    gateLogit: gateLogit,
  );
}
