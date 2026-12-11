import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mantargozlem/ml/image_ops.dart';

void main() {
  group('photoMonth', () {
    img.Image jpegRoundTrip(void Function(img.ExifData exif) setExif) {
      final photo = img.Image(width: 8, height: 8);
      setExif(photo.exif);
      return decodePhoto(img.encodeJpg(photo))!;
    }

    test('reads the month of DateTimeOriginal', () {
      final p = jpegRoundTrip((e) => e.exifIfd[0x9003] = '2026:10:14 09:30:00');
      expect(photoMonth(p), 10);
    });

    test('falls back to the file DateTime', () {
      final p = jpegRoundTrip((e) => e.imageIfd[0x0132] = '2025:04:02 18:00:00');
      expect(photoMonth(p), 4);
    });

    test('no or malformed date -> null', () {
      expect(photoMonth(jpegRoundTrip((_) {})), isNull);
      expect(photoMonth(jpegRoundTrip((e) => e.exifIfd[0x9003] = '2026:13:01')), isNull);
    });
  });
}
