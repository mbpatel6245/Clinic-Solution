import 'package:clinic_solution/features/ai/ai_sharing_consent.dart';
import 'package:clinic_solution/features/clinical/presentation/lab_ai_import.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(
    () => AiSharingConsent.instance = AiSharingConsent.memory(granted: true),
  );
  test('only fully verified rows are kept from a draft', () {
    final rows = LabAiObservation.fromDraft({
      'observations': [
        {
          'analyte': 'Glucose',
          'value': 95,
          'unit': 'mg/dL',
          'evidence': 'Glucose 95 mg/dL (70-100)',
          'lower': 70,
          'upper': 100,
        },
        {'analyte': 'Bad', 'value': 'high', 'unit': '', 'evidence': ''},
        'junk',
      ],
    });
    expect(rows.single.analyte, 'Glucose');
    expect(rows.single.upper, 100);
  });

  testWidgets('clinicians tick which drafted rows to add', (tester) async {
    List<LabAiObservation>? result;
    final sent = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showLabAiImport(
              context,
              prepare: (text) async {
                sent.add(text);
                return {
                  'reviewRequired': true,
                  'observations': [
                    {
                      'analyte': 'Glucose',
                      'value': 95,
                      'unit': 'mg/dL',
                      'evidence': 'Glucose 95 mg/dL',
                    },
                    {
                      'analyte': 'Urea',
                      'value': 30.5,
                      'unit': 'mg/dL',
                      'evidence': 'Urea 30.5 mg/dL',
                    },
                  ],
                };
              },
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      'Glucose 95 mg/dL\nUrea 30.5 mg/dL',
    );
    await tester.tap(find.text('Prepare draft'));
    await tester.pumpAndSettle();
    expect(sent.single, contains('Urea'));
    expect(find.text('Urea: 30.5 mg/dL'), findsOneWidget);
    // A server from before text results leaves them out; the doctor is told.
    expect(
      find.textContaining('AI reads only results that are numbers.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Urea: 30.5 mg/dL'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add ticked rows'));
    await tester.pumpAndSettle();
    expect(result!.map((r) => r.analyte), ['Glucose']);
  });

  testWidgets('a failed draft says to enter results manually', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showLabAiImport(
              context,
              prepare: (_) async => throw StateError('offline'),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'anything');
    await tester.tap(find.text('Prepare draft'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'AI could not finish. Try again, or enter the details yourself.',
      ),
      findsOneWidget,
    );
  });
}
