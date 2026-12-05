import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ml/classifier.dart';
import '../../widgets/safety.dart';

class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final meta = ref.watch(classifierProvider).value?.meta;
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('MantarGozlem', style: text.headlineSmall),
          const Text('Offline mushroom identification - a computer-vision course project.'),
          const Disclaimer(),
          Text('How it works', style: text.titleMedium),
          const SizedBox(height: 4),
          Text(
            meta == null
                ? 'No identification model is installed in this build.'
                : 'A MobileNetV4 network, distilled from a BioCLIP 2 foundation model, recognises '
                      '${meta.numClasses} species. Instead of a single answer it shows a calibrated '
                      'list of possible species that contains the true one about '
                      '${((1 - meta.alpha) * 100).round()}% of the time. If any of them is poisonous, '
                      'a warning is shown first.',
          ),
          const SizedBox(height: 16),
          Text('Data & credits', style: text.titleMedium),
          const SizedBox(height: 4),
          const Text(
            '• Training images: FungiTastic / Danish Fungi (CC BY-SA), iNaturalist 2021 '
            '(per-image Creative Commons licences)\n'
            '• Foundation model: BioCLIP 2 (Imageomics)\n'
            '• Taxonomy, common names, observation counts: GBIF.org\n'
            '• Edibility, names, lookalikes: Wikidata (CC0), FungiTastic, manual review\n'
            '• Descriptions: Wikipedia (CC BY-SA 4.0)\n'
            'Non-commercial use only.',
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => showLicensePage(context: context, applicationName: 'MantarGozlem'),
            child: const Text('Open-source licences'),
          ),
        ],
      ),
    );
  }
}
