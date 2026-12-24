import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/locale.dart';
import '../../app/theme.dart';
import '../../data/species.dart';
import '../../ml/assessment.dart';
import '../../ml/classifier.dart';
import '../../ml/model_meta.dart';
import '../../ml/traits.dart';
import '../../widgets/safety.dart';
import '../../widgets/species_photo.dart';
import 'identify_controller.dart';

/// Result screen. Order matters: toxic warning first (red, then the orange caution), then
/// quality issues, the verdict, the top
/// match with the way to its explanation, the other possible species, and the disclaimer last.
/// There is never a "safe to eat" state.
class ResultView extends ConsumerWidget {
  const ResultView({super.key, required this.result, required this.onAddPhoto});
  final IdentifyDone result;

  /// Picks another photo of the same mushroom (IdentifyController.addPhoto).
  final void Function(ImageSource source) onAddPhoto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final a = result.assessment;
    final q = result.quality;
    final meta = ref.watch(classifierProvider).value?.meta;
    final toxicNames = [
      for (final c in a?.toxicCandidates ?? <Candidate>[]) c.species.scientificName,
    ];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (a != null && a.showToxicWarning && a.verdict != Verdict.notMushroom)
          ToxicWarning(names: toxicNames),
        if (a != null && a.showCaution && a.verdict != Verdict.notMushroom)
          CautionWarning(cautions: a.cautions),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(result.photo, height: 240, fit: BoxFit.cover, cacheWidth: 800),
        ),
        if (result.photos.length > 1) _PhotoStrip(result.photos),
        if (result.addFailed) ...[
          const SizedBox(height: 8),
          Text(l.addPhotoFailed, style: Theme.of(context).textTheme.bodySmall),
        ],
        if (result.canAddPhoto) _AddPhotoCard(count: result.photos.length, onAdd: onAddPhoto),
        if (!q.isOk) ...[
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.blur_on),
              title: Text(
                q.isBlurry
                    ? l.qualityBlurry
                    : q.isTooDark
                    ? l.qualityDark
                    : l.qualityBright,
              ),
              subtitle: Text(l.qualityHint),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (a == null)
          Text(l.noModel)
        else if (a.verdict == Verdict.notMushroom) ...[
          _VerdictHeader(a),
          // Hidden, not removed: the gate can be wrong about an unusual mushroom photo.
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(l.showClosestAnyway),
            children: [
              if (a.showToxicWarning) ToxicWarning(names: toxicNames),
              if (a.showCaution) CautionWarning(cautions: a.cautions),
              for (final c in a.candidates) _CandidateTile(c, meta: meta, photoTraits: a.traits),
              const _WhyButton(),
            ],
          ),
        ] else if (a.verdict == Verdict.single || a.verdict == Verdict.possible) ...[
          _VerdictHeader(a),
          const SizedBox(height: 8),
          _TopCandidate(a.candidates.first, meta: meta, photoTraits: a.traits),
          const SizedBox(height: 8),
          const _WhyButton(),
          if (a.candidates.length > 1) ...[
            const SizedBox(height: 16),
            Text(l.otherPossibilities, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            for (final c in a.candidates.skip(1))
              _CandidateTile(c, meta: meta, photoTraits: a.traits),
          ],
        ] else ...[
          // Genus-only or unsure: no species is singled out.
          _VerdictHeader(a),
          const SizedBox(height: 8),
          const _WhyButton(),
          const SizedBox(height: 16),
          Text(l.closestMatches, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          for (final c in a.candidates) _CandidateTile(c, meta: meta, photoTraits: a.traits),
        ],
        const Disclaimer(),
      ],
    );
  }
}

/// Thumbnails of all photos combined in this answer.
class _PhotoStrip extends StatelessWidget {
  const _PhotoStrip(this.photos);
  final List<Uint8List> photos;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        for (final p in photos) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.memory(p, width: 56, height: 56, fit: BoxFit.cover, cacheWidth: 160),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            context.l10n.photosCombined(photos.length),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
  );
}

