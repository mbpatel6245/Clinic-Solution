import 'package:flutter/services.dart';

/// One supported interface language.
class AppLanguage {
  const AppLanguage({
    required this.code,
    required this.nativeName,
    required this.englishName,
    required this.fontFamily,
    this.fontAsset,
  });

  /// ISO 639-1 code used for Flutter locales, ARB files and the label catalog.
  final String code;
  final String nativeName;
  final String englishName;

  /// Font family that shapes this language's script.
  final String fontFamily;

  /// Asset loaded on first use. Null when the family is declared in pubspec
  /// (only Inter, so the first page does not wait for the other fonts).
  final String? fontAsset;
}

/// The single list of languages the app supports. Add a language here, add its
/// `lib/l10n/intl_<code>.arb` and `lib/l10n/catalog/<code>.json`, then run
/// `flutter gen-l10n` and `dart run tool/gen_label_catalog.dart`.
abstract final class AppLanguages {
  static const all = <AppLanguage>[
    AppLanguage(
      code: 'en',
      nativeName: 'English',
      englishName: 'English',
      fontFamily: 'Inter',
    ),
    AppLanguage(
      code: 'hi',
      nativeName: 'हिन्दी',
      englishName: 'Hindi',
      fontFamily: 'Noto Sans Devanagari',
      fontAsset: 'assets/fonts/NotoSansDevanagari.ttf',
    ),
    AppLanguage(
      code: 'gu',
      nativeName: 'ગુજરાતી',
      englishName: 'Gujarati',
      fontFamily: 'Noto Sans Gujarati',
      fontAsset: 'assets/fonts/NotoSansGujarati.ttf',
    ),
    AppLanguage(
      code: 'mr',
      nativeName: 'मराठी',
      englishName: 'Marathi',
      fontFamily: 'Noto Sans Devanagari',
      fontAsset: 'assets/fonts/NotoSansDevanagari.ttf',
    ),
    AppLanguage(
      code: 'bn',
      nativeName: 'বাংলা',
      englishName: 'Bengali',
      fontFamily: 'Noto Sans Bengali',
      fontAsset: 'assets/fonts/indic/NotoSansBengali.ttf',
    ),
    AppLanguage(
      code: 'ta',
      nativeName: 'தமிழ்',
      englishName: 'Tamil',
      fontFamily: 'Noto Sans Tamil',
      fontAsset: 'assets/fonts/indic/NotoSansTamil.ttf',
    ),
    AppLanguage(
      code: 'te',
      nativeName: 'తెలుగు',
      englishName: 'Telugu',
      fontFamily: 'Noto Sans Telugu',
      fontAsset: 'assets/fonts/indic/NotoSansTelugu.ttf',
    ),
    AppLanguage(
      code: 'kn',
      nativeName: 'ಕನ್ನಡ',
      englishName: 'Kannada',
      fontFamily: 'Noto Sans Kannada',
      fontAsset: 'assets/fonts/indic/NotoSansKannada.ttf',
    ),
    AppLanguage(
      code: 'ml',
      nativeName: 'മലയാളം',
      englishName: 'Malayalam',
      fontFamily: 'Noto Sans Malayalam',
      fontAsset: 'assets/fonts/indic/NotoSansMalayalam.ttf',
    ),
    AppLanguage(
      code: 'pa',
      nativeName: 'ਪੰਜਾਬੀ',
      englishName: 'Punjabi',
      fontFamily: 'Noto Sans Gurmukhi',
      fontAsset: 'assets/fonts/indic/NotoSansGurmukhi.ttf',
    ),
    AppLanguage(
      code: 'or',
      nativeName: 'ଓଡ଼ିଆ',
      englishName: 'Odia',
      fontFamily: 'Noto Sans Oriya',
      fontAsset: 'assets/fonts/indic/NotoSansOriya.ttf',
    ),
    AppLanguage(
      code: 'as',
      nativeName: 'অসমীয়া',
      englishName: 'Assamese',
      fontFamily: 'Noto Sans Bengali',
      fontAsset: 'assets/fonts/indic/NotoSansBengali.ttf',
    ),
  ];

  static final codes = [for (final language in all) language.code];

  static AppLanguage of(String code) => all.firstWhere(
    (language) => language.code == code,
    orElse: () => all.first,
  );

  static bool supports(String code) => codes.contains(code);

  /// Code to use for a stored or requested value; unknown values become English.
  static String normalize(String? code) =>
      code != null && supports(code) ? code : 'en';

  /// Every script family, so mixed-language text (a Tamil name in an English
  /// screen) still renders once that font has been loaded.
  static final fallbackFamilies = <String>{
    'Noto Sans',
    for (final language in all) language.fontFamily,
  }.where((family) => family != 'Inter').toList();

  /// Font file for a language's script, for documents that load fonts
  /// themselves (prescription PDFs).
  static String scriptAsset(String code) =>
      of(code).fontAsset ?? 'assets/fonts/NotoSansRegular.ttf';

  static final _loaded = <String, Future<void>>{};

  /// Loads a language's script font the first time it is needed, with the
  /// Latin letters that go with it. English needs neither.
  static Future<void> ensureFont(String code, {AssetBundle? bundle}) async {
    final language = of(code);
    final asset = language.fontAsset;
    if (asset == null) return;
    await Future.wait([
      _loadFamily(language.fontFamily, [asset], bundle),
      _loadLatin(bundle),
    ]);
  }

  /// Fonts for names and notes written in another script than the chosen
  /// language. Call after the first page is shown.
  static Future<void> loadCommonFonts() async {
    await ensureFont('hi');
    await ensureFont('gu');
  }

  static Future<void> _loadLatin(AssetBundle? bundle) =>
      _loadFamily('Noto Sans', const [
        'assets/fonts/NotoSansRegular.ttf',
        'assets/fonts/NotoSansSemiBold.ttf',
        'assets/fonts/NotoSansBold.ttf',
      ], bundle);

  static Future<void> _loadFamily(
    String family,
    List<String> assets,
    AssetBundle? bundle,
  ) => _loaded[family] ??= () async {
    try {
      final loader = FontLoader(family);
      for (final asset in assets) {
        loader.addFont((bundle ?? rootBundle).load(asset));
      }
      await loader.load();
    } catch (_) {
      _loaded.remove(family); // Try again next time.
      rethrow;
    }
  }();
}
