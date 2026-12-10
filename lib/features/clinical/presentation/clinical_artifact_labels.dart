import 'package:flutter/widgets.dart';
import '../../../l10n/catalog/label_catalog.dart';

class ArtifactLabels {
  const ArtifactLabels(this.language);
  final String language;
  factory ArtifactLabels.of(BuildContext context) =>
      ArtifactLabels(Localizations.localeOf(context).languageCode);
  String call(String key) => LabelCatalog.text('artifacts', key, language);
}
