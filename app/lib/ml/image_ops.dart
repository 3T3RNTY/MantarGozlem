import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Classic image-quality checks, run before the network so the user gets instant feedback.
class ImageQuality {
  const ImageQuality({required this.sharpness, required this.brightness});

  /// Variance of the Laplacian on a 256 px grayscale copy (low = blurry).
  final double sharpness;

  /// Mean gray level in [0, 255].
  final double brightness;

  static const minSharpness = 60.0;
  bool get isBlurry => sharpness < minSharpness;
  bool get isTooDark => brightness < 40;
  bool get isTooBright => brightness > 220;
  bool get isOk => !isBlurry && !isTooDark && !isTooBright;
}

/// Decodes a photo and applies its EXIF orientation.
img.Image? decodePhoto(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  return decoded == null ? null : img.bakeOrientation(decoded);
}

/// Month (1-12) the photo was taken, from its EXIF date ("YYYY:MM:DD HH:MM:SS"), or null.
int? photoMonth(img.Image photo) {
  try {
    final exif = photo.exif;
    // DateTimeOriginal, else the file's DateTime.
    final date = (exif.exifIfd[0x9003] ?? exif.imageIfd[0x0132])?.toString() ?? '';
    final month = date.length >= 7 ? int.tryParse(date.substring(5, 7)) : null;
    return month != null && month >= 1 && month <= 12 ? month : null;
  } catch (_) {
    return null; // malformed EXIF
  }
}

ImageQuality measureQuality(img.Image photo) {
  final small = img.grayscale(img.copyResize(photo, width: 256)); // keeps aspect ratio
  final w = small.width, h = small.height;
  final g = Float64List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      g[y * w + x] = small.getPixel(x, y).r.toDouble();
    }
  }
  var sum = 0.0, sumSq = 0.0, n = 0;
  var bright = 0.0;
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final i = y * w + x;
      final lap = g[i - 1] + g[i + 1] + g[i - w] + g[i + w] - 4 * g[i];
      sum += lap;
      sumSq += lap * lap;
      bright += g[i];
      n++;
    }
  }
  final mean = sum / n;
  return ImageQuality(sharpness: sumSq / n - mean * mean, brightness: bright / n);
}

/// The model inputs for each test-time view (see ModelMeta.views), pixels scaled to [0, 1]:
///   center  resize (short side = size) + centre crop, as in training
///   flip    the centre crop mirrored
///   full    the whole photo squashed to size x size (keeps mushrooms near the edges)
/// Normalisation (mean/std) is done inside the exported model.
List<Float32List> toModelInputs(
  img.Image photo,
  int size,
  List<String> views, {
  bool nchw = false,
}) {
  img.Image? center;
  img.Image centerCrop() {
    final scale = size / (photo.width < photo.height ? photo.width : photo.height);
    final resized = img.copyResize(
      photo,
      width: (photo.width * scale).round(),
      height: (photo.height * scale).round(),
      interpolation: img.Interpolation.average,
    );
    return img.copyCrop(
      resized,
      x: (resized.width - size) ~/ 2,
      y: (resized.height - size) ~/ 2,
      width: size,
      height: size,
    );
  }

  return [
    for (final view in views)
      _toTensor(switch (view) {
        'center' => center ??= centerCrop(),
        'flip' => img.flipHorizontal(img.Image.from(center ??= centerCrop())),
        'full' => img.copyResize(
          photo,
          width: size,
          height: size,
          interpolation: img.Interpolation.average,
        ),
        _ => throw ArgumentError('unknown view $view'),
      }, nchw),
  ];
}

Float32List _toTensor(img.Image crop, bool nchw) {
  final size = crop.width;
  final out = Float32List(3 * size * size);
  final plane = size * size;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final p = crop.getPixel(x, y);
      final i = y * size + x;
      if (nchw) {
        out[i] = p.r / 255;
        out[plane + i] = p.g / 255;
        out[2 * plane + i] = p.b / 255;
      } else {
        out[3 * i] = p.r / 255;
        out[3 * i + 1] = p.g / 255;
        out[3 * i + 2] = p.b / 255;
      }
    }
  }
  return out;
}
