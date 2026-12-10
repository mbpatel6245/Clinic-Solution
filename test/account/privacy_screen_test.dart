import 'package:clinic_solution/features/account/presentation/privacy_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the privacy notice lists every section', (tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: PrivacyScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Privacy policy'), findsOneWidget);
    for (final (title, _) in privacySections) {
      expect(find.text(title), findsOneWidget);
    }
  });
}
