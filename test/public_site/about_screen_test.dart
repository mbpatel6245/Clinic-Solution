import 'package:clinic_solution/core/design/clinic_brand.dart';
import 'package:clinic_solution/features/public_site/presentation/about_screen.dart';
import 'package:clinic_solution/features/public_site/presentation/system_pages.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:clinic_solution/core/platform/third_party_licences.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child, double width) async {
    tester.view.physicalSize = Size(width, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: child));
    await tester.pumpAndSettle();
  }

  for (final width in [360.0, 1400.0]) {
    testWidgets('about page names Orbyteza and the support inbox at $width', (
      tester,
    ) async {
      final opened = <Uri>[];
      await pump(
        tester,
        AboutScreen(
          opener: (uri) async {
            opened.add(uri);
            return true;
          },
        ),
        width,
      );
      expect(find.text(ClinicBrand.company), findsOneWidget);
      expect(find.text('About Orbyteza'), findsOneWidget);
      expect(find.text(ClinicBrand.supportEmail), findsWidgets);
      expect(find.text(ClinicBrand.inquiryEmail), findsWidgets);
      final error = tester.takeException();
      expect(error, isNull, reason: '$error');

      await tester.tap(find.text('Send email').first);
      await tester.pumpAndSettle();
      await expectAccessible(tester);
      expect(opened.single.scheme, 'mailto');
      expect(opened.single.path, 'support@uvilo.in');
    });
  }

  testWidgets('about page is shown in Gujarati with the company name', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('gu'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const AboutScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    expect(find.text('Orbyteza વિશે'), findsOneWidget);
    expect(
      find.textContaining('Orbyteza Tech LLP દ્વારા', findRichText: true),
      findsWidgets,
    );
  });

  testWidgets('contact form sends product support to the support inbox', (
    tester,
  ) async {
    final opened = <Uri>[];
    await pump(
      tester,
      ContactScreen(
        opener: (uri) async {
          opened.add(uri);
          return true;
        },
      ),
      1400,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Your name'),
      'Asha',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'asha@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Message'),
      'Cannot sign in.',
    );
    await tester.tap(find.byType(Checkbox));
    await tester.tap(find.text('Open in my email app'));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    expect(opened.single.path, ClinicBrand.supportEmail);
  });

  test('bundled fonts and icons add their licence notices', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    registerThirdPartyLicences();
    final notices = <String, String>{};
    await for (final entry in LicenseRegistry.licenses) {
      for (final name in entry.packages) {
        if (thirdPartyLicences.containsKey(name)) {
          notices[name] = entry.paragraphs.map((p) => p.text).join('\n');
        }
      }
    }
    expect(notices.keys, containsAll(thirdPartyLicences.keys));
    expect(notices['Inter'], contains('SIL Open Font License'));
    expect(notices['Lucide'], contains('Cole Bemis'));
    expect(notices['Noto Sans'], contains('notofonts/gujarati'));
  });

  testWidgets('about page opens the licences page', (tester) async {
    await pump(tester, const AboutScreen(), 360);
    await tester.ensureVisible(find.text('Open source licences'));
    await tester.tap(find.text('Open source licences'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LicensePage), findsOneWidget);
  });
}
