import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/features/appointments/data/operational_repository.dart';
import 'package:clinic_solution/features/appointments/presentation/operational_schedule.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'review_fixtures.dart';
import 'visual_harness.dart';

class _Repository implements OperationalRepository {
  @override
  Future<List<Practitioner>> practitioners() async => const [
    Practitioner('dr-1', 'Dr. Ananya Mehta'),
  ];
  @override
  Stream<List<AppointmentModel>> appointments({String? doctorId}) =>
      Stream.value(reviewAppointments());
  @override
  Future<void> command(Map<String, Object?> input) async {}
  @override
  String newOperationId() => 'review';
}

void main() {
  testWidgets('38 doctor calendar', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '38-calendar-${width.toInt()}',
        reviewApp(
          Scaffold(
            body: OperationalScheduleView(
              clinic: reviewClinic,
              repository: _Repository(),
              patients: Stream.value(reviewPatients()),
              ownDoctorId: 'dr-1',
            ),
          ),
        ),
        width: width,
        height: width > 500 ? 1500 : 3000,
      );
    }
  });
}
