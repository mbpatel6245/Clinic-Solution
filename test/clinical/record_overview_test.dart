import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/clinical/presentation/clinical_record_overview.dart';
import 'package:clinic_solution/ui/views/home/revamp/patient_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../visual/review_fixtures.dart';
import '../visual/visual_harness.dart';

void main() {
  test('reads common vitals from free text and ignores the rest', () {
    final vitals = parseVitals('BP 128/82, Pulse 76, Wt 78.4 kg, SpO2 98');
    expect(vitals.map((v) => (v.key, v.value)).toList(), [
      ('bloodPressure', '128/82'),
      ('heartRate', '76'),
      ('weight', '78.4'),
      ('spo2', '98'),
    ]);
    expect(parseVitals('Patient comfortable'), isEmpty);
  });

  test('clinics use the new flows unless a flag is set to false', () {
    final standard = ClinicProfile.fromMap({'name': 'A'}, 'a');
    expect(standard.operationalV2, isTrue);
    expect(standard.clinicalV3, isTrue);
    expect(standard.clinicalArtifactsV1, isTrue);
    final legacy = ClinicProfile.fromMap({
      'operational_v2': false,
      'clinical_v3': false,
      'clinical_artifacts_v1': false,
    }, 'b');
    expect(legacy.operationalV2, isFalse);
    expect(legacy.clinicalV3, isFalse);
    expect(legacy.clinicalArtifactsV1, isFalse);
  });

  testWidgets('overview shows this patient\'s visits and medicines only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final other = reviewPatients()[1];
    await tester.pumpWidget(
      reviewApp(
        PatientWorkspaceView(
          patient: reviewPatients().first,
          visits: [
            ...reviewVisits(),
            PrescriptionModel(
              id: 'other',
              patient: other,
              diagnoses: const ['Other person'],
              visitDate: reviewNow,
            ),
          ],
          consultation: const Text('consultation form'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Kavita Rao'), findsOneWidget);
    expect(find.text('Metformin 500 mg'), findsOneWidget);
    expect(find.text('Other person'), findsNothing);
    expect(find.textContaining('128/82', findRichText: true), findsOneWidget);
    await tester.tap(find.byKey(const Key('record-start-consultation')));
    await tester.pumpAndSettle();
    expect(find.text('consultation form'), findsOneWidget);
  });
}
