import 'package:clinic_solution/data/datasources/patient_intake.dart';
import 'package:clinic_solution/ui/views/home/revamp/patient_entry_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'review_fixtures.dart';
import 'visual_harness.dart';

void main() {
  testWidgets('06 register a patient', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '06-register-${width.toInt()}',
        reviewApp(
          Scaffold(
            body: PatientEntryDialog(
              patients: () => Stream.value(reviewPatients()),
              newPatientId: () => 'new',
              newAppointmentId: () => 'new-appointment',
              onSubmit: (_) async => throw const PatientEntryException('x'),
            ),
          ),
        ),
        width: width,
        height: width > 500 ? 1100 : 1600,
      );
    }
  });
}
