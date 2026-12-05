import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../ml/assessment.dart';
import '../../widgets/safety.dart';
import 'identify_controller.dart';

/// Result screen. Order matters: toxic warning first, then quality issues, the verdict and the
/// possible species, and the disclaimer last. There is never a "safe to eat" state.
class ResultView extends StatelessWidget {
  const ResultView({super.key, required this.result});
  final IdentifyDone result;

  @override
  Widget build(BuildContext context) {
    final a = result.assessment;
    final q = result.quality;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (a != null && a.showToxicWarning)
          ToxicWarning(names: [for (final c in a.toxicCandidates) c.species.scientificName]),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(result.photo, height: 260, fit: BoxFit.cover, cacheWidth: 800),
        ),
        if (!q.isOk) ...[
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.blur_on),
              title: Text(
                q.isBlurry
                    ? 'The photo looks blurry'
                    : q.isTooDark
                    ? 'The photo is too dark'
                    : 'The photo is overexposed',
              ),
              subtitle: const Text('Results may be unreliable - try another photo.'),
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (a == null)
          const Text('No identification model is installed in this build yet.')
        else ...[
          _VerdictHeader(a),
          const SizedBox(height: 8),
          for (final c in a.candidates) _CandidateTile(c),
        ],
        const Disclaimer(),
      ],
    );
  }
}

class _VerdictHeader extends StatelessWidget {
  const _VerdictHeader(this.a);
  final Assessment a;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final genusPct = '${(a.genusProbability * 100).round()}%';
    final (title, subtitle) = switch (a.verdict) {
      Verdict.single => ('Most likely species', 'Other species remain possible.'),
      Verdict.possible => (
        'Possible species (${a.candidates.length})',
        'The true species is in this list about ${(a.coverage * 100).round()}% of the time.',
      ),
      Verdict.genusOnly => (
        'Probably a ${a.genus} species',
        'The model is unsure about the species ($genusPct confidence for the genus).',
      ),
      Verdict.unknown => (
        'Not sure',
        'This may not be a mushroom, or the species is not in the model. '
            'Closest matches are shown below.',
      ),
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

class _CandidateTile extends StatelessWidget {
  const _CandidateTile(this.c);
  final Candidate c;

  @override
  Widget build(BuildContext context) {
    final s = c.species;
    final names = s.commonNames(turkish: useTurkish(context));
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.go('/species/${s.classIdx}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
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
                  Text('${(c.probability * 100).toStringAsFixed(c.probability < 0.1 ? 1 : 0)}%'),
                ],
              ),
              if (names.isNotEmpty) Text(names.first),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: c.probability),
              const SizedBox(height: 8),
              EdibilityBadge(s.edibility),
              if (s.edibilityNote != null) ...[
                const SizedBox(height: 6),
                CautionNote(s.edibilityNote!),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
