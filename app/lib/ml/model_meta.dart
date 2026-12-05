import 'dart:convert';

import 'package:flutter/services.dart';

/// Inference settings written next to the model by ml/scripts/export_student.py.
class ModelMeta {
  const ModelMeta({
    required this.inputSize,
    required this.numClasses,
    required this.qhat,
    required this.rapsLambda,
    required this.kReg,
    required this.alpha,
    this.nchw = false,
    this.output = 'probs',
    this.views = const ['center'],
    this.gateThreshold,
    this.minTopProbability = 0.15,
    this.maxSetSize = 12,
    this.minGenusProbability = 0.6,
  });

  final int inputSize;
  final int numClasses;

  /// Input tensor layout: true = (1, 3, H, W), false = (1, H, W, 3).
  final bool nchw;

  /// What the model outputs: 'probs' = calibrated class probabilities (first export);
  /// 'logits_gate' = calibrated class logits (prior + temperature applied) followed by one
  /// mushroom-gate logit. See prediction.dart (combineViews).
  final String output;

  /// Test-time views averaged per photo (image_ops.toModelInputs): center, flip, full.
  final List<String> views;

  /// Mean gate logit below this => "doesn't look like a mushroom". Null = no gate.
  final double? gateThreshold;

  /// Conformal threshold (deterministic RAPS), coverage target 1 - alpha.
  final double qhat;
  final double rapsLambda;
  final int kReg;
  final double alpha;

  /// "Not sure" gate (see assessment.dart).
  final double minTopProbability;
  final int maxSetSize;
  final double minGenusProbability;

  factory ModelMeta.fromJson(Map<String, dynamic> j) => ModelMeta(
    inputSize: j['input_size'] as int,
    numClasses: j['num_classes'] as int,
    nchw: j['layout'] == 'NCHW',
    output: j['output'] as String? ?? 'probs',
    views: (j['views'] as List?)?.cast<String>() ?? const ['center'],
    gateThreshold: (j['gate_threshold'] as num?)?.toDouble(),
    qhat: (j['qhat'] as num).toDouble(),
    rapsLambda: (j['raps_lambda'] as num).toDouble(),
    kReg: j['k_reg'] as int,
    alpha: (j['alpha'] as num).toDouble(),
    minTopProbability: (j['min_top_probability'] as num?)?.toDouble() ?? 0.15,
    maxSetSize: j['max_set_size'] as int? ?? 12,
    minGenusProbability: (j['min_genus_probability'] as num?)?.toDouble() ?? 0.6,
  );

  static Future<ModelMeta> load(String asset) async =>
      ModelMeta.fromJson(jsonDecode(await rootBundle.loadString(asset)) as Map<String, dynamic>);
}
