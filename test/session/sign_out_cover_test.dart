import 'package:clinic_solution/core/design/app_theme.dart';
import 'package:clinic_solution/ui/widgets/starting_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility.dart';

void main() {
  testWidgets('covers the open page while signing out and keeps its state', (
    tester,
  ) async {
    final signingOut = ValueNotifier<String?>(null);
    addTearDown(signingOut.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) =>
            SignOutCover(signingOut: signingOut, child: child!),
        home: const Scaffold(
          body: TextField(decoration: InputDecoration(labelText: 'Notes')),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'typed');

    signingOut.value = 'Signing you out…';
    await tester.pump();
    expect(find.text('Signing you out…'), findsOneWidget);
    expect(find.byType(TextField).hitTestable(), findsNothing);
    expect(find.semantics.byLabel('Notes'), findsNothing);
    await expectAccessible(tester);

    signingOut.value = null;
    await tester.pump();
    expect(find.text('Signing you out…'), findsNothing);
    expect(find.text('typed').hitTestable(), findsOneWidget);
  });
}
