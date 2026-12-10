import 'package:flutter/widgets.dart';
import '../../../l10n/catalog/label_catalog.dart';

class PatientLabels {
  const PatientLabels(this.language);
  final String language;
  factory PatientLabels.of(BuildContext context) =>
      PatientLabels(Localizations.localeOf(context).languageCode);
  String call(String key) => LabelCatalog.text('patients', key, language);
}
