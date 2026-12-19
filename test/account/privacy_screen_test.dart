import 'package:clinic_solution/features/account/presentation/privacy_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final (screen, title, sections)
      in <(Widget, String, List<LegalSection>)>[
        (const PrivacyScreen(), 'Privacy policy', privacySections),
        (const TermsScreen(), 'Terms of service', termsSections),
        (const RefundScreen(), 'Cancellation and refunds', refundSections),
        (
          const DeleteAccountInfoScreen(),
          'Delete your Uvilo account',
          deleteAccountSections,
        ),
      ]) {
    testWidgets('$title lists every section and links the other pages', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 8000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: screen));
      await tester.pumpAndSettle();
      expect(find.text(title), findsAtLeastNWidgets(1));
      for (final (heading, _) in sections) {
        expect(find.text(heading), findsOneWidget);
      }
      expect(find.textContaining('ORBYTEZA TECH LLP'), findsWidgets);
      expect(
        find.widgetWithText(TextButton, 'Terms of service'),
        findsOneWidget,
      );
    });
  }

  test('the deletion page works without the app', () {
    final body = deleteAccountSections.map((s) => s.$2).join(' ');
    expect(body, contains(privacyContactEmail));
    expect(body, contains('Delete my account'));
  });

  test('the grievance contact defaults to the company inbox', () {
    expect(privacyContactEmail, 'inquiry@orbyteza.com');
  });
}
