import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/features/clinical/domain/allergy_check.dart';
import 'package:clinic_solution/features/clinical/presentation/prescription_review.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<String> found(String allergy, List<String> medicines) => [
    for (final m in checkAllergies([allergy], medicines))
      '${m.medicine}${m.related ? '?' : ''}',
  ];

  test('finds the medicine, its brands and its family', () {
    expect(
      found('Penicillin', [
        'Tab. Amoxicillin 500 mg',
        'Augmentin 625',
        'Mox-250',
        'Moxifloxacin',
        'Cefixime 200',
        'Paracetamol',
        '',
      ]),
      ['Tab. Amoxicillin 500 mg', 'Augmentin 625', 'Mox-250', 'Cefixime 200?'],
    );
    expect(
      found('Sulfa', [
        'Co-trimoxazole DS',
        'Septran',
        'Sulfasalazine',
        'Ferrous sulfate',
        'Salbutamol sulphate',
      ]),
      ['Co-trimoxazole DS', 'Septran', 'Sulfasalazine'],
    );
    expect(
      found('NSAIDs', ['Ibuprofen', 'Aceclofenac', 'Combiflam', 'Baclofen']),
      ['Ibuprofen', 'Aceclofenac', 'Combiflam'],
    );
    // An allergy typed as one medicine covers its family too.
    expect(found('Brufen', ['Diclofenac gel']), ['Diclofenac gel']);
    expect(found('severe reaction to Metformin', ['Metformin 500']), [
      'Metformin 500',
    ]);
    expect(found('Cefixime', ['Acefylline']), isEmpty);
  });

  test('a record of no allergy never warns', () {
    for (final none in ['None known', 'NKDA', 'nil', 'No known allergies']) {
      expect(found(none, ['None', 'Amoxicillin']), isEmpty, reason: none);
    }
    expect(knownAllergies(['None known', ' ', 'Dust']), ['Dust']);
  });

  Future<void> show(WidgetTester tester, List<String> allergies) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: PrescriptionReview(
          key: UniqueKey(),
          clinicName: 'Clinic',
          signing: true,
          record: PrescriptionModel(
            patient: PatientModel(
              id: 'p',
              firstName: 'Asha',
              allergies: allergies,
            ),
            diagnoses: const ['Fever'],
            medicines: const [MedicineLine(name: 'Amoxicillin')],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(ValueKey('clinical-review-$i')));
    }
    await tester.pumpAndSettle();
  }

  bool canSign(WidgetTester tester) =>
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey('clinical-review-confirm')),
          )
          .onPressed !=
      null;

  testWidgets('signing against an allergy needs one more tick', (tester) async {
    await show(tester, ['Penicillin']);
    expect(
      find.text('Amoxicillin: the patient is allergic to Penicillin.'),
      findsOneWidget,
    );
    expect(canSign(tester), isFalse);
    await tester.tap(find.byKey(const ValueKey('clinical-review-4')));
    await tester.pumpAndSettle();
    expect(canSign(tester), isTrue);
  });

  testWidgets('without a match, signing works as before', (tester) async {
    await show(tester, ['None known']);
    expect(find.text('Allergy warning'), findsNothing);
    expect(find.text('Allergies: None known'), findsOneWidget);
    expect(canSign(tester), isTrue);
  });
}
