import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'species.dart';

const _assetPath = 'assets/species.sqlite';

/// Read-only access to the bundled knowledge base.
///
/// SQLite can't open a file inside the APK, so the asset is copied to the app's database folder
/// on first launch, and again whenever a new app version ships a different file.
class SpeciesRepository {
  SpeciesRepository._(this._db);

  final Database _db;
  final Map<int, Species> _cache = {};

  static Future<SpeciesRepository> open() async {
    final bundled = (await rootBundle.load(_assetPath)).buffer.asUint8List();
    final file = File(p.join(await getDatabasesPath(), 'species.sqlite'));
    // Compare contents, not just size: a rebuilt database can have exactly the same length.
    if (!await file.exists() || !listEquals(await file.readAsBytes(), bundled)) {
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bundled, flush: true);
    }
    return SpeciesRepository._(await openDatabase(file.path, readOnly: true));
  }

  Future<Species?> byClass(int classIdx) async {
    final cached = _cache[classIdx];
    if (cached != null) return cached;
    final rows = await _db.query('species', where: 'class_idx = ?', whereArgs: [classIdx]);
    if (rows.isEmpty) return null;
    return _cache[classIdx] = Species.fromRow(rows.first);
  }

  Future<List<Species>> byClasses(List<int> classIdx) async =>
      [for (final c in classIdx) (await byClass(c))].whereType<Species>().toList();

  Future<List<String>> genusOfAllClasses() async {
    final rows = await _db.query('species', columns: ['genus'], orderBy: 'class_idx');
    return [for (final r in rows) r['genus'] as String];
  }

  Future<Species?> byName(String scientificName) async {
    final rows = await _db.query(
      'species',
      where: 'scientific_name = ?',
      whereArgs: [scientificName],
      limit: 1,
    );
    return rows.isEmpty ? null : Species.fromRow(rows.first);
  }

  /// Search by scientific or common name (English/Turkish); empty query lists everything.
  Future<List<Species>> search(String query, {Edibility? edibility, int limit = 200}) async {
    final where = <String>[];
    final args = <Object>[];
    final q = query.trim();
    if (q.isNotEmpty) {
      where.add('(scientific_name LIKE ? OR common_names_en LIKE ? OR common_names_tr LIKE ?)');
      args.addAll(['%$q%', '%$q%', '%$q%']);
    }
    if (edibility != null) {
      where.add('edibility = ?');
      args.add(edibility.dbValue);
    }
    final rows = await _db.query(
      'species',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args,
      orderBy: 'gbif_occurrences DESC',
      limit: limit,
    );
    return rows.map(Species.fromRow).toList();
  }
}

/// Opened once per app run; screens await it.
final speciesRepositoryProvider = FutureProvider<SpeciesRepository>(
  (ref) => SpeciesRepository.open(),
);
