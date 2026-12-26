import 'package:clinic_solution/core/utils/locale_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('locale changes without rebuilding the application services', () async {
    final localeProvider = LocaleProvider();

    expect(localeProvider.locale.languageCode, 'en');

    await localeProvider.setLocale(const Locale('hi'));
    expect(localeProvider.locale.languageCode, 'hi');

    await localeProvider.setLocale(const Locale('gu'));
    expect(localeProvider.locale.languageCode, 'gu');
  });
}
