import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/locale.dart';
import '../../ml/classifier.dart';
import '../../widgets/safety.dart';

/// Language setting, disclaimer, how the model works, model facts and data credits.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final l = context.l10n;
    final meta = ref.watch(classifierProvider).value?.meta;
    return Scaffold(
      appBar: AppBar(title: Text(l.aboutTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l.language, style: text.titleMedium),
          const SizedBox(height: 8),
          const LanguageSelector(),
          const SizedBox(height: 24),
          Text('MantarGozlem', style: text.headlineSmall),
          Text(l.aboutTagline),
          const Disclaimer(),
          Text(l.howItWorks, style: text.titleMedium),
          const SizedBox(height: 4),
          Text(
            meta == null
                ? l.noModel
                : l.howItWorksBody(meta.numClasses, ((1 - meta.alpha) * 100).round()),
          ),
          const SizedBox(height: 16),
          Text(l.dataCredits, style: text.titleMedium),
          const SizedBox(height: 4),
          Text(l.creditsBody),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => showLicensePage(context: context, applicationName: 'MantarGozlem'),
            child: Text(l.openSourceLicences),
          ),
        ],
      ),
    );
  }
}

/// System / English / Türkçe. Language names stay in their own language so they can be found
/// whatever the current UI language is.
class LanguageSelector extends ConsumerWidget {
  const LanguageSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(localeProvider)?.languageCode;
    return SegmentedButton<String>(
      segments: [
        ButtonSegment(value: '', label: Text(context.l10n.languageSystem)),
        const ButtonSegment(value: 'en', label: Text('English')),
        const ButtonSegment(value: 'tr', label: Text('Türkçe')),
      ],
      selected: {current ?? ''},
      onSelectionChanged: (s) =>
          ref.read(localeProvider.notifier).set(s.first.isEmpty ? null : Locale(s.first)),
    );
  }
}
