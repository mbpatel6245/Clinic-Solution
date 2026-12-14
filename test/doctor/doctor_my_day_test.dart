import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/features/doctor/presentation/doctor_my_day.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../visual/review_fixtures.dart';
import '../visual/visual_harness.dart';

void main() {
  testWidgets('lists only this doctor and starts the next consultation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1512, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final other = AppointmentModel(
      id: 'other',
      patientName: 'Other doctor patient',
      phone: '',
      patientId: 'MDF-9999',
      scheduledAt: DateTime(2026, 10, 20, 12),
      status: 'confirmed',
      practitionerId: 'dr-2',
    );
    AppointmentModel? started;
    await tester.pumpWidget(
      reviewApp(
        Scaffold(
          body: DoctorMyDay(
            appointments: [...reviewAppointments(), other],
            clinic: reviewClinic,
            available: AppFeature.values.toSet(),
            onOpen: (_) {},
            onStartConsultation: (a) => started = a,
            doctorId: 'dr-1',
            now: reviewNow,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Your day, focused on care.'), findsOneWidget);
    expect(find.text('Other doctor patient'), findsNothing);
    expect(find.text('All 8'), findsOneWidget);
    await tester.tap(find.byKey(const Key('doctor-start-consultation')));
    expect(started?.patientName, 'Priya Sharma');
  });

  testWidgets('hides the next patient card when nobody is waiting', (
    tester,
  ) async {
    await tester.pumpWidget(
      reviewApp(
        Scaffold(
          body: DoctorMyDay(
            appointments: const [],
            clinic: reviewClinic,
            available: const {AppFeature.dashboard},
            onOpen: (_) {},
            now: reviewNow,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('doctor-next-patient')), findsNothing);
    expect(find.text('No appointments assigned to you today.'), findsOneWidget);
  });
}
