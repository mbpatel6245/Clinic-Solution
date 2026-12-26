import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/data/datasources/record_correction.dart';
import 'package:clinic_solution/data/datasources/workflow_models.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:clinic_solution/services/firestore_services.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:clinic_solution/ui/views/home/enterprise/enterprise_screens.dart';
import 'package:clinic_solution/ui/views/home/revamp/clinical_workspaces.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

final _dose = VaccinationRecord(
  id: 'v',
  patientId: 'p',
  patientName: 'Asha',
  vaccine: 'BCG',
  batchNumber: 'B-1',
  site: 'Left arm',
  administeredAt: DateTime(2026, 3, 4, 10, 30),
  nextDoseAt: DateTime(2026, 4, 4),
  corrections: [
    RecordCorrection(
      at: DateTime(2026, 3, 5),
      by: 'Tara',
      reason: 'Wrong batch',
      before: const {'batch_number': 'B-0'},
    ),
  ],
);

LabObservation _lab({bool signed = false}) => LabObservation(
  id: signed ? 's' : 'l',
  patientId: 'p',
  patientName: signed ? 'Signed' : 'Asha',
  analyte: 'Glucose',
  value: 150,
  unit: 'mg/dL',
  reportedAt: DateTime(2026, 3, 4),
  lower: 70,
  fromSignedReport: signed,
);

class _Clinic extends ChangeNotifier implements FirebaseFireStore {
  Object? before, after;
  String? reason, by;
  @override
  String get activeClinicId => 'c';
  @override
  Stream<List<VaccinationRecord>> streamVaccinations() => Stream.value([_dose]);
  @override
  Stream<List<LabObservation>> streamLabObservations({
    bool includeText = false,
  }) => Stream.value([_lab(), _lab(signed: true)]);
  @override
  Future<void> correctVaccination(
    VaccinationRecord before,
    VaccinationRecord after, {
    required String reason,
    required String by,
  }) async {
    this.before = before;
    this.after = after;
    this.reason = reason;
    this.by = by;
  }

  @override
  Future<void> correctLabObservation(
    LabObservation before,
    LabObservation after, {
    required String reason,
    required String by,
  }) async {
    this.before = before;
    this.after = after;
    this.reason = reason;
    this.by = by;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Nurse extends ChangeNotifier implements SessionController {
  @override
  Set<AppRole> get roles => {AppRole.vaccinator};
  @override
  String get displayName => 'Tara';
  @override
  String get professionalName => 'Tara';
  @override
  bool get clinicalArtifactsV1 => false;
  @override
  bool can(AppFeature feature) => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<_Clinic> open(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final clinic = _Clinic();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<FirebaseFireStore>.value(value: clinic),
          ChangeNotifierProvider<SessionController>.value(value: _Nurse()),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: screen),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return clinic;
  }

  testWidgets('a dose is corrected with a reason and keeps the rest', (
    tester,
  ) async {
    final clinic = await open(tester, const VaccinationScreen());
    await tester.tap(find.byTooltip('Correct'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'BCG'), 'Polio');
    await tester.tap(find.byTooltip('Remove date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Write why it is being corrected.'), findsOneWidget);
    expect(clinic.after, isNull);
    await tester.enterText(
      find.widgetWithText(TextField, 'Reason for correction'),
      'Typing mistake',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final after = clinic.after! as VaccinationRecord;
    expect((clinic.reason, clinic.by), ('Typing mistake', 'Tara'));
    expect(RecordCorrection.changes(_dose.toMap(), after.toMap()), {
      'vaccine',
      'next_dose_at',
    });
  });

  testWidgets('the history shows what the record said before', (tester) async {
    await open(tester, const VaccinationScreen());
    await tester.tap(find.text('Corrected. See history'));
    await tester.pumpAndSettle();
    expect(find.text('Reason for correction: Wrong batch'), findsOneWidget);
    expect(find.textContaining('was: B-0'), findsOneWidget);
  });

  testWidgets('a lab value is corrected, but not one from a signed report', (
    tester,
  ) async {
    final clinic = await open(tester, const LaboratoryScreen());
    expect(find.byTooltip('Correct'), findsOneWidget);
    await tester.tap(find.byTooltip('Correct'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '150'), '105');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(clinic.after, isNull);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Reason for correction'),
      'Digits swapped',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final after = clinic.after! as LabObservation;
    expect(after.value, 105);
    expect(RecordCorrection.changes(_lab().toMap(), after.toMap()), {'value'});
  });

  testWidgets('a lab value can be corrected to words without a unit', (
    tester,
  ) async {
    final clinic = await open(tester, const LaboratoryScreen());
    await tester.tap(find.byTooltip('Correct'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '150'), 'Trace');
    await tester.enterText(find.widgetWithText(TextFormField, 'mg/dL'), '');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Reason for correction'),
      'Printed as words',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final after = clinic.after! as LabObservation;
    expect((after.textResult, after.unit), ('Trace', ''));
    expect(RecordCorrection.changes(_lab().toMap(), after.toMap()), {
      'record_type',
      'value',
      'text_result',
      'unit',
    });
  });

  test('corrections are read back from the store', () {
    final read = RecordCorrection.listFrom([
      {
        'at': Timestamp.fromDate(DateTime(2026, 3, 5)),
        'by': 'Tara',
        'reason': 'Wrong value',
        'before': {'value': 150},
      },
      'broken',
    ]);
    expect(read.single.before, {'value': 150});
    expect(read.single.at, DateTime(2026, 3, 5));
  });
}
