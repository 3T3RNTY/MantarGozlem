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

/// One species in the prediction set, with its calibrated probability.
class Candidate {
  const Candidate(this.species, this.probability);
  final Species species;
  final double probability;
}

/// Reason for the orange caution: a possible species belongs to a genus with deadly species
/// ([genus] set), or is easily confused with a toxic species that isn't among the candidates
/// ([species] and [lookalike] set).
class Caution {
  const Caution.genus(String this.genus) : species = null, lookalike = null;
  const Caution.lookalike(String this.species, String this.lookalike) : genus = null;

  final String? genus;
  final String? species;
  final String? lookalike;
}

/// Everything the result screen needs, with the safety rules already applied.
class Assessment {
  const Assessment({
    required this.verdict,
    required this.candidates,
    required this.toxicCandidates,
    this.cautions = const [],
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

  /// Orange caution, shown after the red warning: risky genera and toxic lookalikes. On the
  /// test set it raises the share of deadly-species photos with a warning from 97 % to 99 %
  /// (docs/RESULTS.md, ml/scripts/app_rules.py safety).
  final List<Caution> cautions;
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

  bool get showCaution => cautions.isNotEmpty;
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
  // Same rule as warnings() in ml/scripts/app_rules.py.
  final names = {for (final c in candidates) c.species.scientificName};
  final cautions = [
    for (final g in {
      for (final c in candidates)
        if (c.species.inRiskyGenus && !c.species.edibility.isToxic) c.species.genus,
    })
      Caution.genus(g),
    for (final c in candidates)
      for (final l in c.species.toxicLookalikes)
        if (!names.contains(l)) Caution.lookalike(c.species.scientificName, l),
  ];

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
    cautions: cautions,
    coverage: 1 - meta.alpha,
    genus: topGenus.key,
    genusProbability: topGenus.value,
    traits: traits,
    gateLogit: gateLogit,
  );
}
