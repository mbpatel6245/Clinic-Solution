import 'package:flutter/widgets.dart';

import 'catalog/label_catalog.dart';

/// Catalog lookup for screens: `context.tr('admin', 'clinicSetup')`.
/// Reading the locale registers a dependency, so the widget rebuilds when
/// the language changes.
extension CatalogText on BuildContext {
  String tr(String namespace, String key) => LabelCatalog.text(
    namespace,
    key,
    Localizations.localeOf(this).languageCode,
  );
}
