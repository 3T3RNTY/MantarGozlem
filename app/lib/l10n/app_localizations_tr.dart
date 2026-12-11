// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Turkish (`tr`).
class AppLocalizationsTr extends AppLocalizations {
  AppLocalizationsTr([String locale = 'tr']) : super(locale);

  @override
  String get navIdentify => 'Tanımla';

  @override
  String get navSpecies => 'Türler';

  @override
  String get navAbout => 'Hakkında';

  @override
  String get identifyTitle => 'Tanımla';

  @override
  String get newPhoto => 'Yeni fotoğraf';

  @override
  String get startHeadline => 'Bir mantarın fotoğrafını çekin';

  @override
  String get startHint =>
      'Mantar kareyi doldursun; net ve gün ışığında olsun. Şapkayı ve mümkünse lamelleri ve sapı gösterin. Her şey telefonunuzda çalışır - internet gerekmez.';

  @override
  String get noModelStart =>
      'Bu sürümde henüz tanımlama modeli yüklü değil. Fotoğraflar yalnızca netlik ve pozlama açısından kontrol edilir.';

  @override
  String get noModel => 'Bu sürümde henüz tanımlama modeli yüklü değil.';

  @override
  String get takePhoto => 'Fotoğraf çek';

  @override
  String get chooseFromGallery => 'Galeriden seç';

  @override
  String get errorUnreadable => 'Bu görüntü okunamadı.';

  @override
  String errorFailed(String error) {
    return 'Tanımlama başarısız oldu: $error';
  }

  @override
  String get qualityBlurry => 'Fotoğraf bulanık görünüyor';

  @override
  String get qualityDark => 'Fotoğraf çok karanlık';

  @override
  String get qualityBright => 'Fotoğraf aşırı pozlanmış';

  @override
  String get qualityHint => 'Sonuçlar güvenilir olmayabilir - başka bir fotoğraf deneyin.';

  @override
  String get showClosestAnyway => 'Yine de en yakın mantar eşleşmelerini göster';

  @override
  String get verdictSingle => 'En olası tür';

  @override
  String get verdictSingleSub => 'Başka türler de mümkün.';

  @override
  String verdictPossible(int count) {
    return 'Olası türler ($count)';
  }

  @override
  String verdictPossibleSub(int percent) {
    return 'Doğru tür yaklaşık %$percent oranında bu listede yer alır.';
  }

  @override
  String verdictGenus(String genus) {
    return 'Muhtemelen bir $genus türü';
  }

  @override
  String verdictGenusSub(int percent) {
    return 'Model tür konusunda emin değil (cins için %$percent güven).';
  }

  @override
  String get verdictNotMushroom => 'Bu bir mantara benzemiyor';

  @override
  String get verdictNotMushroomSub =>
      'Mantarsa daha yakından, net ve yandan çekin; şapka ve sap görünsün.';

  @override
  String get verdictUnknown => 'Emin değil';

  @override
  String get verdictUnknownSub =>
      'Bu bir mantar olmayabilir ya da tür modelde yok. En yakın eşleşmeler aşağıda.';

  @override
  String genusTotal(String genus, int percent) {
    return 'Tüm $genus türleri birlikte: %$percent.';
  }

  @override
  String get otherPossibilities => 'Diğer olasılıklar';

  @override
  String get closestMatches => 'En yakın eşleşmeler';

  @override
  String get whyButton => 'Neden bu sonuç?';

  @override
  String get edibilityDeadly => 'Ölümcül';

  @override
  String get edibilityPoisonous => 'Zehirli';

  @override
  String get edibilityPsychoactive => 'Psikoaktif';

  @override
  String get edibilityCaution => 'Dikkat';

  @override
  String get edibilityInedible => 'Yenmez';

  @override
  String get edibilityEdibleCooked => 'Yalnızca pişince yenir';

  @override
  String get edibilityEdible => 'Yenilebilir olduğu bildirilmiş';

  @override
  String get edibilityUnknown => 'Yenilebilirliği bilinmiyor';

  @override
  String get edibilityUnknownBadge => 'Yenilebilirliği bilinmiyor – yemeyin';

