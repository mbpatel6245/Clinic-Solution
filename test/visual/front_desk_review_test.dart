import 'package:clinic_solution/features/front_desk/presentation/front_desk_queue.dart';
import 'package:clinic_solution/features/patients/presentation/patient_directory_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'review_fixtures.dart';
import 'review_providers.dart';
import 'visual_harness.dart';

void main() {
  testWidgets('area C front desk screens', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    final screens = <String, Widget>{
      '05-directory': PatientDirectoryView(
        patients: reviewPatients(),
        appointments: reviewAppointments(),
        onOpen: (_) {},
        onRegister: () {},
      ),
      '20-queue': FrontDeskQueue(
        items: reviewAppointments(),
        onAction: (_, _) async {},
        onRegister: () {},
        clinic: reviewClinic,
        now: reviewNow,
      ),
    };
    for (final entry in screens.entries) {
      for (final width in [1512.0, 390.0]) {
        await captureScreen(
          tester,
          '${entry.key}-${width.toInt()}',
          withReviewProviders(reviewApp(Scaffold(body: entry.value))),
          width: width,
          height: width > 500 ? 1200 : 2400,
        );
      }
    }
  });
}
