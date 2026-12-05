import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../data/species.dart';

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
            edibility.label,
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
                const Text(
                  'Possibly poisonous',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  'This mushroom may be one of: ${names.join(', ')}. Do not eat it.',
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

class Disclaimer extends StatelessWidget {
  const Disclaimer({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(
      'Never eat a wild mushroom based on this app. Identification from photos is '
      'unreliable and many deadly species look like edible ones. Ask a local expert.',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic),
    ),
  );
}
