import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import 'model_meta.dart';

const backboneAsset = 'assets/models/mantar_backbone.tflite';
const headAsset = 'assets/models/mantar_head.tflite';
const metaAsset = 'assets/models/model_meta.json';

/// On-device species classifier (LiteRT), split in two models by ml/scripts/export_student.py:
///   backbone  NHWC pixels in [0, 1] -> feature map (featureSize^2 cells x featureChannels)
///   head      average-pooled features -> [calibrated logits, mushroom-gate logit, trait logits]
/// Normalisation, the class prior and temperature scaling are inside the models. Keeping the
/// pooling in Dart lets explain.dart score feature maps with regions left out.
///
/// Inference runs on a long-lived worker isolate so the UI never blocks. (tflite_flutter's
/// IsolateInterpreter re-allocates tensors on every call, which made each run ~3x slower.)
class Classifier {
  Classifier._(
    this._interpreters,
    this._worker,
    this._requests,
    this._responses,
    this.meta,
    this._monthPrior,
  );

  final List<Interpreter> _interpreters;
  final Isolate _worker;
  final SendPort _requests;
  final StreamIterator<dynamic> _responses;
  final ModelMeta meta;
  final Float32List? _monthPrior;

  /// Log-prior to add to the logits of a photo taken in [month] (1-12), or null when the month
  /// is unknown or the model has no month prior (ModelMeta.monthPriorFile).
  Float32List? monthPrior(int? month) {
    final table = _monthPrior;
    if (month == null || table == null) return null;
    final n = meta.numClasses;
    return Float32List.sublistView(table, (month - 1) * n, month * n);
  }

  Future<void> _queue = Future.value();

  /// Null when no model is bundled yet (the rest of the app still works).
  static Future<Classifier?> load() async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final assets = manifest.listAssets();
    if (![backboneAsset, headAsset, metaAsset].every(assets.contains)) return null;
    final meta = await ModelMeta.load(metaAsset);
    Float32List? monthPrior;
    final priorAsset = meta.monthPriorFile == null ? null : 'assets/models/${meta.monthPriorFile}';
    if (priorAsset != null && assets.contains(priorAsset)) {
      final data = await rootBundle.load(priorAsset);
      // Copy: the asset's bytes may not be 4-byte aligned for a direct Float32List view.
      final table = Uint8List.fromList(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      ).buffer.asFloat32List();
      if (table.length == 12 * meta.numClasses) monthPrior = table;
    }
    final interpreters = [
      for (final asset in [backboneAsset, headAsset])
        await Interpreter.fromAsset(asset, options: InterpreterOptions()..threads = 4),
    ];
    for (final i in interpreters) {
      i.allocateTensors(); // once; the worker reuses the allocation
    }

    final fromWorker = ReceivePort();
    final worker = await Isolate.spawn(_workerMain, (
      [for (final i in interpreters) i.address],
      fromWorker.sendPort,
    ));
    final responses = StreamIterator<dynamic>(fromWorker);
    await responses.moveNext();
    return Classifier._(
      interpreters,
      worker,
      responses.current as SendPort,
      responses,
      meta,
      monthPrior,
    );
  }

  /// Feature map for one preprocessed view (see image_ops.toModelInputs), cell-major:
  /// cell (y, x) occupies [(y * featureSize + x) * featureChannels, ... + featureChannels).
  Future<Float32List> features(Float32List input) => _run(0, input);

  /// Head output for one pooled feature vector (see prediction.combineViews).
  Future<Float32List> head(Float32List pooled) => _run(1, pooled);

  /// Backbone + average pool + head: the model output for one view.
  Future<({Float32List output, Float32List features})> predict(Float32List input) async {
    final fmap = await features(input);
    return (output: await head(meanPool(fmap, meta.featureChannels)), features: fmap);
  }

  Future<Float32List> _run(int model, Float32List data) {
    final result = _queue.then((_) async {
      _requests.send((model, TransferableTypedData.fromList([data])));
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
    for (final i in _interpreters) {
      i.close();
    }
  }

  static void _workerMain((List<int>, SendPort) args) {
    final (addresses, replies) = args;
    final interpreters = [for (final a in addresses) Interpreter.fromAddress(a, allocated: true)];
    final requests = ReceivePort();
    replies.send(requests.sendPort);
    requests.listen((message) {
      try {
        final (model, data) = message as (int, TransferableTypedData);
        final interpreter = interpreters[model];
        interpreter.getInputTensor(0).setTo(data.materialize().asUint8List());
        interpreter.invoke();
        replies.send(TransferableTypedData.fromList([interpreter.getOutputTensor(0).data]));
      } catch (e) {
        replies.send('$e'); // report instead of dying silently
      }
    });
  }
}

/// Mean over the cells of a cell-major feature map -> one vector of [channels].
Float32List meanPool(Float32List fmap, int channels) {
  final cells = fmap.length ~/ channels;
  final out = Float32List(channels);
  for (var i = 0; i < cells; i++) {
    final o = i * channels;
    for (var c = 0; c < channels; c++) {
      out[c] += fmap[o + c];
    }
  }
  for (var c = 0; c < channels; c++) {
    out[c] /= cells;
  }
  return out;
}

/// Loaded once; null when the app ships without model files.
final classifierProvider = FutureProvider<Classifier?>((ref) async {
  final classifier = await Classifier.load();
  ref.onDispose(() => classifier?.close());
  return classifier;
});
