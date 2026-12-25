import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/services/firestore_services.dart';
import 'package:clinic_solution/ui/views/home/enterprise/enterprise_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Clinic extends ChangeNotifier implements FirebaseFireStore {
  final saved = <ClinicReminder>[];
  @override
  Stream<List<ClinicReminder>> streamReminders() => Stream.value(const []);
  @override
  Stream<List<PatientModel>> streamPatients() => Stream.value(const [
    PatientModel(
      id: 'p',
      firstName: 'Asha',
      phone: '+919000000001',
      email: 'asha@example.com',
    ),
  ]);
  @override
  Future<void> saveReminder(ClinicReminder reminder) async =>
      saved.add(reminder);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('a reminder takes the number from the chosen patient', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final clinic = _Clinic();
    await tester.pumpWidget(
      ChangeNotifierProvider<FirebaseFireStore>.value(
        value: clinic,
        child: const MaterialApp(home: Scaffold(body: RemindersScreen())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Schedule'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Patient'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Asha'));
    await tester.pumpAndSettle();
    expect(find.text('+919000000001'), findsOneWidget);
    // An email reminder goes to the address instead.
    await tester.tap(find.text('SMS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Email').last);
    await tester.pumpAndSettle();
    expect(find.text('asha@example.com'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Message'),
      'Please come at 10',
    );
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(clinic.saved.single.patientName, 'Asha');
    expect(clinic.saved.single.recipient, 'asha@example.com');
  });
}
