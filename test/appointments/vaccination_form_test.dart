import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/services/firestore_services.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:clinic_solution/ui/views/home/enterprise/enterprise_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Clinic extends ChangeNotifier implements FirebaseFireStore {
  final saved = <VaccinationRecord>[];
  @override
  String get activeClinicId => 'c';
  @override
  Stream<List<VaccinationRecord>> streamVaccinations() =>
      Stream.value(const []);
  @override
  Stream<List<PatientModel>> streamPatients() =>
      Stream.value(const [PatientModel(id: 'p', firstName: 'Asha')]);
  @override
  Future<void> saveVaccination(VaccinationRecord record) async =>
      saved.add(record);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Nurse extends ChangeNotifier implements SessionController {
  @override
  Set<AppRole> get roles => {AppRole.vaccinator};
  @override
  String get displayName => 'Tara';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a nurse records a dose given earlier, under their own name', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final clinic = _Clinic();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<FirebaseFireStore>.value(value: clinic),
          ChangeNotifierProvider<SessionController>.value(value: _Nurse()),
        ],
        child: const MaterialApp(home: Scaffold(body: VaccinationScreen())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record dose'));
    await tester.pumpAndSettle();
    expect(find.text('Tara'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final missing = find.text('Enter the patient and the vaccine.');
    expect(missing, findsOneWidget);
    await tester.tap(find.text('Patient'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Asha'));
    await tester.pumpAndSettle();
    expect(missing, findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Vaccine'), 'BCG');
    await tester.pumpAndSettle();
    expect(missing, findsNothing);

    await tester.tap(find.text('Given on'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    final record = clinic.saved.single;
    expect(record.administeredAt, DateTime(now.year, now.month - 1, 10));
    expect((record.patientId, record.vaccinator), ('p', 'Tara'));
  });
}
