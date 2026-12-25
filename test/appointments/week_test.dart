import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/appointments/presentation/operational_week.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AppointmentModel _visit(String name, int hour) => AppointmentModel(
  id: name,
  patientId: name,
  patientName: name,
  phone: '',
  scheduledAt: DateTime.utc(2026, 12, 26, hour),
  reason: '',
);

void main() {
  testWidgets('the week shows the chosen day, its visits in time order', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OperationalWeek(
              clinic: const ClinicProfile(id: 'c', name: 'Clinic'),
              day: DateTime(2026, 12, 26),
              items: [_visit('Late', 9), _visit('Early', 4), _visit('Noon', 7)],
              onDay: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    double top(String name) => tester.getTopLeft(find.text(name)).dy;
    expect(top('Early'), lessThan(top('Noon')));
    expect(top('Noon'), lessThan(top('Late')));
    // Saturday is the last working day, so it starts off the right edge.
    expect(tester.getTopRight(find.text('Early')).dx, lessThan(500));
  });
}
