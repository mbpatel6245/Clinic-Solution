import 'package:clinic_solution/data/datasources/workflow_models.dart';
import 'package:clinic_solution/features/ai/ai_sharing_consent.dart';
import 'package:clinic_solution/features/clinical/domain/clinical_artifact.dart';
import 'package:clinic_solution/features/clinical/presentation/clinical_artifact_document.dart';
import 'package:clinic_solution/features/clinical/presentation/clinical_artifact_editor.dart';
import 'package:clinic_solution/features/clinical/presentation/clinical_artifact_pdf.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../tool/clinical_artifacts_preview.dart';
import '../support/accessibility.dart';
import '../visual/visual_harness.dart';

const _report = {
  'title': 'Health check',
  'order_id': '',
  'reported_date': '2026-10-29',
  'source_reference': 'LAB-7',
  'review': 'Reviewed.',
  'observations': [
    {
      'key': 'tsh',
      'analyte': 'TSH',
      'value': null,
      'text_result': '<0.01',
      'unit': 'uIU/mL',
      'lower': 0.4,
      'upper': 4,
    },
    {
      'key': 'ph',
      'analyte': 'pH',
      'value': 6,
      'text_result': '',
      'unit': '',
      'lower': 4.5,
      'upper': 8,
      'section': 'Urine routine',
    },
    {
      'key': 'protein',
      'analyte': 'Protein',
      'value': null,
      'text_result': 'Positive',
      'unit': '',
      'range_text': 'Negative',
      'section': 'Urine routine',
      'note': 'Dipstick',
    },
  ],
};

ClinicalArtifact _artifact() => ClinicalArtifact(
  id: 'r',
  kind: ClinicalArtifactKind.labResult,
  patient: artifactPatient,
  state: 'draft',
  revision: 1,
  version: 0,
  record: _report,
  input: _report,
  context: artifactContext,
);

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: child,
);

