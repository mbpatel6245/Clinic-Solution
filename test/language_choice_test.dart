import 'package:clinic_solution/core/utils/locale_provider.dart';
import 'package:clinic_solution/l10n/app_languages.dart';
import 'package:clinic_solution/l10n/catalog/label_catalog.dart';
import 'package:clinic_solution/l10n/catalog/label_catalog.g.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('every supported language has generated strings and a catalog', () {
    final generated = AppLocalizations.supportedLocales
        .map((locale) => locale.languageCode)
        .toSet();
    for (final code in AppLanguages.codes) {
      expect(generated, contains(code), reason: 'ARB missing for $code');
      expect(labelCatalog, contains(code), reason: 'catalog missing for $code');
    }
  });

  test('unknown languages fall back to English', () {
    expect(AppLanguages.normalize('xx'), 'en');
    expect(AppLanguages.normalize(null), 'en');
    expect(LabelCatalog.text('rx', 'title', 'xx'), 'Prescription');
    expect(LabelCatalog.text('rx', 'no-such-key', 'hi'), 'no-such-key');
  });

  test(
    'bundled languages switch at once and the choice is remembered',
    () async {
      final provider = LocaleProvider(restore: false);
      final pending = provider.setLocale(const Locale('hi'));
      expect(provider.locale.languageCode, 'hi');
      await pending;
      final restored = LocaleProvider();
      await pumpEventQueue();
      expect(restored.locale.languageCode, 'hi');
    },
  );

  test('every script font asset exists', () async {
    for (final language in AppLanguages.all) {
      final data = await rootBundle.load(
        AppLanguages.scriptAsset(language.code),
      );
      expect(data.lengthInBytes, greaterThan(100000), reason: language.code);
    }
  });
}
