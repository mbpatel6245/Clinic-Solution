import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/features/referrals/domain/referral_letter.dart';
import 'package:clinic_solution/features/referrals/presentation/referral_letter_pdf.dart';
import 'package:clinic_solution/features/referrals/presentation/referral_letters_panel.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const patient = PatientModel(
  id: 'p1',
  firstName: 'Asha',
  lastName: 'Patel',
  age: 40,
  gender: 'female',
  allergies: ['Penicillin'],
);

void main() {
  test('a new letter stores a patient snapshot and trimmed text', () {
    final map = const ReferralLetter(
      patient: patient,
      toName: ' Dr Mehta ',
      urgency: 'soon',
      reason: ' Chest pain on exertion ',
      authorId: 'doc',
    ).toCreateMap();
    expect(map['to_name'], 'Dr Mehta');
    expect(map['reason'], 'Chest pain on exertion');
    expect(map['status'], 'issued');
    expect(map['patient'], {
      'name': 'Asha Patel',
      'age': 40,
      'age_unit': 'years',
      'gender': 'female',
      'phone': '',
      'allergies': ['Penicillin'],
    });
    final back = ReferralLetter.fromMap(map, 'r1');
    expect(back.patient.fullName, 'Asha Patel');
    expect(back.patient.allergies, ['Penicillin']);
    expect(back.urgency, 'soon');
  });

  test('the latest visit starts the summary and medicine list', () {
    final visit = PrescriptionModel(
      patient: patient,
      diagnoses: const ['Hypertension'],
      complaints: 'Breathless on stairs',
      medicines: const [
        MedicineLine(name: 'Amlodipine', dosage: '5 mg', frequency: '1-0-0'),
        MedicineLine(),
      ],
    );
    expect(
      ReferralLetter.summaryFrom(visit),
      'Hypertension\nBreathless on stairs',
    );
    expect(ReferralLetter.medicinesFrom(visit), 'Amlodipine · 5 mg · 1-0-0');
    expect(ReferralLetter.summaryFrom(null), '');
  });

  test('printed letter lists recipient, urgency, reason and signature', () {
    final sections = ReferralLetterPdf.sections(
      const ReferralLetter(
        patient: patient,
        toName: 'Dr Mehta',
        toFacility: 'City Hospital',
        urgency: 'urgent',
        reason: 'Chest pain',
        authorName: 'Dr Demo',
        registration: 'G-123',
      ),
      'en',
    );
    expect(sections.first, ('To', 'Dr Mehta\nCity Hospital'));
    expect(sections, contains(('Urgency', 'Urgent')));
    expect(sections.last.$2, contains('Dr. Demo'));
    expect(sections.last.$2, contains('G-123'));
    expect(sections.map((s) => s.$1), isNot(contains('Clinical summary')));
  });

  testWidgets('only the author can withdraw; withdrawn letters do not print', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ReferralLettersView(
            currentUserId: 'me',
            onWrite: () {},
            onPrint: (_) {},
            onWithdraw: (_) {},
            letters: const [
              ReferralLetter(
                id: 'mine',
                patient: patient,
                toName: 'Dr Mehta',
                reason: 'Chest pain',
                authorId: 'me',
              ),
              ReferralLetter(
                id: 'theirs',
                patient: patient,
                toName: 'Dr Rao',
                reason: 'Knee pain',
                authorId: 'other',
              ),
              ReferralLetter(
                id: 'old',
                patient: patient,
                toName: 'Dr Iyer',
                reason: 'Old letter',
                authorId: 'me',
                status: 'withdrawn',
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byTooltip('Print'), findsNWidgets(2));
    expect(find.byTooltip('Withdraw'), findsOneWidget);
    expect(find.text('Withdrawn'), findsOneWidget);
  });

  testWidgets('the form needs a recipient and a reason', (tester) async {
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ReferralLetter? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showReferralForm(
              context,
              patient: patient,
              authorId: 'me',
              authorName: 'Dr Demo',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('referral-issue')));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('Required'), findsNWidgets(2));
    await tester.enterText(
      find.byKey(const ValueKey('referral-to')),
      'Dr Mehta',
    );
    await tester.enterText(
      find.byKey(const ValueKey('referral-reason')),
      'Chest pain on exertion',
    );
    await tester.tap(find.byKey(const ValueKey('referral-issue')));
    await tester.pumpAndSettle();
    expect(result?.toName, 'Dr Mehta');
    expect(result?.authorId, 'me');
    expect(result?.authorName, 'Dr Demo');
  });
}
