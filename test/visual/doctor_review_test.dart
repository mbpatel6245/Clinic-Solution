import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/doctor/presentation/doctor_my_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'review_fixtures.dart';
import 'visual_harness.dart';

void main() {
  testWidgets('19 doctor my day', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '19-my-day-${width.toInt()}',
        reviewApp(
          Scaffold(
            body: DoctorMyDay(
              appointments: reviewAppointments(),
              clinic: reviewClinic,
              available: AppFeature.values.toSet(),
              onOpen: (_) {},
              onStartConsultation: (_) {},
              doctorId: 'dr-1',
              displayName: 'Dr. Ananya Mehta',
              now: reviewNow,
            ),
          ),
        ),
        width: width,
        height: width > 500 ? 1300 : 2400,
      );
    }
  });
}
