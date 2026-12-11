import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_tr.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en'), Locale('tr')];

  /// No description provided for @navIdentify.
  ///
  /// In en, this message translates to:
  /// **'Identify'**
  String get navIdentify;

  /// No description provided for @navSpecies.
  ///
  /// In en, this message translates to:
  /// **'Species'**
  String get navSpecies;

  /// No description provided for @navAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get navAbout;

  /// No description provided for @identifyTitle.
  ///
  /// In en, this message translates to:
  /// **'Identify'**
  String get identifyTitle;

  /// No description provided for @newPhoto.
  ///
  /// In en, this message translates to:
  /// **'New photo'**
  String get newPhoto;

  /// No description provided for @startHeadline.
  ///
  /// In en, this message translates to:
  /// **'Photograph a mushroom'**
  String get startHeadline;

  /// No description provided for @startHint.
  ///
  /// In en, this message translates to:
  /// **'Fill the frame with the mushroom, in focus and in daylight. Show the cap and, if possible, the gills and stem. Everything runs on your phone - no internet needed.'**
  String get startHint;

  /// No description provided for @noModelStart.
  ///
  /// In en, this message translates to:
  /// **'No identification model is installed in this build yet. Photos are only checked for sharpness and exposure.'**
  String get noModelStart;

  /// No description provided for @noModel.
  ///
  /// In en, this message translates to:
  /// **'No identification model is installed in this build yet.'**
  String get noModel;

  /// No description provided for @takePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get takePhoto;

  /// No description provided for @chooseFromGallery.
  ///
  /// In en, this message translates to:
  /// **'Choose from gallery'**
  String get chooseFromGallery;

  /// No description provided for @errorUnreadable.
  ///
  /// In en, this message translates to:
  /// **'Could not read this image.'**
  String get errorUnreadable;

  /// No description provided for @errorFailed.
  ///
  /// In en, this message translates to:
  /// **'Identification failed: {error}'**
  String errorFailed(String error);

  /// No description provided for @qualityBlurry.
  ///
  /// In en, this message translates to:
  /// **'The photo looks blurry'**
  String get qualityBlurry;

  /// No description provided for @qualityDark.
  ///
  /// In en, this message translates to:
  /// **'The photo is too dark'**
  String get qualityDark;

  /// No description provided for @qualityBright.
  ///
  /// In en, this message translates to:
  /// **'The photo is overexposed'**
  String get qualityBright;

  /// No description provided for @qualityHint.
  ///
  /// In en, this message translates to:
  /// **'Results may be unreliable - try another photo.'**
  String get qualityHint;

  /// No description provided for @showClosestAnyway.
  ///
  /// In en, this message translates to:
  /// **'Show the closest mushroom matches anyway'**
  String get showClosestAnyway;

  /// No description provided for @verdictSingle.
  ///
  /// In en, this message translates to:
  /// **'Most likely species'**
  String get verdictSingle;

  /// No description provided for @verdictSingleSub.
  ///
  /// In en, this message translates to:
  /// **'Other species remain possible.'**
  String get verdictSingleSub;

  /// No description provided for @verdictPossible.
  ///
  /// In en, this message translates to:
  /// **'Possible species ({count})'**
  String verdictPossible(int count);

  /// No description provided for @verdictPossibleSub.
  ///
  /// In en, this message translates to:
  /// **'The true species is in this list about {percent}% of the time.'**
  String verdictPossibleSub(int percent);

  /// No description provided for @verdictGenus.
  ///
  /// In en, this message translates to:
  /// **'Probably a {genus} species'**
  String verdictGenus(String genus);

  /// No description provided for @verdictGenusSub.
  ///
  /// In en, this message translates to:
  /// **'The model is unsure about the species ({percent}% confidence for the genus).'**
  String verdictGenusSub(int percent);

  /// No description provided for @verdictNotMushroom.
  ///
  /// In en, this message translates to:
  /// **'This doesn\'t look like a mushroom'**
  String get verdictNotMushroom;

  /// No description provided for @verdictNotMushroomSub.
  ///
  /// In en, this message translates to:
  /// **'If it is one, photograph it closer, in focus and from the side so the cap and stem show.'**
  String get verdictNotMushroomSub;

  /// No description provided for @verdictUnknown.
  ///
  /// In en, this message translates to:
  /// **'Not sure'**
  String get verdictUnknown;

  /// No description provided for @verdictUnknownSub.
  ///
  /// In en, this message translates to:
  /// **'This may not be a mushroom, or the species is not in the model. Closest matches are shown below.'**
  String get verdictUnknownSub;

  /// No description provided for @genusTotal.
  ///
  /// In en, this message translates to:
  /// **'All {genus} species together: {percent}%.'**
  String genusTotal(String genus, int percent);

  /// No description provided for @otherPossibilities.
  ///
  /// In en, this message translates to:
  /// **'Other possibilities'**
  String get otherPossibilities;

  /// No description provided for @closestMatches.
  ///
  /// In en, this message translates to:
  /// **'Closest matches'**
  String get closestMatches;

  /// No description provided for @whyButton.
  ///
  /// In en, this message translates to:
  /// **'Why this result?'**
  String get whyButton;

  /// No description provided for @edibilityDeadly.
  ///
  /// In en, this message translates to:
  /// **'Deadly'**
  String get edibilityDeadly;

  /// No description provided for @edibilityPoisonous.
  ///
  /// In en, this message translates to:
  /// **'Poisonous'**
  String get edibilityPoisonous;

  /// No description provided for @edibilityPsychoactive.
  ///
  /// In en, this message translates to:
  /// **'Psychoactive'**
  String get edibilityPsychoactive;

  /// No description provided for @edibilityCaution.
  ///
  /// In en, this message translates to:
  /// **'Caution'**
  String get edibilityCaution;

  /// No description provided for @edibilityInedible.
  ///
  /// In en, this message translates to:
  /// **'Inedible'**
  String get edibilityInedible;

  /// No description provided for @edibilityEdibleCooked.
  ///
  /// In en, this message translates to:
  /// **'Edible only when cooked'**
  String get edibilityEdibleCooked;

  /// No description provided for @edibilityEdible.
  ///
  /// In en, this message translates to:
  /// **'Reported edible'**
  String get edibilityEdible;

  /// No description provided for @edibilityUnknown.
  ///
  /// In en, this message translates to:
  /// **'Edibility unknown'**
  String get edibilityUnknown;

  /// No description provided for @edibilityUnknownBadge.
  ///
  /// In en, this message translates to:
  /// **'Edibility unknown – don\'t eat'**
  String get edibilityUnknownBadge;

  /// No description provided for @toxicTitle.
  ///
  /// In en, this message translates to:
  /// **'Possibly poisonous'**
  String get toxicTitle;

  /// No description provided for @toxicBody.
  ///
  /// In en, this message translates to:
  /// **'This mushroom may be one of: {names}. Do not eat it.'**
  String toxicBody(String names);

  /// No description provided for @cautionTitle.
  ///
  /// In en, this message translates to:
  /// **'Take extra care'**
  String get cautionTitle;

  /// No description provided for @cautionGenus.
  ///
  /// In en, this message translates to:
  /// **'{genus}: this genus includes deadly species, and its species are hard to tell apart from photos.'**
  String cautionGenus(String genus);

  /// No description provided for @cautionLookalike.
  ///
  /// In en, this message translates to:
  /// **'{species} is easily confused with the toxic {lookalike}.'**
  String cautionLookalike(String species, String lookalike);

  /// No description provided for @disclaimer.
  ///
  /// In en, this message translates to:
  /// **'Never eat a wild mushroom based on this app. Identification from photos is unreliable and many deadly species look like edible ones. Ask a local expert.'**
  String get disclaimer;

  /// No description provided for @speciesTitle.
  ///
  /// In en, this message translates to:
  /// **'Species'**
  String get speciesTitle;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search scientific or common name'**
  String get searchHint;

  /// No description provided for @loadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load species: {error}'**
  String loadError(String error);

  /// No description provided for @noSpeciesFound.
  ///
  /// In en, this message translates to:
  /// **'No species found'**
  String get noSpeciesFound;

  /// No description provided for @unknownSpecies.
  ///
  /// In en, this message translates to:
  /// **'Unknown species'**
  String get unknownSpecies;

  /// No description provided for @commonnessVeryCommon.
  ///
  /// In en, this message translates to:
  /// **'Very common'**
  String get commonnessVeryCommon;

  /// No description provided for @commonnessCommon.
  ///
  /// In en, this message translates to:
  /// **'Common'**
  String get commonnessCommon;

  /// No description provided for @commonnessUncommon.
  ///
  /// In en, this message translates to:
  /// **'Uncommon'**
  String get commonnessUncommon;

  /// No description provided for @commonnessRare.
  ///
  /// In en, this message translates to:
  /// **'Rarely recorded'**
  String get commonnessRare;

  /// No description provided for @wikipediaSource.
  ///
  /// In en, this message translates to:
  /// **'Source: Wikipedia (CC BY-SA)'**
  String get wikipediaSource;

  /// No description provided for @confusedWith.
  ///
  /// In en, this message translates to:
  /// **'Can be confused with'**
  String get confusedWith;

  /// No description provided for @learnMore.
  ///
  /// In en, this message translates to:
  /// **'Learn more'**
  String get learnMore;

  /// No description provided for @observations.
  ///
  /// In en, this message translates to:
  /// **'{count} recorded observations worldwide (GBIF)'**
  String observations(int count);

  /// No description provided for @photoCredit.
  ///
  /// In en, this message translates to:
  /// **'Photo: {author}, {licence}'**
  String photoCredit(String author, String licence);

  /// No description provided for @photoCreditNoAuthor.
  ///
  /// In en, this message translates to:
  /// **'Photo: {licence}'**
  String photoCreditNoAuthor(String licence);

  /// No description provided for @aboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get aboutTitle;

  /// No description provided for @aboutTagline.
  ///
  /// In en, this message translates to:
  /// **'Offline mushroom identification - a computer-vision course project.'**
  String get aboutTagline;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @languageSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get languageSystem;

  /// No description provided for @howItWorks.
  ///
  /// In en, this message translates to:
  /// **'How it works'**
  String get howItWorks;

  /// No description provided for @howItWorksBody.
  ///
  /// In en, this message translates to:
  /// **'A MobileNetV4 network, distilled from a BioCLIP 2 foundation model, recognises {count} species. Instead of a single answer it shows a calibrated list of possible species that contains the true one about {percent}% of the time. If any of them is poisonous, a warning is shown first.'**
  String howItWorksBody(int count, int percent);

  /// No description provided for @dataCredits.
  ///
  /// In en, this message translates to:
  /// **'Data & credits'**
  String get dataCredits;

  /// No description provided for @creditsBody.
  ///
  /// In en, this message translates to:
  /// **'• Training images: FungiTastic / Danish Fungi (CC BY-SA), FGVCx Fungi 2018 (CC BY-NC), iNaturalist 2021 (per-image Creative Commons licences)\n• Foundation model: BioCLIP 2 (Imageomics)\n• Taxonomy, common names, observation counts: GBIF.org\n• Edibility, names, lookalikes: Wikidata (CC0), FungiTastic, manual review\n• Descriptions: Wikipedia (CC BY-SA 4.0)\n• Visual traits: learned from FungiTastic image captions\nNon-commercial use only.'**
  String get creditsBody;

  /// No description provided for @openSourceLicences.
  ///
  /// In en, this message translates to:
  /// **'Open-source licences'**
  String get openSourceLicences;

  /// No description provided for @typicalLook.
  ///
  /// In en, this message translates to:
  /// **'Typical look: {traits}'**
  String typicalLook(String traits);

  /// No description provided for @seenMark.
  ///
  /// In en, this message translates to:
  /// **'{trait} ✓'**
  String seenMark(String trait);

  /// No description provided for @whyTitle.
  ///
  /// In en, this message translates to:
  /// **'Why this result?'**
  String get whyTitle;

  /// No description provided for @whyComputing.
  ///
  /// In en, this message translates to:
  /// **'Analysing the photo…'**
  String get whyComputing;

  /// No description provided for @whereLooked.
  ///
  /// In en, this message translates to:
  /// **'Where the model looked'**
  String get whereLooked;

  /// No description provided for @whereLookedHint.
  ///
  /// In en, this message translates to:
  /// **'Coloured areas mattered most: hiding them from the model makes it less sure of {species}.'**
  String whereLookedHint(String species);

  /// No description provided for @compareWith.
  ///
  /// In en, this message translates to:
  /// **'Compare with'**
  String get compareWith;

  /// No description provided for @compareNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get compareNone;

  /// No description provided for @contrastHint.
  ///
  /// In en, this message translates to:
  /// **'Orange areas speak for {a}, blue areas for {b}.'**
  String contrastHint(String a, String b);

  /// No description provided for @heatmapUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The heatmap needs the newer model files.'**
  String get heatmapUnavailable;

  /// No description provided for @seenInPhoto.
  ///
  /// In en, this message translates to:
  /// **'What the model sees in this photo'**
  String get seenInPhoto;

  /// No description provided for @seenInPhotoHint.
  ///
  /// In en, this message translates to:
  /// **'Read from the photo by small detectors trained on 430,000 described mushroom photos. They can be wrong.'**
  String get seenInPhotoHint;

  /// No description provided for @noTraitsSeen.
  ///
  /// In en, this message translates to:
  /// **'No distinctive trait stood out.'**
  String get noTraitsSeen;

  /// No description provided for @compareTitle.
  ///
  /// In en, this message translates to:
  /// **'How the candidates differ'**
  String get compareTitle;

  /// No description provided for @compareHint.
  ///
  /// In en, this message translates to:
  /// **'● typical for the species (from its training photos), ◐ sometimes, ○ rarely. ✓ seen in your photo.'**
  String get compareHint;

  /// No description provided for @yourPhoto.
  ///
  /// In en, this message translates to:
  /// **'Your photo'**
  String get yourPhoto;

  /// No description provided for @noDifferences.
  ///
  /// In en, this message translates to:
  /// **'These candidates look alike in every trait the model knows - only details an expert checks (smell, spore print, microscopy) tell them apart.'**
  String get noDifferences;

  /// No description provided for @pipelineTitle.
  ///
  /// In en, this message translates to:
  /// **'How the answer was made'**
  String get pipelineTitle;

  /// No description provided for @pipelineQuality.
  ///
  /// In en, this message translates to:
  /// **'Image quality: sharpness {sharpness} (blurry below {min}), brightness {brightness}/255.'**
  String pipelineQuality(int sharpness, int min, int brightness);

  /// No description provided for @pipelineViews.
  ///
  /// In en, this message translates to:
  /// **'{views} views of the photo (centre, mirrored, whole) at {size} px go through a MobileNetV4 network, which turns each into a {grid}×{grid} grid of visual features.'**
  String pipelineViews(int views, int size, int grid);

  /// No description provided for @pipelineHead.
  ///
  /// In en, this message translates to:
  /// **'A classifier scores all {count} species. The scores are calibrated, so a percentage means what it says, and averaged over the views.'**
  String pipelineHead(int count);

  /// No description provided for @pipelineGatePass.
  ///
  /// In en, this message translates to:
  /// **'Mushroom check passed (score {score}, needs {threshold}).'**
  String pipelineGatePass(String score, String threshold);

  /// No description provided for @pipelineGateFail.
  ///
  /// In en, this message translates to:
  /// **'Mushroom check failed (score {score}, needs {threshold}).'**
  String pipelineGateFail(String score, String threshold);

  /// No description provided for @pipelineSet.
  ///
  /// In en, this message translates to:
  /// **'Species are added to the list until it holds the true species about {percent}% of the time: {count} here.'**
  String pipelineSet(int percent, int count);

  /// No description provided for @pipelineSafety.
  ///
  /// In en, this message translates to:
  /// **'If any species in the list is poisonous, the red warning comes first. An orange caution follows for genera with deadly species and for known dangerous lookalikes.'**
  String get pipelineSafety;

  /// No description provided for @pipelinePhotos.
  ///
  /// In en, this message translates to:
  /// **'{count} photos of this mushroom are combined; their views are averaged.'**
  String pipelinePhotos(int count);

  /// No description provided for @pipelineMonth.
  ///
  /// In en, this message translates to:
  /// **'Season: species that are often found in {month} get a small boost (learned from the dates of the training photos).'**
  String pipelineMonth(String month);

  /// No description provided for @addPhotoTitle.
  ///
  /// In en, this message translates to:
  /// **'Add photo {next} of {max}'**
  String addPhotoTitle(int next, int max);

  /// No description provided for @addPhotoHint.
  ///
  /// In en, this message translates to:
  /// **'The underside (gills or pores) or the stem of the same mushroom makes the answer much more reliable.'**
  String get addPhotoHint;

  /// No description provided for @addPhotoFailed.
  ///
  /// In en, this message translates to:
  /// **'The added photo could not be read; the result is unchanged.'**
  String get addPhotoFailed;

  /// No description provided for @photosCombined.
  ///
  /// In en, this message translates to:
  /// **'{count} photos combined'**
  String photosCombined(int count);
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['en', 'tr'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'tr':
      return AppLocalizationsTr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
