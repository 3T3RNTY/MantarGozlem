import 'package:flutter_test/flutter_test.dart';
import 'package:mantargozlem/data/species.dart';

void main() {
  test('fromRow accepts whole numbers stored as REAL', () {
    // Older species.sqlite builds stored gbif_key / gbif_occurrences as REAL.
    final s = Species.fromRow({
      'class_idx': 3,
      'gbif_key': 5240325.0,
      'scientific_name': 'Amanita phalloides',
      'genus': 'Amanita',
      'edibility': 'deadly',
      'gbif_occurrences': 12345.0,
      'common_names_tr_is_fallback': 1,
      'lookalikes': 'Agaricus campestris; Russula virescens',
    });
    expect(s.gbifKey, 5240325);
    expect(s.gbifOccurrences, 12345);
    expect(s.edibility, Edibility.deadly);
    expect(s.commonNamesTrIsFallback, isTrue);
    expect(s.lookalikes, ['Agaricus campestris', 'Russula virescens']);
  });
}
