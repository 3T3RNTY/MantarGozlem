import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../data/species.dart';
import '../../data/species_repository.dart';
import '../../widgets/safety.dart';

final _speciesProvider = FutureProvider.family<Species?, int>((ref, classIdx) async {
  final repo = await ref.watch(speciesRepositoryProvider.future);
  return repo.byClass(classIdx);
});

const _commonness = {
  'very_common': 'Very common',
  'common': 'Common',
  'uncommon': 'Uncommon',
  'rare': 'Rarely recorded',
};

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
        data: (s) => s == null ? const Center(child: Text('Unknown species')) : _Detail(s),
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
    final turkish = useTurkish(context);
    final names = s.commonNames(turkish: turkish);
    final summary = s.summary(turkish: turkish);
    final links = <(String, String?)>[
      ('Wikipedia', turkish ? (s.wikipediaTr ?? s.wikipediaEn) : s.wikipediaEn),
      ('iNaturalist', s.inaturalist),
      ('GBIF', s.gbif),
      ('Wikidata', s.wikidata),
    ].where((l) => l.$2 != null);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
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
            if (s.commonness != null) Chip(label: Text(_commonness[s.commonness] ?? s.commonness!)),
          ],
        ),
        if (s.edibility.isToxic) ...[
          const SizedBox(height: 12),
          ToxicWarning(names: [s.scientificName]),
        ],
        if (s.edibilityNote != null) ...[const SizedBox(height: 12), CautionNote(s.edibilityNote!)],
        if (summary != null) ...[
          const SizedBox(height: 16),
          Text(summary, style: text.bodyMedium),
          Text('Source: Wikipedia (CC BY-SA)', style: text.labelSmall),
        ],
        if (s.lookalikes.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Can be confused with', style: text.titleSmall),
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
        Text('Learn more', style: text.titleSmall),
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
          Text(
            '${s.gbifOccurrences} recorded observations worldwide (GBIF)',
            style: text.bodySmall,
          ),
        ],
        const Disclaimer(),
      ],
    );
  }
}
