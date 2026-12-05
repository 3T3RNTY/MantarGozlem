import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import 'model_meta.dart';

const modelAsset = 'assets/models/mantar.tflite';
const metaAsset = 'assets/models/model_meta.json';

/// On-device species classifier (LiteRT). The exported model already includes normalisation,
/// the class prior and temperature scaling; it outputs calibrated probabilities or calibrated
/// logits + a mushroom-gate logit, depending on ModelMeta.output.
///
/// Inference runs on a long-lived worker isolate so the UI never blocks. (tflite_flutter's
/// IsolateInterpreter re-allocates tensors on every call, which made each run ~3x slower.)
class Classifier {
  Classifier._(this._interpreter, this._worker, this._requests, this._responses, this.meta);

  final Interpreter _interpreter;
  final Isolate _worker;
  final SendPort _requests;
  final StreamIterator<dynamic> _responses;
  final ModelMeta meta;
  Future<void> _queue = Future.value();

  /// Null when no model is bundled yet (the rest of the app still works).
  static Future<Classifier?> load() async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final assets = manifest.listAssets();
    if (!assets.contains(modelAsset) || !assets.contains(metaAsset)) return null;
    final meta = await ModelMeta.load(metaAsset);
    final interpreter = await Interpreter.fromAsset(
      modelAsset,
      options: InterpreterOptions()..threads = 4,
    );
    interpreter.allocateTensors(); // once; the worker reuses the allocation

    final fromWorker = ReceivePort();
    final worker = await Isolate.spawn(_workerMain, (interpreter.address, fromWorker.sendPort));
    final responses = StreamIterator<dynamic>(fromWorker);
    await responses.moveNext();
    return Classifier._(interpreter, worker, responses.current as SendPort, responses, meta);
  }

  /// Raw model output for one preprocessed view (see image_ops.toModelInputs and
  /// prediction.combineViews).
  Future<Float32List> predict(Float32List input) {
    final result = _queue.then((_) async {
      _requests.send(TransferableTypedData.fromList([input]));
      await _responses.moveNext();
      final reply = _responses.current;
      if (reply is String) throw StateError('Inference failed: $reply');
      return (reply as TransferableTypedData).materialize().asFloat32List();
    });
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  void close() {
    _worker.kill();
    _responses.cancel();
    _interpreter.close();
  }

  static void _workerMain((int, SendPort) args) {
    final (address, replies) = args;
    final interpreter = Interpreter.fromAddress(address, allocated: true);
    final input = interpreter.getInputTensor(0);
    final output = interpreter.getOutputTensor(0);
    final requests = ReceivePort();
    replies.send(requests.sendPort);
    requests.listen((message) {
      try {
        input.setTo((message as TransferableTypedData).materialize().asUint8List());
        interpreter.invoke();
        replies.send(TransferableTypedData.fromList([output.data]));
      } catch (e) {
        replies.send('$e'); // report instead of dying silently
      }
    });
  }
}

final classifierProvider = FutureProvider<Classifier?>((ref) async {
  final classifier = await Classifier.load();
  ref.onDispose(() => classifier?.close());
  return classifier;
});
