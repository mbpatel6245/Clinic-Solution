import 'package:flutter/widgets.dart';
import '../../l10n/catalog/label_catalog.dart';

/// Copy for the new workspace. Kept in one place so all three supported
/// languages ship together, including navigation and empty/error states.
class RevampLabels {
  RevampLabels(this.language);
  final String language;
  factory RevampLabels.of(BuildContext context) =>
      RevampLabels(Localizations.localeOf(context).languageCode);

  String text(String key) {
    assert(
      LabelCatalog.has('revamp', key),
      'Missing workspace translation: $key',
    );
    return LabelCatalog.text('revamp', key, language);
  }

  /// An appointment status as people say it, never the stored code.
  String appointmentStatus(String status) {
    final key = switch (status) {
      'booked' || 'pending' => 'scheduled',
      'confirmed' => 'live',
      'no_show' => 'noShow',
      _ => status,
    };
    return LabelCatalog.has('revamp', key) ? text(key) : status;
  }
}
