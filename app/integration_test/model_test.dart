// On-device check of the bundled model: flutter test integration_test -d <device>
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mantargozlem/ml/classifier.dart';
import 'package:mantargozlem/ml/model_meta.dart';
import 'package:mantargozlem/ml/prediction.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

Float32List _gray(int n) => Float32List(n)..fillRange(0, n, 0.5);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('interpreter runs the bundled model directly', (tester) async {
    final interpreter = await Interpreter.fromAsset(
      modelAsset,
      options: InterpreterOptions()..threads = 4,
    );
    final inShape = interpreter.getInputTensor(0).shape;
    final outShape = interpreter.getOutputTensor(0).shape;
    final input = _gray(inShape.reduce((a, b) => a * b));
    final output = Float32List(outShape.reduce((a, b) => a * b));
    final sw = Stopwatch()..start();
    interpreter.run(input.buffer.asUint8List(), output.buffer);
    final first = sw.elapsedMilliseconds;
    sw.reset();
    for (var i = 0; i < 10; i++) {
      interpreter.run(input.buffer.asUint8List(), output.buffer);
    }
    final meta = await ModelMeta.load(metaAsset);
    expect(output.length, meta.numClasses + (meta.output == 'logits_gate' ? 1 : 0));
    final sum = combineViews([output], meta).probs.fold<double>(0, (a, b) => a + b);
    // ignore: avoid_print
    print(
      'direct: in $inShape out $outShape sum=$sum first=$first ms, '
      'mean=${sw.elapsedMilliseconds / 10} ms',
    );
    expect(sum, closeTo(1.0, 1e-3));
    interpreter.close();
  });

  testWidgets('Classifier (isolate) output gives calibrated probabilities', (tester) async {
    final classifier = await Classifier.load();
    expect(classifier, isNotNull, reason: 'model asset missing');
    final input = _gray(3 * classifier!.meta.inputSize * classifier.meta.inputSize);
    await classifier.predict(input); // warm-up
    final sw = Stopwatch()..start();
    const runs = 10;
    late Float32List output;
    for (var i = 0; i < runs; i++) {
      output = await classifier.predict(input);
    }
    sw.stop();
    final sum = combineViews([output], classifier.meta).probs.fold<double>(0, (a, b) => a + b);
    // ignore: avoid_print
    print(
      'isolate: sum=$sum mean latency=${sw.elapsedMilliseconds / runs} ms per view '
      '(${classifier.meta.views.length} views per photo)',
    );
    expect(sum, closeTo(1.0, 1e-3));
    classifier.close();
  });
}
