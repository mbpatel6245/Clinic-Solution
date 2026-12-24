import 'package:clinic_solution/features/public_site/presentation/system_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: child));
    await tester.pumpAndSettle();
  }

  testWidgets('page not found offers safe routes only', (tester) async {
    await pump(tester, const NotFoundScreen());
    expect(find.text('404'), findsOneWidget);
    expect(find.text('Page not found'), findsOneWidget);
    expect(find.text('Find a doctor'), findsWidgets);
  });

  testWidgets('contact form checks fields, then opens a mail draft', (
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
    );
    await tester.tap(find.text('Open in my email app'));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    expect(opened, isEmpty);
    expect(find.text('Required'), findsWidgets);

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
      'Cannot find my clinic.',
    );
    await tester.tap(find.text('Open in my email app'));
    await tester.pumpAndSettle();
    expect(opened, isEmpty, reason: 'the review box is not ticked yet');

    await tester.tap(find.byType(Checkbox));
    await tester.tap(find.text('Open in my email app'));
    await tester.pumpAndSettle();
    expect(opened, hasLength(1));
    final uri = opened.single;
    expect(uri.scheme, 'mailto');
    expect(uri.queryParameters['subject'], 'Uvilo: Product support');
    expect(uri.queryParameters['body'], contains('Cannot find my clinic.'));
    expect(find.textContaining('Your email app opened'), findsOneWidget);
  });
}
