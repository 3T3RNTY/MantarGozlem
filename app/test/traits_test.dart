import 'package:flutter_test/flutter_test.dart';
import 'package:mantargozlem/data/species.dart';
import 'package:mantargozlem/ml/model_meta.dart';
import 'package:mantargozlem/ml/traits.dart';

const _red = TraitInfo(
  id: 'cap_red',
  en: 'red cap',
  tr: 'kırmızı şapka',
  threshold: 0.3,
  photo: true,
);
const _spots = TraitInfo(id: 'spots', en: 'spots', tr: 'benekler', threshold: 0.2, photo: false);
const _brown = TraitInfo(
  id: 'cap_brown',
  en: 'brown cap',
  tr: 'kahverengi şapka',
  threshold: 0.3,
  photo: true,
);
const _meta = ModelMeta(
  inputSize: 224,
  numClasses: 2,
  qhat: 0.9,
  rapsLambda: 0,
  kReg: 0,
  alpha: 0.1,
  traits: [_red, _spots, _brown],
);

Species _sp(int i, Map<String, int> traits) => Species(
  classIdx: i,
  scientificName: 'Amanita sp$i',
  genus: 'Amanita',
  edibility: Edibility.unknown,
  traits: traits,
);

void main() {
  final flyAgaric = _sp(0, {'cap_red': 52, 'spots': 50});
  final panther = _sp(1, {'cap_brown': 45, 'spots': 12});

  test('levels are relative to the trait threshold', () {
    expect(traitLevel(flyAgaric, _red), TraitLevel.typical);
    expect(traitLevel(panther, _spots), TraitLevel.sometimes); // 0.12 >= 0.2 / 2
    expect(traitLevel(panther, _red), TraitLevel.rare); // missing = 0
  });

  test('typical traits, most pronounced first', () {
    expect(typicalTraits(flyAgaric, _meta).map((t) => t.id), ['spots', 'cap_red']);
  });

  test('only single-photo-reliable traits above threshold count as seen', () {
    // spots is above its threshold but not reliable on one photo
    expect(seenTraits([0.9, 0.9, 0.1], _meta), [0]);
  });

  test('distinguishing traits are the ones the candidates disagree on', () {
    final rows = distinguishingTraits([flyAgaric, panther], _meta, {});
    expect(rows.map((t) => t.id), containsAll(['cap_red', 'cap_brown', 'spots']));
    expect(distinguishingTraits([flyAgaric, flyAgaric], _meta, {}), isEmpty);
  });
}
