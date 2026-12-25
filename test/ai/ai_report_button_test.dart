import 'package:clinic_solution/core/design/app_theme.dart';
import 'package:clinic_solution/features/ai/ai_report_button.dart';
import 'package:clinic_solution/features/ai/ai_sharing_consent.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility.dart';

void main() {
  Widget app(Widget child) => MaterialApp(
    theme: AppTheme.forLocale(const Locale('en')),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: Center(child: child)),
  );

  testWidgets('people flag an AI draft without leaving the app', (
    tester,
  ) async {
    final sent = <Map<String, String>>[];
    await tester.pumpWidget(
      app(
        AiReportButton(
          task: 'lab_document',
          clinicId: 'c1',
          send:
              ({
                required clinicId,
                required task,
                required reason,
                required note,
              }) async {
                sent.add({
                  'clinicId': clinicId,
                  'task': task,
                  'reason': reason,
                  'note': note,
                });
              },
        ),
      ),
    );
    await tester.tap(find.text('Report AI output'));
    await tester.pumpAndSettle();
    expect(find.text('Report this AI draft'), findsOneWidget);
    final send = find.byKey(const ValueKey('ai-report-send'));
    expect(
      tester.widget<FilledButton>(send).onPressed,
      isNull,
      reason: 'a reason comes first',
    );
    await tester.tap(find.byKey(const ValueKey('ai-report-reason-offensive')));
    await tester.enterText(
      find.byKey(const ValueKey('ai-report-note')),
      ' rude wording ',
    );
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sent.single, {
      'clinicId': 'c1',
      'task': 'lab_document',
      'reason': 'offensive',
      'note': 'rude wording',
    });
    expect(find.text('Thanks. Your report was sent.'), findsOneWidget);
  });

  testWidgets('a failed send keeps the dialog open and says so', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        AiReportButton(
          task: 'lab_text',
          clinicId: 'c1',
          send:
              ({
                required clinicId,
                required task,
                required reason,
                required note,
              }) async => throw Exception('offline'),
        ),
      ),
    );
    await tester.tap(find.text('Report AI output'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-report-reason-incorrect')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ai-report-send')));
    await tester.pumpAndSettle();
    expect(find.textContaining('could not be sent'), findsOneWidget);
    expect(find.text('Report this AI draft'), findsOneWidget);
  });

  testWidgets('AI asks once before sending anything to Google', (tester) async {
    AiSharingConsent.instance = AiSharingConsent.memory();
    final answers = <bool>[];
    await tester.pumpWidget(
      app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                answers.add(await ensureAiSharingConsent(context)),
            child: const Text('Scan'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();
    expect(find.text("Send to Google's AI?"), findsOneWidget);
    await expectAccessible(tester);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(answers, [false]);
    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ai-share-allow')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();
    expect(answers, [false, true, true], reason: 'asked once, then remembered');
    expect(find.text("Send to Google's AI?"), findsNothing);
  });
}
