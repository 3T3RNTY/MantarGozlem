import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mantargozlem/data/species.dart';
import 'package:mantargozlem/ml/assessment.dart';
import 'package:mantargozlem/ml/model_meta.dart';
import 'package:mantargozlem/ml/prediction.dart';

Species _sp(int i, String genus, Edibility e) =>
    Species(classIdx: i, scientificName: '$genus sp$i', genus: genus, edibility: e);

void main() {
  group('predictionSet', () {
    final probs = Float32List.fromList([0.05, 0.6, 0.25, 0.1]);

    test('always contains the top class', () {
      expect(predictionSet(probs, qhat: 0), [1]);
    });

    test('adds classes while the mass ranked above stays within qhat', () {
      // ranked: 1 (0.6), 2 (0.25), 3 (0.1), 0 (0.05); mass above: 0.6, 0.85, 0.95
      expect(predictionSet(probs, qhat: 0.7), [1, 2]);
      expect(predictionSet(probs, qhat: 0.9), [1, 2, 3]);
      expect(predictionSet(probs, qhat: 1.0), [1, 2, 3, 0]);
    });

    test('RAPS penalty shrinks the set beyond kReg', () {
      expect(predictionSet(probs, qhat: 0.9, lambda: 0.1, kReg: 2), [1, 2]);
    });
  });

  group('assess', () {
    const meta = ModelMeta(
      inputSize: 224,
      numClasses: 4,
      qhat: 0.9,
      rapsLambda: 0,
      kReg: 0,
      alpha: 0.1,
    );
    final species = [
      _sp(0, 'Amanita', Edibility.deadly),
      _sp(1, 'Agaricus', Edibility.edible),
      _sp(2, 'Agaricus', Edibility.edible),
      _sp(3, 'Boletus', Edibility.edible),
    ];
    Future<List<Species>> lookup(List<int> ids) async => [for (final i in ids) species[i]];
    final genusOf = [for (final s in species) s.genus];

    test('toxic warning when a deadly species is anywhere in the set', () async {
      final a = await assess(
        Float32List.fromList([0.1, 0.7, 0.15, 0.05]),
        meta,
        lookup: lookup,
        genusOfClass: genusOf,
      );
      expect(a.candidates.map((c) => c.species.classIdx), [1, 2, 0]);
      expect(a.showToxicWarning, isTrue);
      expect(a.toxicCandidates.single.species.genus, 'Amanita');
    });

    test('single confident species', () async {
      final a = await assess(
        Float32List.fromList([0.01, 0.97, 0.01, 0.01]),
        meta,
        lookup: lookup,
        genusOfClass: genusOf,
      );
      expect(a.verdict, Verdict.single);
      expect(a.showToxicWarning, isFalse);
    });

    test('falls back to genus when no single species is likely', () async {
      const strict = ModelMeta(
        inputSize: 224,
        numClasses: 4,
        qhat: 0.9,
        rapsLambda: 0,
        kReg: 0,
        alpha: 0.1,
        minTopProbability: 0.5,
      );
      // Two Agaricus species split 80% between them; neither reaches 50% on its own.
      final a = await assess(
        Float32List.fromList([0.05, 0.4, 0.4, 0.15]),
        strict,
        lookup: lookup,
        genusOfClass: genusOf,
      );
      expect(a.verdict, Verdict.genusOnly);
      expect(a.genus, 'Agaricus');
      expect(a.genusProbability, closeTo(0.8, 1e-6));
    });

    test('gate below threshold => not a mushroom, candidates kept', () async {
      const gated = ModelMeta(
        inputSize: 224,
        numClasses: 4,
        qhat: 0.9,
        rapsLambda: 0,
        kReg: 0,
        alpha: 0.1,
        output: 'logits_gate',
        gateThreshold: 0,
      );
      final probs = Float32List.fromList([0.01, 0.97, 0.01, 0.01]);
      Future<Assessment> run(double gate) =>
          assess(probs, gated, lookup: lookup, genusOfClass: genusOf, gateLogit: gate);
      final rejected = await run(-2);
      expect(rejected.verdict, Verdict.notMushroom);
      expect(rejected.candidates, isNotEmpty);
      expect((await run(2)).verdict, Verdict.single);
    });
  });

  group('combineViews', () {
    const meta = ModelMeta(
      inputSize: 224,
      numClasses: 3,
      qhat: 0.9,
      rapsLambda: 0,
      kReg: 0,
      alpha: 0.1,
      output: 'logits_gate',
    );

    test('averages logits before the softmax, and the gate logit', () {
      final r = combineViews([
        Float32List.fromList([2, 0, 0, 1]),
        Float32List.fromList([0, 0, 0, 3]),
      ], meta);
      // mean logits [1, 0, 0] -> softmax
      final e = math.e;
      expect(r.probs[0], closeTo(e / (e + 2), 1e-6));
      expect(r.probs.reduce((a, b) => a + b), closeTo(1, 1e-6));
      expect(r.gate, closeTo(2, 1e-9));
    });

    test('trait logits after the gate are averaged, then squashed', () {
      const withTraits = ModelMeta(
        inputSize: 224,
        numClasses: 2,
        qhat: 0.9,
        rapsLambda: 0,
        kReg: 0,
        alpha: 0.1,
        output: 'split',
        traits: [
          TraitInfo(id: 'cap_red', en: 'red cap', tr: 'kırmızı şapka', threshold: 0.3, photo: true),
        ],
      );
      final r = combineViews([
        Float32List.fromList([0, 0, 1, 2]),
        Float32List.fromList([0, 0, 1, -2]),
      ], withTraits);
      expect(r.gate, closeTo(1, 1e-9));
      expect(r.traits.single, closeTo(0.5, 1e-9));
    });

    test('old probability models: plain average, no gate', () {
      const old = ModelMeta(
        inputSize: 224,
        numClasses: 2,
        qhat: 0.9,
        rapsLambda: 0,
        kReg: 0,
        alpha: 0.1,
      );
      final r = combineViews([
        Float32List.fromList([0.2, 0.8]),
      ], old);
      expect(r.probs[1], closeTo(0.8, 1e-6));
      expect(r.gate, isNull);
    });
  });
}
