import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/design/app_theme.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/workflow_models.dart';
import 'package:clinic_solution/features/clinical/data/starter_templates.dart';
import 'package:clinic_solution/features/clinical/domain/prescription_suggestions.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:clinic_solution/services/auth_services.dart';
import 'package:clinic_solution/services/firestore_services.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:clinic_solution/ui/views/home/new_prescription/tab_new_prescription.dart';
import 'package:clinic_solution/ui/views/home/revamp/clinical_workspaces.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../support/accessibility.dart';

class _NoStore implements ClinicStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoAuth implements ClinicAuth {
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Clinic extends FirebaseFireStore {
  _Clinic()
    : super(
        firestore: _NoStore(),
        authService: AuthService(auth: _NoAuth()),
      );
  final templates = <PrescriptionTemplate>[];
  @override
  Stream<List<PrescriptionTemplate>> streamPrescriptionTemplates() =>
      Stream.value(templates);
  @override
  Future<void> savePrescriptionTemplate(PrescriptionTemplate value) async =>
      templates.add(value);
}

PatientModel _patient(String id, {int? age = 40}) =>
    PatientModel(id: id, firstName: 'Patient $id', age: age);

PrescriptionModel _visit(
  String patient, {
  int? age = 40,
  String complaints = '',
  List<String> diagnoses = const [],
  List<MedicineLine> medicines = const [],
}) => PrescriptionModel(
  id: 'rx-$patient-$complaints',
  patient: _patient(patient, age: age),
  complaints: complaints,
  diagnoses: diagnoses,
  medicines: medicines,
  visitDate: DateTime(2026, 12, 12),
);

const _metformin = MedicineLine(
  name: 'Metformin 500 mg',
  dosage: '1 tablet',
  frequency: '1-0-1',
  duration: '30 days',
  instructions: 'After food',
);

void main() {
  late _Clinic clinic;
  setUp(() => clinic = _Clinic());

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(1280, 3200),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<FirebaseFireStore>.value(value: clinic),
          ChangeNotifierProvider<SessionController>(
            create: (_) =>
                SessionController(auth: _NoAuth(), firestore: _NoStore()),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => AdaptiveTheme(child: child!),
          theme: AppTheme.forLocale(const Locale('en')),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  String textIn(WidgetTester tester, String label, {int at = 0}) =>
      tester.widget<TextFormField>(field(label).at(at)).controller!.text;
  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).first);
    await tester.tap(find.text(text).first);
    await tester.pumpAndSettle();
  }

  group('suggestions', () {
    test('a phrase written for one patient is never offered to others', () {
      final s = PrescriptionSuggestions.from([
        _visit('a', complaints: 'Fell at the Example mill, Knee clicking'),
        _visit('a', complaints: 'Fell at the Example mill'),
        _visit('b', complaints: 'knee clicking'),
      ]);
      expect(s.complaints.first, 'Knee clicking');
      expect(s.complaints, isNot(contains('Fell at the Example mill')));
    });

    test("this patient's own diagnoses come first", () {
      final visits = [
        _visit('a', diagnoses: ['Rare condition']),
        _visit('b', diagnoses: ['Migraine']),
        _visit('c', diagnoses: ['Migraine']),
      ];
      expect(
        PrescriptionSuggestions.from(visits, patientId: 'a').diagnoses.first,
        'Rare condition',
      );
      expect(
        PrescriptionSuggestions.from(visits, patientId: 'b').diagnoses,
        isNot(contains('Rare condition')),
      );
    });

    test('medicines are learned from adults only, latest dose kept', () {
      final s = PrescriptionSuggestions.from([
        _visit('a', medicines: [_metformin]),
        _visit(
          'b',
          medicines: const [
            MedicineLine(name: 'metformin 500 mg', dosage: 'Old dose'),
          ],
        ),
        _visit(
          'child',
          age: 6,
          medicines: const [MedicineLine(name: 'Syrup', dosage: '3 ml')],
        ),
        _visit(
          'unknown',
          age: null,
          medicines: const [MedicineLine(name: 'Drops')],
        ),
      ]);
      expect(s.medicines.single.line.dosage, '1 tablet');
      expect(s.medicines.single.times, 2);
    });

    test('diagnoses hold no comma, which would split them when saved', () {
      expect(commonDiagnoses.where((d) => d.contains(',')), isEmpty);
      for (final t in starterTemplates) {
        expect(t.diagnoses.where((d) => d.contains(',')), isEmpty);
      }
    });
  });

  test("a clinic's changed copy replaces the ready-made template", () {
    const changed = PrescriptionTemplate(id: 'uvilo_fever', name: 'My fever');
    final all = withStarterTemplates([changed]);
    expect(all.length, starterTemplates.length);
    expect(all.where((t) => t.id == 'uvilo_fever').single.name, 'My fever');
    expect(
      starterTemplates.map((t) => t.id).toSet().length,
      starterTemplates.length,
    );
    expect(starterTemplates.every((t) => t.readyMade), isTrue);
    expect(starterTemplates.first.toMap().keys, isNot(contains('readyMade')));
  });

  testWidgets('a consultation can be filled in without typing', (tester) async {
    await show(tester, TabNewPrescription(initialPatient: _patient('a')));
    await tapText(tester, 'Fever');
    await tapText(tester, 'for 3 days');
    await tapText(tester, 'Cough');
    expect(textIn(tester, 'Chief complaints'), 'Fever for 3 days, Cough');

    await tapText(tester, 'BP');
    expect(textIn(tester, 'Vitals'), 'BP ');

    final diagnosis = field('Diagnosis');
    await tester.ensureVisible(diagnosis);
    await tester.enterText(diagnosis, 'Viral fever, mig');
    await tester.pumpAndSettle();
    await tapText(tester, 'Migraine');
    expect(textIn(tester, 'Diagnosis'), 'Viral fever, Migraine');

    await tester.ensureVisible(field('Dosage'));
    await tester.tap(field('Dosage'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1 tablet').last);
    await tester.pumpAndSettle();
    expect(textIn(tester, 'Dosage'), '1 tablet');

    await tapText(tester, '1 week');
    final expected = DateTime.now().add(const Duration(days: 7)).day;
    expect(find.textContaining('$expected, '), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('several entries can be chosen from the full list', (
    tester,
  ) async {
    await show(tester, TabNewPrescription(initialPatient: _patient('a')));
    await tester.tap(find.byTooltip('Choose from list: Investigation'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'CBC'));
    await tester.enterText(find.byType(TextField).last, 'ecg');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'ECG'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add selected'));
    await tester.pumpAndSettle();
    expect(textIn(tester, 'Investigation'), 'CBC, ECG');
  });

  testWidgets('a typed dose is kept when Enter is pressed', (tester) async {
    await show(tester, TabNewPrescription(initialPatient: _patient('a')));
    await tester.enterText(field('Dosage'), '5');
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(textIn(tester, 'Dosage'), '5');
  });

  testWidgets(
    'choosing a medicine fills its details, and changing it clears them',
    (tester) async {
      await show(
        tester,
        TabNewPrescription(
          initialPatient: _patient('a'),
          clinicVisits: [
            _visit('b', medicines: [_metformin]),
          ],
        ),
      );
      await tester.tap(field('Medicine'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Metformin 500 mg'));
      await tester.pumpAndSettle();
      expect(textIn(tester, 'Dosage'), '1 tablet');
      expect(textIn(tester, 'Frequency'), '1-0-1');

      await tester.enterText(field('Duration'), '10 days');
      await tester.enterText(field('Medicine'), 'Another medicine');
      await tester.pumpAndSettle();
      expect(textIn(tester, 'Dosage'), isEmpty);
      expect(textIn(tester, 'Frequency'), isEmpty);
      expect(textIn(tester, 'Duration'), '10 days');
    },
  );

  for (final age in [6, null]) {
    testWidgets('no adult dose is filled in at age $age', (tester) async {
      await show(
        tester,
        TabNewPrescription(
          initialPatient: _patient('a', age: age),
          initialTemplate: starterTemplate('uvilo_fever'),
          clinicVisits: [
            _visit('b', medicines: [_metformin]),
          ],
        ),
      );
      expect(textIn(tester, 'Medicine'), 'Paracetamol 650 mg tablet');
      expect(textIn(tester, 'Dosage'), isEmpty);
      expect(textIn(tester, 'Frequency'), isEmpty);
      expect(find.textContaining('doses are for adults'), findsOneWidget);
      // Saving now would store the template without its doses.
      expect(find.text('Update template'), findsNothing);

      await tapText(tester, 'Metformin 500 mg');
      expect(textIn(tester, 'Medicine', at: 1), 'Metformin 500 mg');
      expect(textIn(tester, 'Dosage', at: 1), isEmpty);
    });
  }

  testWidgets("the patient's last medicines are repeated once", (tester) async {
    final last = _visit('a', medicines: [_metformin]);
    await show(
      tester,
      TabNewPrescription(initialPatient: _patient('a'), history: [last]),
    );
    await tapText(tester, 'Repeat medicines of Dec 12, 2026');
    await tapText(tester, 'Repeat medicines of Dec 12, 2026');
    expect(field('Medicine'), findsOneWidget);
    expect(textIn(tester, 'Medicine'), 'Metformin 500 mg');
    expect(textIn(tester, 'Duration'), '30 days');
  });

  testWidgets('a new clinic sees ready templates and can change one', (
    tester,
  ) async {
    await show(tester, TemplateLibraryScreen(onUse: (_) {}));
    expect(find.text('Fever'), findsOneWidget);
    expect(
      find.textContaining('Ready-made by Uvilo'),
      findsNWidgets(starterTemplates.length),
    );
    await tester.tap(find.byTooltip('Edit template: Fever'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Template name'), 'Fever, our way');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(clinic.templates.single.id, 'uvilo_fever');
    expect(clinic.templates.single.name, 'Fever, our way');
    expect(clinic.templates.single.medicines.single.dosage, '1 tablet');
    expect(tester.takeException(), isNull);
  });

  testWidgets("Uvilo's text can be put back into a changed template", (
    tester,
  ) async {
    clinic.templates.add(
      const PrescriptionTemplate(id: 'uvilo_fever', name: 'Changed'),
    );
    await show(tester, TemplateLibraryScreen(onUse: (_) {}));
    expect(find.textContaining('Changed by your clinic'), findsOneWidget);
    await tester.tap(find.byTooltip('Edit template: Changed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Put back Uvilo's text"));
    await tester.pumpAndSettle();
    expect(textIn(tester, 'Template name'), 'Fever');
    expect(textIn(tester, 'Medicine'), 'Paracetamol 650 mg tablet');
    expect(tester.takeException(), isNull);
  });

  testWidgets('both pages are accessible on a phone', (tester) async {
    const phone = Size(390, 844);
    await show(
      tester,
      TabNewPrescription(initialPatient: _patient('a')),
      size: phone,
    );
    await expectAccessible(tester);
    await tester.ensureVisible(field('Dosage'));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    await show(tester, TemplateLibraryScreen(onUse: (_) {}), size: phone);
    await expectAccessible(tester);
    await tester.tap(find.byTooltip('Edit template: Fever'));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    expect(tester.takeException(), isNull);
  });
}