/// Asks for another angle of the same mushroom: the underside and the stem tell many
/// look-alikes apart, and 2 photos are right far more often than 1.
class _AddPhotoCard extends StatelessWidget {
  const _AddPhotoCard({required this.count, required this.onAdd});
  final int count;
  final void Function(ImageSource source) onAdd;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          children: [
            const Icon(Icons.add_a_photo_outlined),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l.addPhotoTitle(count + 1, maxPhotos)),
                  Text(l.addPhotoHint, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            IconButton(
              tooltip: l.takePhoto,
              icon: const Icon(Icons.photo_camera),
              onPressed: () => onAdd(ImageSource.camera),
            ),
            IconButton(
              tooltip: l.chooseFromGallery,
              icon: const Icon(Icons.photo_library_outlined),
              onPressed: () => onAdd(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
  }
}

class _VerdictHeader extends StatelessWidget {
  const _VerdictHeader(this.a);
  final Assessment a;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final l = context.l10n;
    final genusPct = (a.genusProbability * 100).round();
    // Species percentages look low when look-alike species of one genus share the probability;
    // the genus total shows how sure the model is about the group.
    final genusLine = a.genus == a.candidates.first.species.genus && a.genusProbability >= 0.5
        ? '\n${l.genusTotal(a.genus!, genusPct)}'
        : '';
    final (title, subtitle) = switch (a.verdict) {
      Verdict.single => (l.verdictSingle, '${l.verdictSingleSub}$genusLine'),
      Verdict.possible => (
        l.verdictPossible(a.candidates.length),
        '${l.verdictPossibleSub((a.coverage * 100).round())}$genusLine',
      ),
      Verdict.genusOnly => (l.verdictGenus(a.genus!), l.verdictGenusSub(genusPct)),
      Verdict.notMushroom => (l.verdictNotMushroom, l.verdictNotMushroomSub),
      Verdict.unknown => (l.verdictUnknown, l.verdictUnknownSub),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: text.titleLarge),
        Text(subtitle, style: text.bodySmall),
      ],
    );
  }
}

String _percent(double p) => '${(p * 100).toStringAsFixed(p < 0.1 ? 1 : 0)}%';

String? _commonName(BuildContext context, Species s) {
  final turkish = useTurkish(context);
  final names = s.commonNames(turkish: turkish);
  if (names.isEmpty) return null;
  return s.namesMachineTranslated(turkish: turkish)
      ? '${names.first} (${Species.machineTranslationLabel})'
      : names.first;
}

/// "Typical look: red cap ✓ · spots · white stem ✓" (✓ = also seen in this photo).
String? _typicalLine(BuildContext context, Species s, ModelMeta? meta, List<double> photoTraits) {
  if (meta == null || meta.traits.isEmpty || s.traits.isEmpty) return null;
  final typical = typicalTraits(s, meta).take(4).toList();
  if (typical.isEmpty) return null;
  final seen = {for (final k in seenTraits(photoTraits, meta)) meta.traits[k].id};
  final turkish = useTurkish(context);
  final parts = [
    for (final t in typical)
      seen.contains(t.id)
          ? context.l10n.seenMark(t.label(turkish: turkish))
          : t.label(turkish: turkish),
  ];
  return context.l10n.typicalLook(parts.join(' · '));
}

/// The most likely species, shown bigger than the rest.
class _TopCandidate extends StatelessWidget {
  const _TopCandidate(this.c, {required this.meta, required this.photoTraits});
  final Candidate c;
  final ModelMeta? meta;
  final List<double> photoTraits;

  @override
  Widget build(BuildContext context) {
    final s = c.species;
    final text = Theme.of(context).textTheme;
    final name = _commonName(context, s);
    final note = s.note(turkish: useTurkish(context));
    final typical = _typicalLine(context, s, meta, photoTraits);
    return Card(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.go('/species/${s.classIdx}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (s.photos.isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SpeciesPhotoImage(s.photos.first, width: 88, height: 88),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            s.scientificName,
                            style: text.titleLarge?.copyWith(fontStyle: FontStyle.italic),
                          ),
                        ),
                        Text(_percent(c.probability), style: text.titleLarge),
                      ],
                    ),
                    if (name != null) Text(name, style: text.titleSmall),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: c.probability),
                    const SizedBox(height: 8),
                    EdibilityBadge(s.edibility),
                    if (typical != null) ...[
                      const SizedBox(height: 8),
                      Text(typical, style: text.bodySmall),
                    ],
                    if (note != null) ...[const SizedBox(height: 6), CautionNote(note)],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CandidateTile extends StatelessWidget {
  const _CandidateTile(this.c, {required this.meta, required this.photoTraits});
  final Candidate c;
  final ModelMeta? meta;
  final List<double> photoTraits;

  @override
  Widget build(BuildContext context) {
    final s = c.species;
    final text = Theme.of(context).textTheme;
    final name = _commonName(context, s);
    final note = s.note(turkish: useTurkish(context));
    final typical = _typicalLine(context, s, meta, photoTraits);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.go('/species/${s.classIdx}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (s.photos.isNotEmpty) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SpeciesPhotoImage(s.photos.first, width: 56, height: 56),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.scientificName,
                            style: const TextStyle(fontStyle: FontStyle.italic, fontSize: 16),
                          ),
                        ),
                        Text(_percent(c.probability)),
                      ],
                    ),
                    if (name != null) Text(name),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(value: c.probability),
                    const SizedBox(height: 8),
                    EdibilityBadge(s.edibility),
                    if (typical != null) ...[
                      const SizedBox(height: 6),
                      Text(typical, style: text.bodySmall),
                    ],
                    if (note != null) ...[const SizedBox(height: 6), CautionNote(note)],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WhyButton extends StatelessWidget {
  const _WhyButton();

  @override
  Widget build(BuildContext context) => FilledButton.tonalIcon(
    onPressed: () => context.push('/identify/why'),
    icon: const Icon(Icons.visibility_outlined),
    label: Text(context.l10n.whyButton),
  );
}
