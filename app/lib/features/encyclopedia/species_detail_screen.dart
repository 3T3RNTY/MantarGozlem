import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/locale.dart';
import '../../app/theme.dart';
import '../../l10n/app_localizations.dart';
import '../../data/species.dart';
import '../../data/species_repository.dart';
import '../../ml/classifier.dart';
import '../../ml/traits.dart';
import '../../widgets/safety.dart';
import '../../widgets/species_photo.dart';

final _speciesProvider = FutureProvider.family<Species?, int>((ref, classIdx) async {
  final repo = await ref.watch(speciesRepositoryProvider.future);
  return repo.byClass(classIdx);
});

String? _commonness(AppLocalizations l, String? value) => switch (value) {
  'very_common' => l.commonnessVeryCommon,
  'common' => l.commonnessCommon,
  'uncommon' => l.commonnessUncommon,
  'rare' => l.commonnessRare,
  _ => value,
};

/// Everything the knowledge base knows about one species: photos, names, edibility and
/// notes, typical visual traits, summary, lookalikes and links.
class SpeciesDetailScreen extends ConsumerWidget {
  const SpeciesDetailScreen({super.key, required this.classIdx});
  final int classIdx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final species = ref.watch(_speciesProvider(classIdx));
    return Scaffold(
      appBar: AppBar(),
      body: species.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (s) => s == null ? Center(child: Text(context.l10n.unknownSpecies)) : _Detail(s),
      ),
    );
  }
}

class _Detail extends ConsumerWidget {
  const _Detail(this.s);
  final Species s;

  Future<void> _openLookalike(BuildContext context, WidgetRef ref, String name) async {
    final repo = await ref.read(speciesRepositoryProvider.future);
    final other = await repo.byName(name);
    if (other != null && context.mounted) context.go('/species/${other.classIdx}');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final l = context.l10n;
    final turkish = useTurkish(context);
    final names = s.commonNames(turkish: turkish);
    final summary = s.summary(turkish: turkish);
    final note = s.note(turkish: turkish);
    final commonness = _commonness(l, s.commonness);
    final meta = ref.watch(classifierProvider).value?.meta;
    final typical = meta == null ? const [] : typicalTraits(s, meta);
    final links = <(String, String?)>[
      ('Wikipedia', turkish ? (s.wikipediaTr ?? s.wikipediaEn) : s.wikipediaEn),
      ('iNaturalist', s.inaturalist),
      ('GBIF', s.gbif),
      ('Wikidata', s.wikidata),
    ].where((l) => l.$2 != null);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (s.photos.isNotEmpty) ...[_Photos(s.photos), const SizedBox(height: 12)],
        Text(s.scientificName, style: text.headlineSmall?.copyWith(fontStyle: FontStyle.italic)),
        if (names.isNotEmpty) Text(names.join(' · '), style: text.titleMedium),
        if (s.namesMachineTranslated(turkish: turkish))
          Text(
            'İlk ad İngilizceden ${Species.machineTranslationLabel}dir; gerçek Türkçe adı farklı '
            'olabilir.',
            style: text.bodySmall,
          ),
        const SizedBox(height: 4),
        Text([s.family, s.order].whereType<String>().join(' · '), style: text.bodySmall),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            EdibilityBadge(s.edibility),
            if (commonness != null) Chip(label: Text(commonness)),
          ],
        ),
        if (typical.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            l.typicalLook(typical.take(5).map((t) => t.label(turkish: turkish)).join(' · ')),
            style: text.bodyMedium,
          ),
        ],
        if (s.edibility.isToxic) ...[
          const SizedBox(height: 12),
          ToxicWarning(names: [s.scientificName]),
        ],
        if (note != null) ...[const SizedBox(height: 12), CautionNote(note)],
        if (summary != null) ...[
          const SizedBox(height: 16),
          Text(summary, style: text.bodyMedium),
          Text(l.wikipediaSource, style: text.labelSmall),
        ],
        if (s.lookalikes.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(l.confusedWith, style: text.titleSmall),
          Wrap(
            spacing: 8,
            children: [
              for (final l in s.lookalikes)
                ActionChip(
                  label: Text(l, style: const TextStyle(fontStyle: FontStyle.italic)),
                  onPressed: () => _openLookalike(context, ref, l),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        Text(l.learnMore, style: text.titleSmall),
        Wrap(
          spacing: 8,
          children: [
            for (final (label, url) in links)
              ActionChip(
                avatar: const Icon(Icons.open_in_new, size: 16),
                label: Text(label),
                onPressed: () => launchUrl(Uri.parse(url!), mode: LaunchMode.externalApplication),
              ),
          ],
        ),
        if (s.gbifOccurrences != null) ...[
          const SizedBox(height: 16),
          Text(l.observations(s.gbifOccurrences!), style: text.bodySmall),
        ],
        const Disclaimer(),
      ],
    );
  }
}

/// The bundled reference photos, swipeable, with the credit of the one shown.
class _Photos extends StatefulWidget {
  const _Photos(this.photos);
  final List<SpeciesPhoto> photos;

  @override
  State<_Photos> createState() => _PhotosState();
}

class _PhotosState extends State<_Photos> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final photos = widget.photos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 240,
            child: PageView(
              onPageChanged: (i) => setState(() => _page = i),
              children: [for (final p in photos) SpeciesPhotoImage(p)],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                photoCredit(context, photos[_page]),
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
            if (photos.length > 1) Text('${_page + 1}/${photos.length}'),
          ],
        ),
      ],
    );
  }
}
