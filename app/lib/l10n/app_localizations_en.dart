// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get navIdentify => 'Identify';

  @override
  String get navSpecies => 'Species';

  @override
  String get navAbout => 'About';

  @override
  String get identifyTitle => 'Identify';

  @override
  String get newPhoto => 'New photo';

  @override
  String get startHeadline => 'Photograph a mushroom';

  @override
  String get startHint =>
      'Fill the frame with the mushroom, in focus and in daylight. Show the cap and, if possible, the gills and stem. Everything runs on your phone - no internet needed.';

  @override
  String get noModelStart =>
      'No identification model is installed in this build yet. Photos are only checked for sharpness and exposure.';

  @override
  String get noModel => 'No identification model is installed in this build yet.';

  @override
  String get takePhoto => 'Take photo';

  @override
  String get chooseFromGallery => 'Choose from gallery';

  @override
  String get errorUnreadable => 'Could not read this image.';

  @override
  String errorFailed(String error) {
    return 'Identification failed: $error';
  }

  @override
  String get qualityBlurry => 'The photo looks blurry';

  @override
  String get qualityDark => 'The photo is too dark';

  @override
  String get qualityBright => 'The photo is overexposed';

  @override
  String get qualityHint => 'Results may be unreliable - try another photo.';

  @override
  String get showClosestAnyway => 'Show the closest mushroom matches anyway';

  @override
  String get verdictSingle => 'Most likely species';

  @override
  String get verdictSingleSub => 'Other species remain possible.';

  @override
  String verdictPossible(int count) {
    return 'Possible species ($count)';
  }

  @override
  String verdictPossibleSub(int percent) {
    return 'The true species is in this list about $percent% of the time.';
  }

  @override
  String verdictGenus(String genus) {
    return 'Probably a $genus species';
  }

  @override
  String verdictGenusSub(int percent) {
    return 'The model is unsure about the species ($percent% confidence for the genus).';
  }

  @override
  String get verdictNotMushroom => 'This doesn\'t look like a mushroom';

  @override
  String get verdictNotMushroomSub =>
      'If it is one, photograph it closer, in focus and from the side so the cap and stem show.';

  @override
  String get verdictUnknown => 'Not sure';

  @override
  String get verdictUnknownSub =>
      'This may not be a mushroom, or the species is not in the model. Closest matches are shown below.';

  @override
  String genusTotal(String genus, int percent) {
    return 'All $genus species together: $percent%.';
  }

  @override
  String get otherPossibilities => 'Other possibilities';

  @override
  String get closestMatches => 'Closest matches';

  @override
  String get whyButton => 'Why this result?';

  @override
  String get edibilityDeadly => 'Deadly';

  @override
  String get edibilityPoisonous => 'Poisonous';

  @override
  String get edibilityPsychoactive => 'Psychoactive';

  @override
  String get edibilityCaution => 'Caution';

  @override
  String get edibilityInedible => 'Inedible';

  @override
  String get edibilityEdibleCooked => 'Edible only when cooked';

  @override
  String get edibilityEdible => 'Reported edible';

  @override
  String get edibilityUnknown => 'Edibility unknown';

  @override
  String get edibilityUnknownBadge => 'Edibility unknown – don\'t eat';

  @override
  String get toxicTitle => 'Possibly poisonous';

  @override
  String toxicBody(String names) {
    return 'This mushroom may be one of: $names. Do not eat it.';
  }

  @override
  String get cautionTitle => 'Take extra care';

  @override
  String cautionGenus(String genus) {
    return '$genus: this genus includes deadly species, and its species are hard to tell apart from photos.';
  }

  @override
  String cautionLookalike(String species, String lookalike) {
    return '$species is easily confused with the toxic $lookalike.';
  }

  @override
  String get disclaimer =>
      'Never eat a wild mushroom based on this app. Identification from photos is unreliable and many deadly species look like edible ones. Ask a local expert.';

  @override
  String get speciesTitle => 'Species';

  @override
  String get searchHint => 'Search scientific or common name';

  @override
  String loadError(String error) {
    return 'Could not load species: $error';
  }

  @override
  String get noSpeciesFound => 'No species found';

  @override
  String get unknownSpecies => 'Unknown species';

  @override
  String get commonnessVeryCommon => 'Very common';

  @override
  String get commonnessCommon => 'Common';

  @override
  String get commonnessUncommon => 'Uncommon';

  @override
  String get commonnessRare => 'Rarely recorded';

  @override
  String get wikipediaSource => 'Source: Wikipedia (CC BY-SA)';

  @override
  String get confusedWith => 'Can be confused with';

  @override
  String get learnMore => 'Learn more';

  @override
  String observations(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString recorded observations worldwide (GBIF)';
  }

  @override
  String photoCredit(String author, String licence) {
    return 'Photo: $author, $licence';
  }

  @override
  String photoCreditNoAuthor(String licence) {
    return 'Photo: $licence';
  }

  @override
  String get aboutTitle => 'About';

  @override
  String get aboutTagline => 'Offline mushroom identification - a computer-vision course project.';

  @override
  String get language => 'Language';

  @override
  String get languageSystem => 'System';

  @override
  String get howItWorks => 'How it works';

  @override
  String howItWorksBody(int count, int percent) {
    return 'A MobileNetV4 network, distilled from a BioCLIP 2 foundation model, recognises $count species. Instead of a single answer it shows a calibrated list of possible species that contains the true one about $percent% of the time. If any of them is poisonous, a warning is shown first.';
  }

  @override
  String get dataCredits => 'Data & credits';

  @override
  String get creditsBody =>
      '• Training images: FungiTastic / Danish Fungi (CC BY-SA), FGVCx Fungi 2018 (CC BY-NC), iNaturalist 2021 (per-image Creative Commons licences)\n• Foundation model: BioCLIP 2 (Imageomics)\n• Taxonomy, common names, observation counts: GBIF.org\n• Edibility, names, lookalikes: Wikidata (CC0), FungiTastic, manual review\n• Descriptions: Wikipedia (CC BY-SA 4.0)\n• Visual traits: learned from FungiTastic image captions\nNon-commercial use only.';

  @override
  String get openSourceLicences => 'Open-source licences';

  @override
  String typicalLook(String traits) {
    return 'Typical look: $traits';
  }

  @override
  String seenMark(String trait) {
    return '$trait ✓';
  }

  @override
  String get whyTitle => 'Why this result?';

  @override
  String get whyComputing => 'Analysing the photo…';

  @override
  String get whereLooked => 'Where the model looked';

  @override
  String whereLookedHint(String species) {
    return 'Coloured areas mattered most: hiding them from the model makes it less sure of $species.';
  }

  @override
  String get compareWith => 'Compare with';

  @override
  String get compareNone => 'None';

  @override
  String contrastHint(String a, String b) {
    return 'Orange areas speak for $a, blue areas for $b.';
  }

  @override
  String get heatmapUnavailable => 'The heatmap needs the newer model files.';

  @override
  String get seenInPhoto => 'What the model sees in this photo';

  @override
  String get seenInPhotoHint =>
      'Read from the photo by small detectors trained on 430,000 described mushroom photos. They can be wrong.';

  @override
  String get noTraitsSeen => 'No distinctive trait stood out.';

  @override
  String get compareTitle => 'How the candidates differ';

  @override
  String get compareHint =>
      '● typical for the species (from its training photos), ◐ sometimes, ○ rarely. ✓ seen in your photo.';

  @override
  String get yourPhoto => 'Your photo';

  @override
  String get noDifferences =>
      'These candidates look alike in every trait the model knows - only details an expert checks (smell, spore print, microscopy) tell them apart.';

  @override
  String get pipelineTitle => 'How the answer was made';

  @override
  String pipelineQuality(int sharpness, int min, int brightness) {
    return 'Image quality: sharpness $sharpness (blurry below $min), brightness $brightness/255.';
  }

  @override
  String pipelineViews(int views, int size, int grid) {
    return '$views views of the photo (centre, mirrored, whole) at $size px go through a MobileNetV4 network, which turns each into a $grid×$grid grid of visual features.';
  }

  @override
  String pipelineHead(int count) {
    return 'A classifier scores all $count species. The scores are calibrated, so a percentage means what it says, and averaged over the views.';
  }

  @override
  String pipelineGatePass(String score, String threshold) {
    return 'Mushroom check passed (score $score, needs $threshold).';
  }

  @override
  String pipelineGateFail(String score, String threshold) {
    return 'Mushroom check failed (score $score, needs $threshold).';
  }

  @override
  String pipelineSet(int percent, int count) {
    return 'Species are added to the list until it holds the true species about $percent% of the time: $count here.';
  }

  @override
  String get pipelineSafety =>
      'If any species in the list is poisonous, the red warning comes first. An orange caution follows for genera with deadly species and for known dangerous lookalikes.';

  @override
  String pipelinePhotos(int count) {
    return '$count photos of this mushroom are combined; their views are averaged.';
  }

  @override
  String pipelineMonth(String month) {
    return 'Season: species that are often found in $month get a small boost (learned from the dates of the training photos).';
  }

  @override
  String addPhotoTitle(int next, int max) {
    return 'Add photo $next of $max';
  }

  @override
  String get addPhotoHint =>
      'The underside (gills or pores) or the stem of the same mushroom makes the answer much more reliable.';

  @override
  String get addPhotoFailed => 'The added photo could not be read; the result is unchanged.';

  @override
  String photosCombined(int count) {
    return '$count photos combined';
  }
}
