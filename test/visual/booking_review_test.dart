import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/features/public_site/data/public_clinic_repository.dart';
import 'package:clinic_solution/ui/views/home/appointment/tab_appointments.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

class _NoAuth implements ClinicAuth {
  @override
  User? get currentUser => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('15 and 16 booking', (tester) async {
    ClinicAuth.instance = _NoAuth();
    addTearDown(ClinicAuth.resetForTesting);
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    const doctors = [
      PublicDoctor(id: 'd1', name: 'Dr. Ananya Mehta', specialty: 'Physician'),
    ];
    Widget opener() => reviewApp(
      Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => showDialog<bool>(
              context: context,
              builder: (_) => bookingFormForTesting(
                clinicId: 'c1',
                doctors: doctors,
                submit: (_) async {},
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    Future<void> fill(WidgetTester tester) async {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Rajesh Kumar');
      await tester.enterText(fields.at(1), '9845023167');
      await tester.tap(find.text('Follow-up'));
    }

    for (final width in [1512.0, 390.0]) {
      final height = width > 500 ? 1100.0 : 2200.0;
      await captureScreen(
        tester,
        '15-booking-${width.toInt()}',
        opener(),
        width: width,
        height: height,
        beforeCapture: fill,
      );
      await captureScreen(
        tester,
        '16-booking-confirmed-${width.toInt()}',
        opener(),
        width: width,
        height: height,
        beforeCapture: (tester) async {
          await fill(tester);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Confirm booking'));
        },
      );
    }
  });
}
