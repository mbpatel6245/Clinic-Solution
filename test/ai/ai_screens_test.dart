import 'package:clinic_solution/features/ai/ai_sharing_consent.dart';
import 'dart:typed_data';

import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/workflow_models.dart';
import 'package:clinic_solution/features/access_requests/presentation/restricted_workspace.dart';
import 'package:clinic_solution/features/ai/ai_lab_scan_screen.dart';
import 'package:clinic_solution/features/ai/decision_support_screen.dart';
import 'package:clinic_solution/features/patient_portal/data/patient_portal_repository.dart';
import 'package:clinic_solution/features/patient_portal/presentation/clinical_handoff_page.dart';
import 'package:clinic_solution/features/public_site/presentation/system_pages.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility.dart';

class _Unused implements ClinicStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo extends PatientPortalRepository {
  _Repo(PortalCommand command)
    : super('c1', store: _Unused(), command: command);
  @override
  String newOperationId() => 'op1';
}

const _patient = PatientModel(
  id: 'p1',
  firstName: 'Rajesh',
  lastName: 'Kumar',
  allergies: ['Penicillin'],
);

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 1400,
  Locale? locale,
}) async {
  tester.view.physicalSize = Size(width, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: child,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = find.byKey(ValueKey(key));
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUp(
    () => AiSharingConsent.instance = AiSharingConsent.memory(granted: true),
  );
  for (final width in [380.0, 1400.0]) {
    testWidgets(
      'AI lab scan needs every check before values go back ($width)',
      (tester) async {
        LabScanResult? result;
        final scanned = <String>[];
        await _pump(
          tester,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    result = await Navigator.of(context).push<LabScanResult>(
                      MaterialPageRoute(
                        builder: (_) => AiLabScanScreen(
                          patient: _patient,
                          pick: () async =>
                              (name: 'cbc.png', bytes: Uint8List(10)),
                          existingReports: () async => [
                            (reference: 'Report LAB-42', date: DateTime(2026)),
                          ],
                          scan: (bytes, mime) async {
                            scanned.add(mime);
                            return {
                              'report': {
                                'patient_name': 'Rajesh Kumar',
                                'report_id': 'LAB-42',
                                'collected_on': '2026-12-01',
                                'lab_name': 'City Lab',
                              },
                              'observations': [
                                {
                                  'analyte': 'Haemoglobin',
                                  'value': 13.2,
                                  'unit': 'g/dL',
                                  'evidence': 'Hb 13.2 g/dL',
                                },
                                {
                                  'analyte': 'Platelets',
                                  'value': 150,
                                  'unit': '10^3/uL',
                                  'evidence': 'PLT 15O',
                                  'uncertain': true,
                                },
                              ],
                              'dropped': 1,
                            };
                          },
                        ),
                      ),
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
          width: width,
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await expectAccessible(tester);
        await _tapKey(tester, 'ai-scan-upload');
        expect(scanned, ['image/png']);
        expect(find.byKey(const ValueKey('ai-scan-row-0')), findsOneWidget);
        expect(find.byKey(const ValueKey('ai-scan-duplicate')), findsOneWidget);
        expect(tester.takeException(), isNull);

        FilledButton finish() => tester.widget<FilledButton>(
          find.byKey(const ValueKey('ai-scan-finish')),
        );
        expect(finish().onPressed, isNull);

        await _tapKey(tester, 'ai-scan-match');
        await _tapKey(tester, 'ai-scan-duplicate');
        await _tapKey(tester, 'ai-scan-confirm');
        // The unclear platelet value still blocks the hand-back.
        expect(finish().onPressed, isNull);
        final flag = find.text('Flag source unreadable');
        await tester.ensureVisible(flag);
        await tester.tap(flag);
        await tester.pumpAndSettle();
        expect(finish().onPressed, isNotNull);

        await _tapKey(tester, 'ai-scan-finish');
        expect(result, isNotNull);
        expect(result!.rows, hasLength(1));
        expect(result!.rows.single.analyte.text, 'Haemoglobin');
        expect(result!.reportId, 'LAB-42');
        expect(result!.collectedOn, DateTime(2026, 12, 1));
      },
    );
  }

  testWidgets('AI lab scan refuses unsupported files without calling AI', (
    tester,
  ) async {
    var calls = 0;
    await _pump(
      tester,
      AiLabScanScreen(
        patient: _patient,
        pick: () async => (name: 'notes.docx', bytes: Uint8List(10)),
        scan: (_, _) async {
          calls++;
          return const {};
        },
      ),
    );
    await _tapKey(tester, 'ai-scan-upload');
    expect(calls, 0);
    expect(find.text('Choose a PDF, JPEG, PNG or WebP file.'), findsOneWidget);
  });

  test('decision support facts use only recorded values', () {
    final facts = decisionSupportFacts(
      patient: _patient,
      visits: [
        PrescriptionModel(
          patient: _patient,
          diagnoses: const ['Type 2 diabetes'],
          visitDate: DateTime(2026, 12, 1),
        ),
      ],
      labs: [
        LabObservation(
          patientId: 'p1',
          patientName: 'Rajesh Kumar',
          analyte: 'HbA1c',
          value: 8.1,
          unit: '%',
          reportedAt: DateTime(2026, 12, 2),
          upper: 6.5,
        ),
        LabObservation(
          patientId: 'other',
          patientName: 'Someone else',
          analyte: 'HbA1c',
          value: 5,
          unit: '%',
          reportedAt: DateTime(2026, 12, 2),
        ),
      ],
    );
    expect(facts.map((f) => f.kind), ['allergy', 'condition', 'observation']);
    expect(facts.last.text, 'HbA1c 8.1 % (reference –6.5)');
  });

  for (final width in [380.0, 1400.0]) {
    testWidgets(
      'decision support accepts into a note and saves nothing ($width)',
      (tester) async {
        List<String>? sent;
        await _pump(
          tester,
          DecisionSupportScreen(
            patient: _patient,
            visits: const [],
            labs: Stream.value(const []),
            clinician: 'Dr. Mehta',
            prepare: (facts) async {
              sent = [for (final f in facts) f.id];
              return {
                'considerations': [
                  {
                    'title': 'Allergy on file',
                    'detail': 'Penicillin allergy is recorded.',
                    'source_ids': ['allergy-0'],
                  },
                  {
                    'title': 'Review plan',
                    'detail': 'No plan recorded.',
                    'source_ids': ['allergy-0'],
                  },
                ],
                'dropped': 0,
              };
            },
          ),
          width: width,
        );
        await _tapKey(tester, 'ai-support-run');
        expect(sent, ['allergy-0']);
        expect(find.byKey(const ValueKey('ai-support-item-1')), findsOneWidget);
        await _tapKey(tester, 'ai-support-accept-0');
        await _tapKey(tester, 'ai-support-dismiss-1');
        final note = tester.widget<TextField>(
          find.byKey(const ValueKey('ai-support-note')),
        );
        expect(
          note.controller!.text,
          'Allergy on file: Penicillin allergy is recorded.',
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('session expired page shows no patient data and offers sign-in', (
    tester,
  ) async {
    await _pump(tester, const SessionExpiredScreen(), width: 380);
    expect(find.text('Your session has expired'), findsWidgets);
    expect(find.byKey(const ValueKey('expired-work-sign-in')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('restricted workspace explains a wrong clinic in Hindi', (
    tester,
  ) async {
    var returned = 0;
    await _pump(
      tester,
      RestrictedWorkspaceScreen(
        reason: RestrictedReason.wrongClinic,
        name: 'Asha',
        clinicName: 'Maruti Clinic',
        roles: const {AppRole.receptionist},
        onReturnToClinic: () => returned++,
        requestCard: const SizedBox(),
      ),
      width: 380,
      locale: const Locale('hi'),
    );
    expect(tester.takeException(), isNull);
    final back = find.text('नियुक्त क्लिनिक पर लौटें');
    expect(back, findsOneWidget);
    await tester.ensureVisible(back);
    await tester.tap(back);
    expect(returned, 1);
  });

  testWidgets('front desk routes a clinical question to the doctor', (
    tester,
  ) async {
    final calls = <Map<String, Object?>>[];
    await _pump(
      tester,
      ClinicalHandoffPage(
        repository: _Repo((input) async {
          calls.add(input);
          return {
            'status': 'routed',
            'assignedClinicianName': 'Dr. Mehta',
            'nextVisitAt': '2026-12-20T10:30:00.000Z',
          };
        }),
        patientId: 'p1',
        patientName: 'Rajesh Kumar',
        message: const PortalMessage(
          id: 'm1',
          text: 'Can I stop my tablets?',
          topic: 'general',
          fromPatient: true,
          senderName: 'Rajesh Kumar',
        ),
      ),
      width: 380,
    );
    await _tapKey(tester, 'handoff-route');
    expect(calls.single['kind'], 'routeToClinician');
    expect(calls.single['messageId'], 'm1');
    expect(find.text('Routed to the doctor'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
