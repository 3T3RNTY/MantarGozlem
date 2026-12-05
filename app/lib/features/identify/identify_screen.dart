import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../ml/classifier.dart';
import 'identify_controller.dart';
import 'picker_files.dart';
import 'result_view.dart';

class IdentifyScreen extends ConsumerWidget {
  const IdentifyScreen({super.key});

  Future<void> _pick(WidgetRef ref, ImageSource source) async {
    final file = await ImagePicker().pickImage(source: source, maxWidth: 2048);
    if (file == null) return;
    final bytes = await readAndDiscard(file);
    await ref.read(identifyProvider.notifier).identify(bytes);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(identifyProvider);
    final hasModel = ref.watch(classifierProvider).value != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Identify'),
        actions: [
          if (state is! IdentifyIdle)
            IconButton(
              tooltip: 'New photo',
              icon: const Icon(Icons.refresh),
              onPressed: ref.read(identifyProvider.notifier).reset,
            ),
        ],
      ),
      body: switch (state) {
        IdentifyIdle() => _Start(
          hasModel: hasModel,
          onCamera: () => _pick(ref, ImageSource.camera),
          onGallery: () => _pick(ref, ImageSource.gallery),
        ),
        IdentifyBusy(:final photo) => Column(
          children: [
            Expanded(child: Image.memory(photo, fit: BoxFit.contain, cacheWidth: 800)),
            const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
          ],
        ),
        IdentifyFailed(:final message) => Center(
          child: Padding(padding: const EdgeInsets.all(24), child: Text(message)),
        ),
        IdentifyDone() => ResultView(result: state),
      },
    );
  }
}

class _Start extends StatelessWidget {
  const _Start({required this.hasModel, required this.onCamera, required this.onGallery});
  final bool hasModel;
  final VoidCallback onCamera;
  final VoidCallback onGallery;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.forest_outlined, size: 72),
        const SizedBox(height: 12),
        Text('Photograph a mushroom', style: text.headlineSmall, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(
          'Fill the frame with the mushroom, in focus and in daylight. Show the cap and, '
          'if possible, the gills and stem. Everything runs on your phone - no internet needed.',
          textAlign: TextAlign.center,
          style: text.bodyMedium,
        ),
        if (!hasModel) ...[
          const SizedBox(height: 16),
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'No identification model is installed in this build yet. '
                'Photos are only checked for sharpness and exposure.',
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: onCamera,
          icon: const Icon(Icons.photo_camera),
          label: const Text('Take photo'),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onGallery,
          icon: const Icon(Icons.photo_library_outlined),
          label: const Text('Choose from gallery'),
        ),
      ],
    );
  }
}
