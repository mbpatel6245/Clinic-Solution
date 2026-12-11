import 'label_catalog.g.dart';

/// Looks up workspace copy by `namespace.key` for a language code.
/// Falls back to English, then to the key, so a missing translation never
/// breaks a screen.
abstract final class LabelCatalog {
  static String text(String namespace, String key, String language) {
    final id = '$namespace.$key';
    return labelCatalog[language]?[id] ?? labelCatalog['en']?[id] ?? key;
  }

  static bool has(String namespace, String key) =>
      labelCatalog['en']?.containsKey('$namespace.$key') ?? false;
}
