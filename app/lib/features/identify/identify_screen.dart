import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/locale.dart';
import '../../ml/classifier.dart';
import 'identify_controller.dart';
import 'picker_files.dart';
import 'result_view.dart';

/// Identify tab: start screen (camera / gallery), progress, then the result (ResultView).
class IdentifyScreen extends ConsumerWidget {
  const IdentifyScreen({super.key});

  Future<void> _pick(WidgetRef ref, ImageSource source, {bool add = false}) async {
    final file = await ImagePicker().pickImage(source: source, maxWidth: 2048);
    if (file == null) return;
    final bytes = await readAndDiscard(file);
    final controller = ref.read(identifyProvider.notifier);
    final fromCamera = source == ImageSource.camera;
    await (add
        ? controller.addPhoto(bytes, fromCamera: fromCamera)
        : controller.identify(bytes, fromCamera: fromCamera));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(identifyProvider);
    final hasModel = ref.watch(classifierProvider).value != null;
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.identifyTitle),
        actions: [
          const _LanguageMenu(),
          if (state is! IdentifyIdle)
            IconButton(
              tooltip: l.newPhoto,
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
        IdentifyFailed(:final error) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(error == null ? l.errorUnreadable : l.errorFailed(error)),
          ),
        ),
        IdentifyDone() => ResultView(
          result: state,
          onAddPhoto: (source) => _pick(ref, source, add: true),
        ),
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
    final l = context.l10n;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Icon(Icons.forest_outlined, size: 72),
        const SizedBox(height: 12),
        Text(l.startHeadline, style: text.headlineSmall, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(l.startHint, textAlign: TextAlign.center, style: text.bodyMedium),
        if (!hasModel) ...[
          const SizedBox(height: 16),
          Card(
            child: Padding(padding: const EdgeInsets.all(12), child: Text(l.noModelStart)),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: onCamera,
          icon: const Icon(Icons.photo_camera),
          label: Text(l.takePhoto),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: onGallery,
          icon: const Icon(Icons.photo_library_outlined),
          label: Text(l.chooseFromGallery),
        ),
      ],
    );
  }
}

/// Quick language switch (the same setting as in About).
class _LanguageMenu extends ConsumerWidget {
  const _LanguageMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(localeProvider)?.languageCode ?? '';
    return PopupMenuButton<String>(
      tooltip: context.l10n.language,
      icon: const Icon(Icons.translate),
      initialValue: current,
      onSelected: (code) =>
          ref.read(localeProvider.notifier).set(code.isEmpty ? null : Locale(code)),
      itemBuilder: (context) => [
        PopupMenuItem(value: '', child: Text(context.l10n.languageSystem)),
        const PopupMenuItem(value: 'en', child: Text('English')),
        const PopupMenuItem(value: 'tr', child: Text('Türkçe')),
      ],
    );
  }
}
