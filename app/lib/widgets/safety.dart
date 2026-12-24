import 'package:material_ui/material_ui.dart';

import '../app/locale.dart';
import '../app/theme.dart';
import '../data/species.dart';
import '../ml/assessment.dart';

/// Coloured edibility label. Deliberately never green: nothing is shown as "safe".
class EdibilityBadge extends StatelessWidget {
  const EdibilityBadge(this.edibility, {super.key});
  final Edibility edibility;

  @override
  Widget build(BuildContext context) {
    final style = edibilityStyle(edibility, Theme.of(context).colorScheme);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: style.background, borderRadius: BorderRadius.circular(12)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(style.icon, size: 14, color: style.foreground),
          const SizedBox(width: 4),
          Text(
            // Unknown is not "probably fine": say so on the badge itself.
            edibility == Edibility.unknown
                ? context.l10n.edibilityUnknownBadge
                : edibilityLabel(context.l10n, edibility),
            style: TextStyle(color: style.foreground, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Red banner shown first whenever any possible species is poisonous or deadly.
class ToxicWarning extends StatelessWidget {
  const ToxicWarning({super.key, required this.names});
  final List<String> names;

  @override
  Widget build(BuildContext context) => Card(
    color: const Color(0xFF8B0000),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.dangerous, color: Colors.white, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.toxicTitle,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  context.l10n.toxicBody(names.join(', ')),
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Orange banner after the red one: a possible species is in a genus with deadly species, or is
/// easily confused with a toxic species (Assessment.cautions).
class CautionWarning extends StatelessWidget {
  const CautionWarning({super.key, required this.cautions});
  final List<Caution> cautions;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Card(
      color: const Color(0xFFEF6C00),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.report_problem, color: Colors.white, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l.cautionTitle,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  for (final c in cautions) ...[
                    const SizedBox(height: 4),
                    Text(
                      c.genus != null
                          ? l.cautionGenus(c.genus!)
                          : l.cautionLookalike(c.species!, c.lookalike!),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A caution note from the knowledge base (manual review), shown with a warning icon.
class CautionNote extends StatelessWidget {
  const CautionNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Icon(Icons.report_problem_outlined, size: 18, color: Color(0xFFEF6C00)),
      const SizedBox(width: 6),
      Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
    ],
  );
}

/// The fixed "never eat a mushroom based on this app" text, on every result.
class Disclaimer extends StatelessWidget {
  const Disclaimer({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(
      context.l10n.disclaimer,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic),
    ),
  );
}
