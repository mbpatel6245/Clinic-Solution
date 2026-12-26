import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/app_languages.dart';
import '../../l10n/catalog/label_catalog.dart';

class LocaleProvider extends ChangeNotifier {
  LocaleProvider({bool restore = true}) {
    if (restore) unawaited(_restore());
  }

  static const _key = 'APP_LANGUAGE';
  Locale _locale = const Locale('en');
  int _request = 0;

  Locale get locale => _locale;

  Future<void> _restore() async {
    try {
      final stored = (await SharedPreferences.getInstance()).getString(_key);
      if (stored != null && _request == 0) {
        await _apply(AppLanguages.normalize(stored), ++_request);
      }
    } catch (error) {
      debugPrint('Saved language could not be read: $error');
    }
  }

  /// Switches the interface language. Every language except English waits
  /// for its font and texts, so the first frame never shows empty boxes. The choice is remembered on this device.
  Future<void> setLocale(Locale locale) async {
    final code = AppLanguages.normalize(locale.languageCode);
    final request = ++_request;
    final applied = _apply(code, request);
    try {
      await (await SharedPreferences.getInstance()).setString(_key, code);
    } catch (error) {
      debugPrint('Language choice could not be saved: $error');
    }
    await applied;
  }

  Future<void> _apply(String code, int request) async {
    if (code != 'en') {
      await Future.wait([
        LabelCatalog.load(code),
        AppLanguages.ensureFont(code).catchError((Object error) {
          debugPrint('Font for $code could not load: $error');
        }),
      ]);
    }
    // A later choice wins if the user switches again while a font loads.
    if (request != _request || _locale.languageCode == code) return;
    _locale = Locale(code);
    notifyListeners();
  }
}
