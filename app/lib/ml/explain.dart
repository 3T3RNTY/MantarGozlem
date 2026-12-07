import 'dart:math' as math;
import 'dart:typed_data';

import 'classifier.dart';

/// "Where did the model look?" by occlusion in feature space.
///
/// The backbone turns the photo into a grid of feature vectors (featureSize x featureSize cells,
/// each seeing a patch of the photo) and the head classifies their average. Leaving one cell out
/// of the average and re-running only the head shows how much that region supported each
/// species: no gradients and no extra backbone passes, so it runs on the phone in well under a
/// second (one small head pass per cell). It's exact for this model, unlike CAM, which needs a
/// linear head.
class OcclusionMaps {
  const OcclusionMaps(this.size, this.drops);

  /// Grid width and height.
  final int size;

  /// Per class index: for every cell (row-major), how much the class's log-probability falls
  /// when that cell is left out. Positive = the region speaks for the class.
  final Map<int, Float32List> drops;

  /// Cells that favour [a] over [b] (positive) or [b] over [a] (negative). The log-sum-exp
  /// cancels, so this is the difference of the two logit drops.
  Float32List contrast(int a, int b) {
    final da = drops[a]!, db = drops[b]!;
    return Float32List.fromList([for (var i = 0; i < da.length; i++) da[i] - db[i]]);
  }
}

/// Occlusion maps for [classes] from one view's feature map (see Classifier.features).
Future<OcclusionMaps> occlusionMaps(
  Classifier classifier,
  Float32List fmap,
  List<int> classes,
) async {
  final meta = classifier.meta;
  final ch = meta.featureChannels;
  final cells = fmap.length ~/ ch;
  final sum = Float32List(ch);
  for (var i = 0; i < cells; i++) {
    for (var c = 0; c < ch; c++) {
      sum[c] += fmap[i * ch + c];
    }
  }

  Future<List<double>> logProbs(Float32List pooled) async {
    final out = await classifier.head(pooled);
    final n = meta.numClasses;
    var max = out[0];
    for (var i = 1; i < n; i++) {
      if (out[i] > max) max = out[i];
    }
    var z = 0.0;
    for (var i = 0; i < n; i++) {
      z += math.exp(out[i] - max);
    }
    final lse = max + math.log(z);
    return [for (final c in classes) out[c] - lse];
  }

  final base = await logProbs(Float32List.fromList([for (final v in sum) v / cells]));
  final drops = {for (final c in classes) c: Float32List(cells)};
  final pooled = Float32List(ch);
  for (var i = 0; i < cells; i++) {
    for (var c = 0; c < ch; c++) {
      pooled[c] = (sum[c] - fmap[i * ch + c]) / (cells - 1);
    }
    final lp = await logProbs(pooled);
    for (var k = 0; k < classes.length; k++) {
      drops[classes[k]]![i] = base[k] - lp[k];
    }
  }
  return OcclusionMaps(math.sqrt(cells).round(), drops);
}
