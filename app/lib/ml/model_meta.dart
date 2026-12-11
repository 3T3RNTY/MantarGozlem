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
    this.featureSize = 0,
    this.featureChannels = 0,
    this.traits = const [],
    this.minTopProbability = 0.15,
    this.maxSetSize = 12,
    this.minGenusProbability = 0.6,
    this.monthPriorFile,
    this.multiPhotoTemperature = const {},
  });

  final int inputSize;
  final int numClasses;

  /// Input tensor layout: true = (1, 3, H, W), false = (1, H, W, 3).
  final bool nchw;

  /// What the model outputs: 'probs' = calibrated class probabilities (first export);
  /// 'logits_gate' = calibrated class logits (prior + temperature applied) followed by one
  /// mushroom-gate logit; 'split' = a backbone model (photo -> feature map) and a head model
  /// (pooled features -> calibrated logits, gate logit, trait logits). See prediction.dart
  /// (combineViews) and explain.dart.
  final String output;

  /// Feature map of the split backbone: featureSize x featureSize cells of featureChannels.
  final int featureSize;
  final int featureChannels;

  /// Visual traits scored by the head, in output order (after the gate logit).
  final List<TraitInfo> traits;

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

  /// Month-of-year prior (ml/scripts/app_rules.py month): an asset next to this file holding
  /// 12 x numClasses little-endian float32 values, weight already applied. Row m - 1 is added
  /// to the logits of a photo taken in month m. Null = no prior.
  final String? monthPriorFile;

  /// Temperature for the averaged logits of several photos of one mushroom, by photo count
  /// (app_rules.py multiphoto). Averages of different photos are flatter than one photo's.
  final Map<int, double> multiPhotoTemperature;

  factory ModelMeta.fromJson(Map<String, dynamic> j) => ModelMeta(
    inputSize: j['input_size'] as int,
    numClasses: j['num_classes'] as int,
    nchw: j['layout'] == 'NCHW',
    output: j['output'] as String? ?? 'probs',
    views: (j['views'] as List?)?.cast<String>() ?? const ['center'],
    gateThreshold: (j['gate_threshold'] as num?)?.toDouble(),
    featureSize: j['feature_size'] as int? ?? 0,
    featureChannels: j['feature_channels'] as int? ?? 0,
    traits: [
      for (final t in (j['traits'] as List?) ?? const [])
        TraitInfo.fromJson(t as Map<String, dynamic>),
    ],
    qhat: (j['qhat'] as num).toDouble(),
    rapsLambda: (j['raps_lambda'] as num).toDouble(),
    kReg: j['k_reg'] as int,
    alpha: (j['alpha'] as num).toDouble(),
    minTopProbability: (j['min_top_probability'] as num?)?.toDouble() ?? 0.15,
    maxSetSize: j['max_set_size'] as int? ?? 12,
    minGenusProbability: (j['min_genus_probability'] as num?)?.toDouble() ?? 0.6,
    monthPriorFile: (j['month_prior'] as Map<String, dynamic>?)?['file'] as String?,
    multiPhotoTemperature: {
      for (final e in ((j['multi_photo_temperature'] as Map<String, dynamic>?) ?? {}).entries)
        int.parse(e.key): (e.value as num).toDouble(),
    },
  );

  static Future<ModelMeta> load(String asset) async =>
      ModelMeta.fromJson(jsonDecode(await rootBundle.loadString(asset)) as Map<String, dynamic>);
}

/// A visual trait ("red cap", "pores underneath") read from the photo by a linear probe on the
/// embedding (ml/scripts/train_traits.py).
class TraitInfo {
  const TraitInfo({
    required this.id,
    required this.en,
    required this.tr,
    required this.threshold,
    required this.photo,
  });

  final String id;
  final String en;
  final String tr;

  /// Probability from which the trait counts as present (best F1 on validation photos).
  final double threshold;

  /// Reliable enough to report for a single photo; otherwise only used to compare species.
  final bool photo;

  String label({required bool turkish}) => turkish ? tr : en;

  factory TraitInfo.fromJson(Map<String, dynamic> j) => TraitInfo(
    id: j['id'] as String,
    en: j['en'] as String,
    tr: j['tr'] as String,
    threshold: (j['threshold'] as num).toDouble(),
    photo: j['photo'] as bool? ?? true,
  );
}
