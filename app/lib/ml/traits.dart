import '../data/species.dart';
import 'model_meta.dart';

/// How often a trait shows on a species' photos, relative to the trait's detection threshold.
enum TraitLevel { typical, sometimes, rare }

/// How typical trait [t] is for species [s], from its training-photo profile.
TraitLevel traitLevel(Species s, TraitInfo t) {
  final share = (s.traits[t.id] ?? 0) / 100;
  if (share >= t.threshold) return TraitLevel.typical;
  if (share >= t.threshold / 2) return TraitLevel.sometimes;
  return TraitLevel.rare;
}

/// Traits typical for [s], most pronounced first.
List<TraitInfo> typicalTraits(Species s, ModelMeta meta) {
  final out = [
    for (final t in meta.traits)
      if (traitLevel(s, t) == TraitLevel.typical) t,
  ];
  double strength(TraitInfo t) => (s.traits[t.id] ?? 0) / 100 / t.threshold;
  return out..sort((a, b) => strength(b).compareTo(strength(a)));
}

/// Indices (into meta.traits) of the traits seen in the photo: reliable for a single photo and
/// above their threshold; clearest first.
List<int> seenTraits(List<double> probs, ModelMeta meta) {
  final out = [
    for (var k = 0; k < probs.length; k++)
      if (meta.traits[k].photo && probs[k] >= meta.traits[k].threshold) k,
  ];
  double strength(int k) => probs[k] / meta.traits[k].threshold;
  return out..sort((a, b) => strength(b).compareTo(strength(a)));
}

/// Traits on which [candidates] differ (typical for some, rare for others) or that were seen in
/// the photo, most telling first; at most [max].
List<TraitInfo> distinguishingTraits(
  List<Species> candidates,
  ModelMeta meta,
  Set<String> seen, {
  int max = 8,
}) {
  double spread(TraitInfo t) {
    final shares = [for (final s in candidates) (s.traits[t.id] ?? 0) / 100 / t.threshold];
    return shares.reduce((a, b) => a > b ? a : b) - shares.reduce((a, b) => a < b ? a : b);
  }

  final out = [
    for (final t in meta.traits)
      if (candidates.map((s) => traitLevel(s, t)).toSet().length > 1 ||
          (seen.contains(t.id) && candidates.any((s) => traitLevel(s, t) != TraitLevel.typical)))
        t,
  ]..sort((a, b) => spread(b).compareTo(spread(a)));
  return out.take(max).toList();
}
