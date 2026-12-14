import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/features/front_desk/presentation/no_show_review.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('no-show needs a reason and confirmation and keeps the contact', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? result = 'unset';
    final visit = AppointmentModel(
      id: 'a1',
      patientName: 'Neha Desai',
      phone: '',
      scheduledAt: DateTime(2026, 10, 20, 12),
      practitionerName: 'Dr. Ananya Mehta',
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await reviewNoShow(
              context,
              appointment: visit,
              changes: ChangeNotifier(),
              authorized: () => true,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Review late arrival or no-show'), findsOneWidget);
    final record = find.widgetWithText(FilledButton, 'Record no-show');
    expect(tester.widget<FilledButton>(record).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('no-show-reason')),
      'Did not arrive by review time',
    );
    await tester.enterText(
      find.byKey(const ValueKey('no-show-contact')),
      'Called mobile, no answer',
    );
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(record);
    await tester.pumpAndSettle();
    expect(
      result,
      'Did not arrive by review time · Contact attempt: Called mobile, no answer',
    );
  });
}
