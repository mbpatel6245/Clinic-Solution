import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'label_catalog.g.dart'
    if (dart.library.js_interop) 'label_catalog_web.g.dart';

/// Looks up workspace copy by `namespace.key` for a language code.
/// Falls back to English, then to the key, so a missing translation never
/// breaks a screen.
///
/// The website starts with English only, to open faster. There, [load] must
/// finish before another language is shown or printed.
abstract final class LabelCatalog {
  static final _loaded = <String, Map<String, String>>{};

  static String text(String namespace, String key, String language) {
    final id = '$namespace.$key';
    return (labelCatalog[language] ?? _loaded[language])?[id] ??
        labelCatalog['en']?[id] ??
        key;
  }

  static bool has(String namespace, String key) =>
      labelCatalog['en']?.containsKey('$namespace.$key') ?? false;

  /// Makes [language] ready. Without a connection the text stays English, and
  /// the next call tries again. Installed apps already hold every language.
  static Future<void> load(String language) async {
    if (labelCatalog.containsKey(language) || _loaded.containsKey(language)) {
      return;
    }
    try {
      final source = await rootBundle.loadString(
        'lib/l10n/catalog/$language.json',
        cache: false,
      );
      _loaded[language] = Map<String, String>.from(jsonDecode(source) as Map);
    } catch (error) {
      debugPrint('Texts for $language could not load: $error');
    }
  }
}
