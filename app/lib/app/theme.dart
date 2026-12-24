import 'package:material_ui/material_ui.dart';

import '../data/species.dart';
import '../l10n/app_localizations.dart';

/// Whether the UI language is Turkish (also picks Turkish species names, notes and summaries).
bool useTurkish(BuildContext context) => Localizations.localeOf(context).languageCode == 'tr';

/// Localised name of an edibility class (filter chips, badges).
String edibilityLabel(AppLocalizations l, Edibility e) => switch (e) {
  Edibility.deadly => l.edibilityDeadly,
  Edibility.poisonous => l.edibilityPoisonous,
  Edibility.psychoactive => l.edibilityPsychoactive,
  Edibility.caution => l.edibilityCaution,
  Edibility.inedible => l.edibilityInedible,
  Edibility.edibleCooked => l.edibilityEdibleCooked,
  Edibility.edible => l.edibilityEdible,
  Edibility.unknown => l.edibilityUnknown,
};

/// Material 3 theme from the moss-green seed colour, for light and dark mode.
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
  // Light orange: not a known danger, but nothing says it's safe either.
  Edibility.unknown => (
    background: const Color(0xFFFFE0B2),
    foreground: const Color(0xFF8A3B00),
    icon: Icons.help_outline,
  ),
  Edibility.inedible => (
    background: scheme.surfaceContainerHighest,
    foreground: scheme.onSurfaceVariant,
    icon: Icons.help_outline,
  ),
};
