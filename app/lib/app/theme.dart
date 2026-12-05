import 'package:flutter/material.dart';

import '../data/species.dart';

/// Whether to show Turkish species names / summaries (UI text itself is English for now).
bool useTurkish(BuildContext context) => Localizations.localeOf(context).languageCode == 'tr';

ThemeData buildTheme(Brightness brightness) => ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: const Color(0xFF5B6B3A), // moss green
    brightness: brightness,
  ),
);

/// Badge colours per edibility class. Deliberately no green "safe" colour anywhere.
({Color background, Color foreground, IconData icon}) edibilityStyle(
  Edibility e,
  ColorScheme scheme,
) => switch (e) {
  Edibility.deadly => (
    background: const Color(0xFF8B0000),
    foreground: Colors.white,
    icon: Icons.dangerous,
  ),
  Edibility.poisonous => (
    background: const Color(0xFFC62828),
    foreground: Colors.white,
    icon: Icons.warning_amber,
  ),
  Edibility.psychoactive || Edibility.caution => (
    background: const Color(0xFFEF6C00),
    foreground: Colors.white,
    icon: Icons.report_problem_outlined,
  ),
  Edibility.edible || Edibility.edibleCooked => (
    background: scheme.secondaryContainer,
    foreground: scheme.onSecondaryContainer,
    icon: Icons.restaurant_outlined,
  ),
  Edibility.inedible || Edibility.unknown => (
    background: scheme.surfaceContainerHighest,
    foreground: scheme.onSurfaceVariant,
    icon: Icons.help_outline,
  ),
};
