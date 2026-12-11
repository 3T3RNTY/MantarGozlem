import 'dart:convert';

/// One row of the bundled knowledge base (`assets/species.sqlite`, built by ml/scripts/build_kb.py).
class Species {
  const Species({
    required this.classIdx,
    required this.scientificName,
    required this.genus,
    required this.edibility,
    this.gbifKey,
    this.family,
    this.order,
    this.commonNamesEn,
    this.commonNamesTr,
    this.commonNamesTrIsFallback = false,
    this.commonNamesTrSource,
    this.edibilitySources,
    this.edibilityNote,
    this.edibilityNoteTr,
    this.commonness,
    this.gbifOccurrences,
    this.lookalikes = const [],
    this.toxicLookalikes = const [],
    this.genusRisk,
    this.summaryEn,
    this.summaryTr,
    this.wikipediaEn,
    this.wikipediaTr,
    this.inaturalist,
    this.gbif,
    this.wikidata,
    this.traits = const {},
    this.photos = const [],
  });

  final int classIdx;
  final int? gbifKey;
  final String scientificName;
  final String genus;
  final String? family;
  final String? order;
  final String? commonNamesEn;
  final String? commonNamesTr;
  final bool commonNamesTrIsFallback;

  /// Where the Turkish names come from: native | reviewed | machine | english (build_kb.py).
  final String? commonNamesTrSource;
  final Edibility edibility;
  final String? edibilitySources;
  final String? edibilityNote;
  final String? edibilityNoteTr;
  final String? commonness;
  final int? gbifOccurrences;
  final List<String> lookalikes;

  /// The lookalikes that are deadly or poisonous (orange caution on the result screen).
  final List<String> toxicLookalikes;

  /// "deadly" when the genus includes deadly species (build_kb.py), else null.
  final String? genusRisk;
  final String? summaryEn;
  final String? summaryTr;
  final String? wikipediaEn;
  final String? wikipediaTr;
  final String? inaturalist;
  final String? gbif;
  final String? wikidata;

  /// Typical visual traits: trait id -> mean probability over the species' training photos in
  /// percent (ModelMeta.traits; missing = below 3 %).
  final Map<String, int> traits;

  /// Bundled reference photos (assets/photos, ml/scripts/build_photos.py).
  final List<SpeciesPhoto> photos;

  factory Species.fromRow(Map<String, Object?> r) => Species(
    classIdx: _int(r['class_idx'])!,
    gbifKey: _int(r['gbif_key']),
    scientificName: r['scientific_name'] as String,
    genus: r['genus'] as String,
    family: r['family'] as String?,
    order: r['order_name'] as String?,
    commonNamesEn: r['common_names_en'] as String?,
    commonNamesTr: r['common_names_tr'] as String?,
    commonNamesTrIsFallback: _int(r['common_names_tr_is_fallback']) == 1,
    commonNamesTrSource: r['common_names_tr_source'] as String?,
    edibility: Edibility.parse(r['edibility'] as String?),
    edibilitySources: r['edibility_sources'] as String?,
    edibilityNote: r['edibility_note'] as String?,
    edibilityNoteTr: r['edibility_note_tr'] as String?,
    commonness: r['commonness'] as String?,
    gbifOccurrences: _int(r['gbif_occurrences']),
    lookalikes: _split(r['lookalikes'] as String?),
    toxicLookalikes: _split(r['toxic_lookalikes'] as String?),
    genusRisk: r['genus_risk'] as String?,
    summaryEn: r['summary_en'] as String?,
    summaryTr: r['summary_tr'] as String?,
    wikipediaEn: r['wikipedia_en'] as String?,
    wikipediaTr: r['wikipedia_tr'] as String?,
    inaturalist: r['inaturalist'] as String?,
    gbif: r['gbif'] as String?,
    wikidata: r['wikidata'] as String?,
    traits: r['traits'] == null
        ? const {}
        : (jsonDecode(r['traits'] as String) as Map<String, dynamic>).map(
            (k, v) => MapEntry(k, (v as num).toInt()),
          ),
    photos: r['photos'] == null
        ? const []
        : [
            for (final p in jsonDecode(r['photos'] as String) as List)
              SpeciesPhoto.fromJson(p as Map<String, dynamic>),
          ],
  );

  /// Its genus includes deadly species, so a photo can't tell it apart safely.
  bool get inRiskyGenus => genusRisk == 'deadly';

  /// Common names for the UI language (Turkish falls back to English in the database).
  List<String> commonNames({required bool turkish}) =>
      _split(turkish ? commonNamesTr : commonNamesEn);

  /// True when the first Turkish name is an unreviewed machine translation of the English one
  /// (shown with [machineTranslationLabel], since literal translations can mislead).
  bool namesMachineTranslated({required bool turkish}) =>
      turkish && commonNamesTrSource == 'machine';

  static const machineTranslationLabel = 'makine çevirisi';

  String? summary({required bool turkish}) => turkish ? (summaryTr ?? summaryEn) : summaryEn;

  /// Caution note from the manual review, in Turkish when available.
  String? note({required bool turkish}) =>
      turkish ? (edibilityNoteTr ?? edibilityNote) : edibilityNote;

  /// SQLite may hand back whole numbers as double (REAL columns), so accept any num.
  static int? _int(Object? v) => (v as num?)?.toInt();

  static List<String> _split(String? s) =>
      s == null ? const [] : s.split('; ').where((e) => e.isNotEmpty).toList();
}

/// A bundled reference photo with its photographer and licence (shown under the photo).
class SpeciesPhoto {
  const SpeciesPhoto({required this.asset, this.author, this.licence});

  final String asset;
  final String? author;
  final String? licence;

  factory SpeciesPhoto.fromJson(Map<String, dynamic> j) => SpeciesPhoto(
    asset: 'assets/photos/${j['file']}',
    author: j['author'] as String?,
    licence: j['licence'] as String?,
  );
}

/// Edibility classes, most severe first (same order as EDIBILITY_ORDER in build_kb.py).
enum Edibility {
  deadly('deadly'),
  poisonous('poisonous'),
  psychoactive('psychoactive'),
  caution('caution'),
  inedible('inedible'),
  edibleCooked('edible_cooked'),
  edible('edible'),
  unknown('unknown');

  const Edibility(this.dbValue);

  /// Value stored in species.sqlite.
  final String dbValue;

  /// Species whose presence in a prediction set triggers the red warning.
  bool get isToxic => this == deadly || this == poisonous;

  static Edibility parse(String? s) =>
      values.firstWhere((e) => e.dbValue == s, orElse: () => unknown);
}
