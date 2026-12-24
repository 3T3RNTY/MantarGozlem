import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/locale.dart';
import '../../app/theme.dart';
import '../../data/species.dart';
import '../../ml/assessment.dart';
import '../../ml/classifier.dart';
import '../../ml/explain.dart';
import '../../ml/image_ops.dart';
import '../../ml/model_meta.dart';
import '../../ml/traits.dart';
import 'identify_controller.dart';

/// "Why this result?": where the model looked (occlusion heatmap), which visual traits it reads
/// from the photo, how the candidates differ, and the steps that produced the answer.
class ExplainScreen extends ConsumerWidget {
  const ExplainScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(identifyProvider);
    final classifier = ref.watch(classifierProvider).value;
    final l = context.l10n;
    final text = Theme.of(context).textTheme;
    if (state is! IdentifyDone || state.assessment == null || classifier == null) {
      return Scaffold(appBar: AppBar(title: Text(l.whyTitle)));
    }
    final a = state.assessment!;
    final meta = classifier.meta;
    final candidates = a.candidates.take(4).toList();
    return Scaffold(
      appBar: AppBar(title: Text(l.whyTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(l.whereLooked, style: text.titleMedium),
          const SizedBox(height: 8),
          if (state.features == null || meta.featureChannels == 0)
            Text(l.heatmapUnavailable)
          else
            _Heatmap(
              classifier: classifier,
              photo: state.photo,
              aspect: state.photoAspect,
              features: state.features!,
              candidates: candidates,
            ),
          if (meta.traits.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(l.seenInPhoto, style: text.titleMedium),
            Text(l.seenInPhotoHint, style: text.bodySmall),
            const SizedBox(height: 8),
            _SeenTraits(a, meta),
            const SizedBox(height: 24),
            Text(l.compareTitle, style: text.titleMedium),
            Text(l.compareHint, style: text.bodySmall),
            const SizedBox(height: 8),
            _Comparison(a, meta, [for (final c in candidates) c.species]),
          ],
          const SizedBox(height: 24),
          Text(l.pipelineTitle, style: text.titleMedium),
          const SizedBox(height: 4),
          _Pipeline(state, meta),
        ],
      ),
    );
  }
}

/// "A. muscaria" for narrow table headers and chips.
String _short(Species s) {
  final parts = s.scientificName.split(' ');
  return parts.length < 2 ? s.scientificName : '${parts.first[0]}. ${parts.skip(1).join(' ')}';
}

class _Heatmap extends StatefulWidget {
  const _Heatmap({
    required this.classifier,
    required this.photo,
    required this.aspect,
    required this.features,
    required this.candidates,
  });

  final Classifier classifier;
  final Uint8List photo;
  final double aspect;
  final Float32List features;
  final List<Candidate> candidates;

  @override
  State<_Heatmap> createState() => _HeatmapState();
}

class _HeatmapState extends State<_Heatmap> {
  late final Future<OcclusionMaps> _maps = occlusionMaps(widget.classifier, widget.features, [
    for (final c in widget.candidates) c.species.classIdx,
  ]);
  int _selected = 0;
  int? _versus;
  ui.Image? _overlay;
  (int, int?)? _overlayFor;

  static const _forColour = Color(0xFFFF6D00); // orange: speaks for the selected species
  static const _againstColour = Color(0xFF2979FF); // blue: speaks for the compared one

  /// Renders the cell grid as a tiny RGBA image; drawn stretched over the photo with bilinear
  /// filtering, which smooths it into a heatmap.
  Future<void> _render(OcclusionMaps maps) async {
    final key = (_selected, _versus);
    if (_overlayFor == key) return;
    _overlayFor = key;
    final a = widget.candidates[_selected].species.classIdx;
    final values = _versus == null
        ? maps.drops[a]!
        : maps.contrast(a, widget.candidates[_versus!].species.classIdx);
    var scale = 1e-9;
    for (final v in values) {
      final m = _versus == null ? v : v.abs();
      if (m > scale) scale = m;
    }
    final pixels = Uint8List(values.length * 4);
    for (var i = 0; i < values.length; i++) {
      final v = values[i] / scale;
      final colour = v >= 0 ? _forColour : _againstColour;
      final strength = (_versus == null ? v : v.abs()).clamp(0.0, 1.0);
      pixels
        ..[i * 4] = (colour.r * 255).round()
        ..[i * 4 + 1] = (colour.g * 255).round()
        ..[i * 4 + 2] = (colour.b * 255).round()
        ..[i * 4 + 3] = (strength * 170).round();
    }
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(pixels, maps.size, maps.size, ui.PixelFormat.rgba8888, done.complete);
    final image = await done.future;
    if (!mounted || _overlayFor != key) return image.dispose();
    setState(() {
      _overlay?.dispose();
      _overlay = image;
    });
  }

