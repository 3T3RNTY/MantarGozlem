// On-device check of the bundled knowledge base: flutter test integration_test -d <device>
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mantargozlem/data/species.dart';
import 'package:mantargozlem/data/species_repository.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('every species row parses and the screens\' queries work', (tester) async {
    final repo = await SpeciesRepository.open();
    final all = await repo.search('', limit: 100000); // Species tab (parses every row)
    expect(all.length, greaterThan(2900));
    expect((await repo.search('amanita')).isNotEmpty, isTrue);
    expect((await repo.search('', edibility: Edibility.deadly)).isNotEmpty, isTrue);
    final genera = await repo.genusOfAllClasses(); // identify: genus fallback
    expect(genera.length, all.length);
    final some = await repo.byClasses([0, 1, 2]); // identify: candidate lookup
    expect(some.length, 3);
    final deathCap = await repo.byName('Amanita phalloides');
    expect(deathCap?.edibility, Edibility.deadly);
  });
}
