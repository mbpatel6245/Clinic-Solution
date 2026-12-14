import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/ui/views/home/revamp/practice_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

void main() {
  testWidgets('practice dashboard', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    final now = DateTime(2026, 10, 20, 10, 30);
    final patients = [
      for (final (i, n) in [
        'Kavita Rao',
        'Arjun Nair',
        'Meera Iyer',
        'Vikram Singh',
      ].indexed)
        PatientModel(
          id: 'p$i',
          firstName: n,
          age: 30 + i,
          gender: 'female',
          createdAt: now,
        ),
    ];
    final appts = [
      for (final (i, p) in patients.indexed)
        AppointmentModel(
          id: 'a$i',
          patientName: p.firstName,
          phone: '',
          patientId: p.id,
          patient: p,
          scheduledAt: DateTime(2026, 10, 20, 9 + i),
          status: i < 2 ? 'completed' : 'confirmed',
          practitionerName: 'Dr. Ananya Mehta',
        ),
    ];
    await captureScreen(
      tester,
      'practice-dashboard',
      reviewApp(
        Scaffold(
          body: PracticeDashboardView(
            patients: patients,
            appointments: appts,
            available: AppFeature.values.toSet(),
            onOpen: (_) {},
            now: now,
            displayName: 'Dr. Ananya Mehta',
          ),
        ),
      ),
    );
  });
}
