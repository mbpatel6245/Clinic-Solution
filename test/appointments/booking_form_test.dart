import 'package:clinic_solution/core/platform/public_booking_client.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/features/public_site/data/public_clinic_repository.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:clinic_solution/ui/views/home/appointment/tab_appointments.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoAuth implements ClinicAuth {
  @override
  User? get currentUser => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a new booking shows the confirmation before closing', (
    tester,
  ) async {
    ClinicAuth.instance = _NoAuth();
    addTearDown(ClinicAuth.resetForTesting);
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    AppointmentModel? saved;
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<bool>(
              context: context,
              builder: (_) => bookingFormForTesting(
                clinicId: 'c1',
                doctors: const [PublicDoctor(id: 'd1', name: 'Dr Mehta')],
                submit: (appointment) async => saved = appointment,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Confirm booking'));
    await tester.pumpAndSettle();
    expect(saved, isNull, reason: 'name and phone are required');

    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Asha Patel');
    await tester.enterText(fields.at(1), '9800000000');
    await tester.tap(find.text('Follow-up'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm booking'));
    await tester.pumpAndSettle();

    expect(saved?.patientName, 'Asha Patel');
    expect(saved?.reason, 'Follow-up');
    expect(find.byKey(const ValueKey('booking-confirmation')), findsOneWidget);
    expect(find.text('Before you arrive'), findsOneWidget);
    expect(result, isNull);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('a taken time asks the patient to choose another', (
    tester,
  ) async {
    ClinicAuth.instance = _NoAuth();
    addTearDown(ClinicAuth.resetForTesting);
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: bookingFormForTesting(
            clinicId: 'c1',
            doctors: const [],
            submit: (_) async =>
                throw const PublicBookingFailure('already-exists', ''),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Asha Patel');
    await tester.enterText(fields.at(1), '9811122233');
    await tester.tap(find.text('Follow-up'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Confirm booking'));
    await tester.tap(find.text('Confirm booking'));
    await tester.pumpAndSettle();
    expect(
      find.text('That time is already booked. Please choose another time.'),
      findsOneWidget,
    );
  });
}