  @override
  void dispose() {
    _overlay?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final text = Theme.of(context).textTheme;
    final names = [for (final c in widget.candidates) _short(c.species)];
    return FutureBuilder<OcclusionMaps>(
      future: _maps,
      builder: (context, snap) {
        if (snap.hasError) return Text('${snap.error}');
        if (!snap.hasData) {
          return Row(
            children: [
              const SizedBox.square(dimension: 20, child: CircularProgressIndicator()),
              const SizedBox(width: 12),
              Text(l.whyComputing),
            ],
          );
        }
        _render(snap.data!);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: AspectRatio(
                aspectRatio: widget.aspect,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.memory(widget.photo, fit: BoxFit.fill, cacheWidth: 800),
                    // The 'full' view squashes the whole photo into the model's square input,
                    // so the grid maps onto the photo by stretching it the same way back.
                    if (_overlay != null)
                      RawImage(
                        image: _overlay,
                        fit: BoxFit.fill,
                        filterQuality: FilterQuality.medium,
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (var i = 0; i < names.length; i++)
                  ChoiceChip(
                    label: Text(names[i], style: const TextStyle(fontStyle: FontStyle.italic)),
                    selected: _selected == i,
                    onSelected: (_) => setState(() {
                      _selected = i;
                      if (_versus == i) _versus = null;
                    }),
                  ),
              ],
            ),
            if (names.length > 1) ...[
              const SizedBox(height: 8),
              Text(l.compareWith, style: text.labelLarge),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  ChoiceChip(
                    label: Text(l.compareNone),
                    selected: _versus == null,
                    onSelected: (_) => setState(() => _versus = null),
                  ),
                  for (var i = 0; i < names.length; i++)
                    if (i != _selected)
                      ChoiceChip(
                        label: Text(names[i], style: const TextStyle(fontStyle: FontStyle.italic)),
                        selected: _versus == i,
                        onSelected: (_) => setState(() => _versus = i),
                      ),
                ],
              ),
            ],
            const SizedBox(height: 6),
            Text(
              _versus == null
                  ? l.whereLookedHint(names[_selected])
                  : l.contrastHint(names[_selected], names[_versus!]),
              style: text.bodySmall,
            ),
          ],
        );
      },
    );
  }
}

class _SeenTraits extends StatelessWidget {
  const _SeenTraits(this.a, this.meta);
  final Assessment a;
  final ModelMeta meta;

  @override
  Widget build(BuildContext context) {
    final seen = seenTraits(a.traits, meta);
    if (seen.isEmpty) return Text(context.l10n.noTraitsSeen);
    final turkish = useTurkish(context);
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        for (final k in seen)
          Chip(
            avatar: const Icon(Icons.check, size: 16),
            label: Text(meta.traits[k].label(turkish: turkish)),
          ),
      ],
    );
  }
}

/// Traits x (your photo + candidates) table of the traits that tell the candidates apart.
class _Comparison extends StatelessWidget {
  const _Comparison(this.a, this.meta, this.species);
  final Assessment a;
  final ModelMeta meta;
  final List<Species> species;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final turkish = useTurkish(context);
    final seen = {for (final k in seenTraits(a.traits, meta)) meta.traits[k].id};
    final rows = species.length == 1
        ? {
            ...typicalTraits(species.single, meta),
            for (final t in meta.traits)
              if (seen.contains(t.id)) t,
          }.toList()
        : distinguishingTraits(species, meta, seen);
    if (rows.isEmpty) return Text(l.noDifferences);

    final small = Theme.of(context).textTheme.bodySmall;
    Widget cell(String s, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Text(s, textAlign: TextAlign.center, style: style),
    );
    String mark(TraitLevel level) => switch (level) {
      TraitLevel.typical => '●',
      TraitLevel.sometimes => '◐',
      TraitLevel.rare => '○',
    };
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(
          horizontalInside: BorderSide(color: Theme.of(context).dividerColor, width: 0.5),
        ),
        children: [
          TableRow(
            children: [
              const SizedBox(),
              cell(l.yourPhoto, style: small),
              for (final s in species)
                cell(_short(s), style: small?.copyWith(fontStyle: FontStyle.italic)),
            ],
          ),
          for (final t in rows)
            TableRow(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(t.label(turkish: turkish)),
                ),
                cell(
                  !t.photo
                      ? '–'
                      : seen.contains(t.id)
                      ? '✓'
                      : '',
                ),
                for (final s in species) cell(mark(traitLevel(s, t))),
              ],
            ),
        ],
      ),
    );
  }
}

class _Pipeline extends StatelessWidget {
  const _Pipeline(this.result, this.meta);
  final IdentifyDone result;
  final ModelMeta meta;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final a = result.assessment!;
    final q = result.quality;
    final gate = a.gateLogit, threshold = meta.gateThreshold;
    final steps = [
      l.pipelineQuality(
        q.sharpness.round(),
        ImageQuality.minSharpness.round(),
        q.brightness.round(),
      ),
      if (result.photos.length > 1) l.pipelinePhotos(result.photos.length),
      l.pipelineViews(meta.views.length, meta.inputSize, meta.featureSize),
      l.pipelineHead(meta.numClasses),
      if (result.month != null && meta.monthPriorFile != null)
        l.pipelineMonth(
          DateFormat.MMMM(Localizations.localeOf(context).toString())
              .format(DateTime(2000, result.month!)),
        ),
      if (gate != null && threshold != null)
        gate >= threshold
            ? l.pipelineGatePass(gate.toStringAsFixed(2), threshold.toStringAsFixed(2))
            : l.pipelineGateFail(gate.toStringAsFixed(2), threshold.toStringAsFixed(2)),
      l.pipelineSet((a.coverage * 100).round(), a.candidates.length),
      l.pipelineSafety,
    ];
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(radius: 12, child: Text('${i + 1}')),
            title: Text(steps[i]),
          ),
      ],
    );
  }
}
