import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/locale.dart';
import '../../app/theme.dart';
import '../../data/species.dart';
import '../../data/species_repository.dart';
import '../../widgets/safety.dart';
import '../../widgets/species_photo.dart';

typedef _Query = ({String text, Edibility? edibility});

final _queryProvider = NotifierProvider<_QueryNotifier, _Query>(_QueryNotifier.new);

class _QueryNotifier extends Notifier<_Query> {
  @override
  _Query build() => (text: '', edibility: null);
  void setText(String t) => state = (text: t, edibility: state.edibility);
  void setEdibility(Edibility? e) => state = (text: state.text, edibility: e);
}

final _resultsProvider = FutureProvider<List<Species>>((ref) async {
  final q = ref.watch(_queryProvider);
  final repo = await ref.watch(speciesRepositoryProvider.future);
  return repo.search(q.text, edibility: q.edibility);
});

/// Offline encyclopedia over the bundled knowledge base, most observed species first.
class EncyclopediaScreen extends ConsumerWidget {
  const EncyclopediaScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(_queryProvider);
    final results = ref.watch(_resultsProvider);
    final turkish = useTurkish(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.speciesTitle)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SearchBar(
              hintText: context.l10n.searchHint,
              leading: const Icon(Icons.search),
              onChanged: ref.read(_queryProvider.notifier).setText,
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final e in Edibility.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: FilterChip(
                      label: Text(edibilityLabel(context.l10n, e)),
                      selected: query.edibility == e,
                      onSelected: (on) =>
                          ref.read(_queryProvider.notifier).setEdibility(on ? e : null),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: results.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text(context.l10n.loadError('$e'))),
              data: (list) => list.isEmpty
                  ? Center(child: Text(context.l10n.noSpeciesFound))
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final s = list[i];
                        final names = s.commonNames(turkish: turkish);
                        return ListTile(
                          leading: s.photos.isEmpty
                              ? null
                              : ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: SpeciesPhotoImage(s.photos.first, width: 48, height: 48),
                                ),
                          title: Text(
                            s.scientificName,
                            style: const TextStyle(fontStyle: FontStyle.italic),
                          ),
                          subtitle: Text(
                            names.isEmpty
                                ? s.family ?? s.genus
                                : s.namesMachineTranslated(turkish: turkish)
                                ? '${names.first} (${Species.machineTranslationLabel})'
                                : names.first,
                          ),
                          trailing: EdibilityBadge(s.edibility),
                          onTap: () => context.go('/species/${s.classIdx}'),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