  @override
  String get toxicTitle => 'Zehirli olabilir';

  @override
  String toxicBody(String names) {
    return 'Bu mantar şunlardan biri olabilir: $names. Yemeyin.';
  }

  @override
  String get cautionTitle => 'Ekstra dikkat';

  @override
  String cautionGenus(String genus) {
    return '$genus: bu cins ölümcül türler içerir ve türleri fotoğraftan ayırt etmek zordur.';
  }

  @override
  String cautionLookalike(String species, String lookalike) {
    return '$species, zehirli $lookalike ile kolayca karıştırılır.';
  }

  @override
  String get disclaimer =>
      'Hiçbir yabani mantarı bu uygulamaya dayanarak yemeyin. Fotoğraftan tanımlama güvenilir değildir ve birçok ölümcül tür yenilebilir türlere benzer. Yerel bir uzmana danışın.';

  @override
  String get speciesTitle => 'Türler';

  @override
  String get searchHint => 'Bilimsel veya yaygın adla ara';

  @override
  String loadError(String error) {
    return 'Türler yüklenemedi: $error';
  }

  @override
  String get noSpeciesFound => 'Tür bulunamadı';

  @override
  String get unknownSpecies => 'Bilinmeyen tür';

  @override
  String get commonnessVeryCommon => 'Çok yaygın';

  @override
  String get commonnessCommon => 'Yaygın';

  @override
  String get commonnessUncommon => 'Az yaygın';

  @override
  String get commonnessRare => 'Nadiren kaydedilmiş';

  @override
  String get wikipediaSource => 'Kaynak: Vikipedi (CC BY-SA)';

  @override
  String get confusedWith => 'Karıştırılabileceği türler';

  @override
  String get learnMore => 'Daha fazla bilgi';

  @override
  String observations(int count) {
    final intl.NumberFormat countNumberFormat = intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return 'Dünya genelinde $countString kayıtlı gözlem (GBIF)';
  }

  @override
  String photoCredit(String author, String licence) {
    return 'Fotoğraf: $author, $licence';
  }

  @override
  String photoCreditNoAuthor(String licence) {
    return 'Fotoğraf: $licence';
  }

  @override
  String get aboutTitle => 'Hakkında';

  @override
  String get aboutTagline => 'Çevrimdışı mantar tanımlama - bir bilgisayarlı görü ders projesi.';

  @override
  String get language => 'Dil';

  @override
  String get languageSystem => 'Sistem';

  @override
  String get howItWorks => 'Nasıl çalışır';

  @override
  String howItWorksBody(int count, int percent) {
    return 'BioCLIP 2 temel modelinden damıtılmış bir MobileNetV4 ağı $count türü tanır. Tek bir cevap yerine, doğru türü yaklaşık %$percent oranında içeren kalibre edilmiş bir olası türler listesi gösterir. Bunlardan biri zehirliyse önce bir uyarı gösterilir.';
  }

  @override
  String get dataCredits => 'Veriler ve katkılar';

  @override
  String get creditsBody =>
      '• Eğitim görüntüleri: FungiTastic / Danish Fungi (CC BY-SA), FGVCx Fungi 2018 (CC BY-NC), iNaturalist 2021 (görüntü başına Creative Commons lisansları)\n• Temel model: BioCLIP 2 (Imageomics)\n• Taksonomi, yaygın adlar, gözlem sayıları: GBIF.org\n• Yenilebilirlik, adlar, benzer türler: Wikidata (CC0), FungiTastic, elle inceleme\n• Açıklamalar: Vikipedi (CC BY-SA 4.0)\n• Görsel özellikler: FungiTastic görüntü açıklamalarından öğrenildi\nYalnızca ticari olmayan kullanım içindir.';

  @override
  String get openSourceLicences => 'Açık kaynak lisansları';

  @override
  String typicalLook(String traits) {
    return 'Tipik görünüm: $traits';
  }

  @override
  String seenMark(String trait) {
    return '$trait ✓';
  }

  @override
  String get whyTitle => 'Neden bu sonuç?';

  @override
  String get whyComputing => 'Fotoğraf inceleniyor…';