void main() {
  setUpAll(() => initializeDateFormatting('en'));
  setUp(
    () => AiSharingConsent.instance = AiSharingConsent.memory(granted: true),
  );

  test('typed numbers are read with Indian and western commas', () {
    expect(parseLabNumber('1,50,000'), 150000);
    expect(parseLabNumber(' 7,250.5 '), 7250.5);
    expect(parseLabNumber('-2.5'), -2.5);
    for (final words in [
      '7,2',
      '<0.01',
      '1:80',
      '2-4',
      'NaN',
      'Infinity',
      '',
    ]) {
      expect(parseLabNumber(words), isNull, reason: words);
    }
  });

  test('a result under or over the limit is flagged against the range', () {
    bool outside(String text, num? lower, num? upper) => artifactOutside({
      'value': null,
      'text_result': text,
      'lower': lower,
      'upper': upper,
    });
    expect(outside('<0.01', 0.4, 4), isTrue);
    expect(outside('>1,000', null, 100), isTrue);
    expect(outside('<5', 0, 10), isFalse);
    expect(outside('Positive', null, null), isFalse);
  });

  test('a result in words is stored and read back as words', () {
    final map = LabObservation(
      patientId: 'p',
      patientName: 'Asha',
      analyte: 'HBsAg',
      value: 0,
      textResult: 'Reactive',
      unit: '',
      rangeText: 'Non-reactive',
      lower: 1,
      reportedAt: DateTime(2026),
    ).toMap();
    expect(map['value'], isNull);
    expect(map['record_type'], 'text_observation');
    final read = LabObservation.fromMap(map, 'x');
    expect(read.textResult, 'Reactive');
    expect(read.rangeText, 'Non-reactive');
    expect(read.outsideReportedRange, isFalse);
  });

  test('the printed report has sections, worded ranges and remarks', () {
    final printed = ClinicalArtifactPdf.sections(_artifact(), 'en');
    final protein = printed.firstWhere((s) => s.$1.contains('Protein'));
    expect(protein.$1, 'Urine routine · Protein');
    expect(
      protein.$2,
      'Positive\nReported reference range: Negative\nDipstick',
    );
    expect(
      printed.firstWhere((s) => s.$1.endsWith('pH')).$2,
      startsWith('6\n'),
    );
  });

  for (final width in [390.0, 1512.0]) {
    testWidgets('the report shows each section once at $width', (tester) async {
      tester.view.physicalSize = Size(width, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: SingleChildScrollView(
              child: ClinicalArtifactDocument(artifact: _artifact()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Urine routine'), findsOneWidget);
      expect(find.text('Outside reported range'), findsOneWidget);
      expect(find.textContaining('Dipstick'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('any kind of row can be entered, drafted by AI and saved', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = ArtifactPreviewRepository(_artifact());
    final changes = ChangeNotifier();
    addTearDown(changes.dispose);
    await tester.pumpWidget(
      _app(
        ClinicalArtifactEditor(
          patient: artifactPatient,
          kind: ClinicalArtifactKind.labResult,
          repository: repo,
          scope: 'synthetic-only',
          authorized: () => true,
          changes: changes,
          sharingEnabled: () => true,
          initial: _artifact(),
          labAiDraft: (_) async => {
            'textResults': true,
            'dropped': 2,
            'observations': [
              {
                'analyte': 'HBsAg',
                'value': null,
                'text_result': 'Non-reactive',
                'unit': '',
                'evidence': 'HBsAg Non-reactive',
                'range_text': 'Non-reactive',
                'section': 'Serology',
              },
            ],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectAccessible(tester);

    await tester.tap(find.text('Fill from report text (AI)'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'HBsAg Non-reactive',
    );
    await tester.tap(find.text('Prepare draft'));
    await tester.pumpAndSettle();
    expect(
      find.text('Serology · HBsAg: Non-reactive (Non-reactive)'),
      findsOneWidget,
    );
    expect(find.textContaining('AI reads only results'), findsNothing);
    expect(find.textContaining('2 result(s) could not'), findsOneWidget);
    await tester.tap(find.text('Add ticked rows'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Add result row'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Investigation').last,
      'Platelets',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Numeric or text result').last,
      '1,50,000',
    );
    await tester.tap(find.byKey(const ValueKey('artifact-save-review')));
    await tester.pumpAndSettle();
    final rows =
        ((repo.commands.single['record'] as Map)['observations'] as List)
            .cast<Map<String, Object?>>();
    expect(rows, hasLength(5));
    expect(rows[0]['text_result'], '<0.01');
    expect(rows[0]['lower'], 0.4);
    // Not sent when unused, so a server from before them accepts the row.
    expect(rows[0].containsKey('section'), isFalse);
    expect(rows[1]['value'], 6);
    expect(rows[1]['unit'], '');
    expect(rows[2]['note'], 'Dipstick');
    expect(rows[3]['text_result'], 'Non-reactive');
    expect(rows[3]['range_text'], 'Non-reactive');
    expect(rows[4]['value'], 150000);
    expect(rows[4]['section'], 'Serology');
  });

  testWidgets('capture', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    await captureScreen(
      tester,
      'lab-any-field-report',
      reviewApp(
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ClinicalArtifactDocument(artifact: _artifact()),
          ),
        ),
      ),
      width: 1000,
      height: 900,
    );
    final changes = ChangeNotifier();
    await captureScreen(
      tester,
      'lab-any-field-form',
      reviewApp(
        ClinicalArtifactEditor(
          patient: artifactPatient,
          kind: ClinicalArtifactKind.labResult,
          repository: ArtifactPreviewRepository(_artifact()),
          scope: 'synthetic-only',
          authorized: () => true,
          changes: changes,
          sharingEnabled: () => true,
          initial: _artifact(),
        ),
      ),
      width: 1200,
      height: 1900,
    );
  });
}
