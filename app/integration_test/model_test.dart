// On-device check of the bundled models: flutter test integration_test -d <device>
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mantargozlem/ml/classifier.dart';
import 'package:mantargozlem/ml/explain.dart';
import 'package:mantargozlem/ml/model_meta.dart';
import 'package:mantargozlem/ml/prediction.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

Float32List _gray(int n) => Float32List(n)..fillRange(0, n, 0.5);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('interpreters run the bundled backbone and head directly', (tester) async {
    final meta = await ModelMeta.load(metaAsset);
    final backbone = await Interpreter.fromAsset(
      backboneAsset,
      options: InterpreterOptions()..threads = 4,
    );
    final head = await Interpreter.fromAsset(headAsset);
    final inShape = backbone.getInputTensor(0).shape;
    final fmapShape = backbone.getOutputTensor(0).shape;
    expect(fmapShape, [1, meta.featureSize, meta.featureSize, meta.featureChannels]);
    final input = _gray(inShape.reduce((a, b) => a * b));
    final fmap = Float32List(fmapShape.reduce((a, b) => a * b));
    final sw = Stopwatch()..start();
    backbone.run(input.buffer.asUint8List(), fmap.buffer);
    final first = sw.elapsedMilliseconds;
    sw.reset();
    for (var i = 0; i < 10; i++) {
      backbone.run(input.buffer.asUint8List(), fmap.buffer);
    }
    final backboneMs = sw.elapsedMilliseconds / 10;

    final output = Float32List(head.getOutputTensor(0).shape.reduce((a, b) => a * b));
    final pooled = meanPool(fmap, meta.featureChannels);
    sw.reset();
    for (var i = 0; i < 10; i++) {
      head.run(pooled.buffer.asUint8List(), output.buffer);
    }
    final headMs = sw.elapsedMilliseconds / 10;
    expect(output.length, meta.numClasses + 1 + meta.traits.length);
    final sum = combineViews([output], meta).probs.fold<double>(0, (a, b) => a + b);
    // ignore: avoid_print
    print(
      'direct: in $inShape fmap $fmapShape sum=$sum first=$first ms, '
      'backbone=$backboneMs ms, head=$headMs ms',
    );
    expect(sum, closeTo(1.0, 1e-3));
    backbone.close();
    head.close();
  });

  testWidgets('Classifier (isolate): calibrated probabilities and the heatmap', (tester) async {
    final classifier = await Classifier.load();
    expect(classifier, isNotNull, reason: 'model assets missing');
    if (classifier!.meta.monthPriorFile != null) {
      expect(classifier.monthPrior(10)?.length, classifier.meta.numClasses);
      expect(classifier.monthPrior(null), isNull);
    }
    final input = _gray(3 * classifier.meta.inputSize * classifier.meta.inputSize);
    await classifier.predict(input); // warm-up
    final sw = Stopwatch()..start();
    const runs = 10;
    late ({Float32List output, Float32List features}) r;
    for (var i = 0; i < runs; i++) {
      r = await classifier.predict(input);
    }
    sw.stop();
    final sum = combineViews([r.output], classifier.meta).probs.fold<double>(0, (a, b) => a + b);
    expect(sum, closeTo(1.0, 1e-3));

    final explain = Stopwatch()..start();
    final maps = await occlusionMaps(classifier, r.features, [0, 1]);
    explain.stop();
    expect(maps.size, classifier.meta.featureSize);
    expect(maps.drops[0]!.length, maps.size * maps.size);
    // ignore: avoid_print
    print(
      'isolate: sum=$sum mean latency=${sw.elapsedMilliseconds / runs} ms per view '
      '(${classifier.meta.views.length} views per photo), heatmap ${explain.elapsedMilliseconds} ms',
    );
    classifier.close();
  });
}
