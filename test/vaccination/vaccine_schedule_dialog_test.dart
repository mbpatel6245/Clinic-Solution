import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/services/firestore_services.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:clinic_solution/ui/views/home/enterprise/enterprise_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../support/accessibility.dart';

final _now = DateTime.now();

class _Clinic extends ChangeNotifier implements FirebaseFireStore {
  final saved = <VaccinationRecord>[];
  @override
  String get activeClinicId => 'c';
  @override
  Stream<List<VaccinationRecord>> streamVaccinations() => Stream.value([
    VaccinationRecord(
      patientId: 'p',
      patientName: 'Asha',
      vaccine: 'BCG',
      administeredAt: _now,
    ),
  ]);
  @override
  Stream<List<PatientModel>> streamPatients() => Stream.value([_asha]);
  @override
  Future<void> saveVaccination(VaccinationRecord record) async =>
      saved.add(record);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _asha = PatientModel(
  id: 'p',
  firstName: 'Asha',
  gender: 'female',
  dateOfBirth: DateTime(_now.year, _now.month, _now.day - 49),
);

class _Session extends ChangeNotifier implements SessionController {
  _Session(this._role);
  final AppRole _role;
  @override
  Set<AppRole> get roles => {_role};
  @override
  bool can(AppFeature feature) => _role.can(feature);
  @override
  String get displayName => 'Tara';
  @override
  String get professionalName => 'Tara';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth implements ClinicAuth {
  @override
  User? get currentUser => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_Clinic> _open(
  WidgetTester tester,
  AppRole role, {
  PatientModel? patient,
  Size size = const Size(1000, 1400),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final clinic = _Clinic();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<FirebaseFireStore>.value(value: clinic),
        ChangeNotifierProvider<SessionController>.value(value: _Session(role)),
      ],
      child: MaterialApp(
        home: Scaffold(body: VaccinationScreen(patient: patient)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Choose from schedule'));
  await tester.pumpAndSettle();
  return clinic;
}

void main() {
  testWidgets('a nurse picks due doses and types only what the pack says', (
    tester,
  ) async {
    final clinic = await _open(tester, AppRole.vaccinator);
    await tester.tap(find.text('Patient'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Asha'));
    await tester.pumpAndSettle();
    expect(find.text('Due, not recorded here'), findsOneWidget);
    expect(find.text('Refer elsewhere'), findsNothing);
    await expectAccessible(tester);

    await tester.tap(find.text('OPV 1'));
    await tester.tap(find.text('PCV 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Give here'));
    await tester.pumpAndSettle();
    expect(find.text('Tara'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'PCV 1 · Batch number'),
      'B7',
    );
    await expectAccessible(tester);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(clinic.saved.map((r) => (r.vaccine, r.doseNumber, r.batchNumber)), [
      ('OPV', 1, ''),
      ('PCV', 1, 'B7'),
    ]);
    final opv = clinic.saved.first;
    expect((opv.patientId, opv.vaccinator), ('p', 'Tara'));
    expect(opv.nextDoseAt, DateTime(_now.year, _now.month, _now.day + 28));
  });

  testWidgets('a doctor can refer the patient elsewhere, on a phone too', (
    tester,
  ) async {
    ClinicAuth.instance = _Auth();
    await _open(
      tester,
      AppRole.doctor,
      patient: _asha,
      size: const Size(390, 844),
    );
    await tester.ensureVisible(find.text('Rotavirus 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rotavirus 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Refer elsewhere'));
    await tester.pumpAndSettle();
    expect(
      find.text('Please give these vaccines: Rotavirus 1.'),
      findsOneWidget,
    );
  });
}
