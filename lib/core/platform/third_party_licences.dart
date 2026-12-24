import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bundled fonts and icons whose licences ask for their notice to travel with
/// the app. Flutter adds the notices of Dart packages by itself.
const thirdPartyLicences = <String, String>{
  'Inter': 'assets/licences/inter.txt',
  'Lucide': 'assets/licences/lucide.txt',
  'Noto Sans': 'assets/licences/noto-sans.txt',
};

/// Adds the notices to Flutter's licence page. Call once at start-up; the
/// files are only read when someone opens that page.
void registerThirdPartyLicences() {
  LicenseRegistry.addLicense(() async* {
    for (final MapEntry(:key, :value) in thirdPartyLicences.entries) {
      yield LicenseEntryWithLineBreaks([
        key,
      ], await rootBundle.loadString(value));
    }
  });
}