  @override
  String get whereLooked => 'Model nereye baktı';

  @override
  String whereLookedHint(String species) {
    return 'Renkli bölgeler en çok etkileyenler: bunlar modelden gizlenince $species konusunda daha az emin olur.';
  }

  @override
  String get compareWith => 'Şununla karşılaştır';

  @override
  String get compareNone => 'Hiçbiri';

  @override
  String contrastHint(String a, String b) {
    return 'Turuncu bölgeler $a, mavi bölgeler $b lehine.';
  }

  @override
  String get heatmapUnavailable => 'Isı haritası için yeni model dosyaları gerekir.';

  @override
  String get seenInPhoto => 'Modelin bu fotoğrafta gördükleri';

  @override
  String get seenInPhotoHint =>
      '430.000 açıklamalı mantar fotoğrafıyla eğitilmiş küçük dedektörler fotoğraftan okur. Yanılabilirler.';

  @override
  String get noTraitsSeen => 'Belirgin bir özellik öne çıkmadı.';

  @override
  String get compareTitle => 'Adaylar nasıl ayrılıyor';

  @override
  String get compareHint =>
      '● türde tipik (eğitim fotoğraflarından), ◐ bazen, ○ nadiren. ✓ fotoğrafınızda görüldü.';

  @override
  String get yourPhoto => 'Fotoğrafınız';

  @override
  String get noDifferences =>
      'Bu adaylar modelin bildiği her özellikte birbirine benziyor - onları yalnızca bir uzmanın baktığı ayrıntılar (koku, spor izi, mikroskop) ayırır.';

  @override
  String get pipelineTitle => 'Cevap nasıl oluştu';

  @override
  String pipelineQuality(int sharpness, int min, int brightness) {
    return 'Görüntü kalitesi: netlik $sharpness ($min altı bulanık), parlaklık $brightness/255.';
  }

  @override
  String pipelineViews(int views, int size, int grid) {
    return 'Fotoğrafın $views görünümü (merkez, ayna, tamamı) $size piksel olarak bir MobileNetV4 ağından geçer; ağ her birini $grid×$grid görsel özellik ızgarasına dönüştürür.';
  }

  @override
  String pipelineHead(int count) {
    return 'Bir sınıflandırıcı $count türün hepsini puanlar. Puanlar, yüzdeler gerçeği yansıtsın diye kalibre edilir ve görünümler üzerinden ortalanır.';
  }

  @override
  String pipelineGatePass(String score, String threshold) {
    return 'Mantar kontrolü geçti (puan $score, gereken $threshold).';
  }

  @override
  String pipelineGateFail(String score, String threshold) {
    return 'Mantar kontrolü geçemedi (puan $score, gereken $threshold).';
  }

  @override
  String pipelineSet(int percent, int count) {
    return 'Liste, doğru türü yaklaşık %$percent oranında içerecek kadar tür eklenerek oluşur: burada $count.';
  }

  @override
  String get pipelineSafety =>
      'Listedeki türlerden biri zehirliyse önce kırmızı uyarı gösterilir. Ölümcül türler içeren cinsler ve bilinen tehlikeli benzerler için ardından turuncu bir uyarı gelir.';

  @override
  String pipelinePhotos(int count) {
    return 'Bu mantarın $count fotoğrafı birlikte değerlendirilir; görünümlerinin ortalaması alınır.';
  }

  @override
  String pipelineMonth(String month) {
    return 'Mevsim: $month ayında sık görülen türler hafifçe öne çıkarılır (eğitim fotoğraflarının tarihlerinden öğrenildi).';
  }

  @override
  String addPhotoTitle(int next, int max) {
    return 'Fotoğraf ekle ($next/$max)';
  }

  @override
  String get addPhotoHint =>
      'Aynı mantarın alt yüzü (lameller veya gözenekler) ya da sapı, cevabı çok daha güvenilir yapar.';

  @override
  String get addPhotoFailed => 'Eklenen fotoğraf okunamadı; sonuç değişmedi.';

  @override
  String photosCombined(int count) {
    return '$count fotoğraf birlikte değerlendirildi';
  }
}
