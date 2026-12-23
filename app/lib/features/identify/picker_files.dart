import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// image_picker copies every photo into the app's cache folder (Android: `cache/<uuid>/name` for
/// gallery picks, `cache/<uuid>.jpg` for camera shots, plus `scaled_*` copies) and never removes
/// them, so the app's storage grew with every identification. We read the bytes and delete the copy.
/// iOS writes `tmp/image_picker_<GUID>.jpg` instead (HEIC is converted to JPEG, EXIF kept), and
/// `tmp/` is not getTemporaryDirectory() there (that is Library/Caches).

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}',
  caseSensitive: false,
);
const _imageExtensions = {'.jpg', '.jpeg', '.png', '.webp', '.heic', '.heif', '.gif', '.bmp'};

bool _isIosPickerFile(String path) =>
    p.basename(path).startsWith('image_picker_') &&
    _imageExtensions.contains(p.extension(path).toLowerCase());

/// Reads a picked photo and deletes the picker's copy. Files outside the temp folder (e.g. the
/// user's own file on desktop platforms) are never touched.
Future<Uint8List> readAndDiscard(XFile file) async {
  final bytes = await file.readAsBytes();
  try {
    if (Platform.isIOS) {
      if (_isIosPickerFile(file.path)) await File(file.path).delete();
      return bytes;
    }
    final temp = (await getTemporaryDirectory()).path;
    if (p.isWithin(temp, file.path)) {
      final parent = p.dirname(file.path);
      // Gallery picks live in their own uuid folder: remove the folder, not just the file.
      if (parent != temp && _uuid.hasMatch(p.basename(parent))) {
        await Directory(parent).delete(recursive: true);
      } else {
        await File(file.path).delete();
      }
    }
  } catch (_) {
    // Best effort: cleanupPickerCache() catches anything left behind on the next launch.
  }
  return bytes;
}

/// Removes picker leftovers from earlier sessions (e.g. the app was killed mid-identification).
Future<void> cleanupPickerCache() async {
  try {
    if (Platform.isIOS) {
      // Dart's systemTemp is the app's tmp/ on iOS (the OS also purges it now and then).
      await for (final entry in Directory.systemTemp.list(followLinks: false)) {
        if (entry is File && _isIosPickerFile(entry.path)) await entry.delete();
      }
      return;
    }
    final temp = await getTemporaryDirectory();
    await for (final entry in temp.list(followLinks: false)) {
      final name = p.basename(entry.path);
      final isPickerDir = entry is Directory && _uuid.hasMatch(name);
      final isPickerFile =
          entry is File &&
          (_uuid.hasMatch(name) || name.startsWith('scaled_')) &&
          _imageExtensions.contains(p.extension(name).toLowerCase());
      if (isPickerDir || isPickerFile) await entry.delete(recursive: true);
    }
  } catch (_) {
    // Not critical; try again next launch.
  }
}
