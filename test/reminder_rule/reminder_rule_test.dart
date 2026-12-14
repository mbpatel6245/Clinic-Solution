import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/features/reminder_rule/data/reminder_rule_repository.dart';
import 'package:clinic_solution/features/reminder_rule/presentation/reminder_rule_page.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Unused implements ClinicStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo extends ReminderRuleRepository {
  _Repo(this._ruleValue, this._items, ReminderRuleCommand command)
    : super('c1', store: _Unused(), command: command);
  final ReminderRule _ruleValue;
  final List<RuleReminder> _items;
  @override
  Stream<ReminderRule> rule() => Stream.value(_ruleValue);
  @override
  Stream<List<RuleReminder>> recent({DateTime? now}) => Stream.value(_items);
}

Future<void> _pump(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(1400, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: page,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a draft turns on only after every check', (tester) async {
    final calls = <Map<String, Object?>>[];
    final repo = _Repo(const ReminderRule(version: 2), const [], (input) async {
      calls.add(input);
      return const {'status': 'active'};
    });
    await _pump(
      tester,
      ReminderRulePage(repository: repo, clinicName: 'Aarogya Clinic'),
    );
    expect(find.text('Reminder review and delivery status'), findsOneWidget);
    expect(find.textContaining('No reminder queued or sent'), findsOneWidget);
    final activate = find.byKey(const ValueKey('reminder-activate'));
    expect(tester.widget<FilledButton>(activate).onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('reminder-hours-6')));
    await tester.tap(find.byKey(const ValueKey('reminder-channel-whatsapp')));
    for (final k in reminderChecks) {
      await tester.ensureVisible(find.byKey(ValueKey('reminder-check-$k')));
      await tester.tap(find.byKey(ValueKey('reminder-check-$k')));
      await tester.pump();
    }
    expect(tester.widget<FilledButton>(activate).onPressed, isNotNull);
    await tester.ensureVisible(activate);
    await tester.tap(activate);
    await tester.pumpAndSettle();
    expect(calls.single['action'], 'activate');
    expect(calls.single['hoursBefore'], 6);
    expect(calls.single['channel'], 'whatsapp');
    expect(calls.single['version'], 2);
    expect(
      (calls.single['checklist']! as Map).values.every((v) => v == true),
      isTrue,
    );
  });

  testWidgets('delivery summary counts stages and lists follow-ups', (
    tester,
  ) async {
    final repo = _Repo(const ReminderRule(status: 'active', version: 3), const [
      RuleReminder(id: '1', status: 'scheduled', patientName: 'A'),
      RuleReminder(id: '2', status: 'sent', patientName: 'B'),
      RuleReminder(id: '3', status: 'delivered', patientName: 'C'),
      RuleReminder(
        id: '4',
        status: 'skipped',
        patientName: 'Meena',
        skipReason: 'consent_missing',
      ),
      RuleReminder(
        id: '5',
        status: 'cancelled',
        patientName: 'Moved',
        skipReason: 'appointment_changed',
      ),
      RuleReminder(id: '6', status: 'failed', patientName: 'Kiran'),
    ], (_) async => const {});
    await _pump(tester, ReminderRulePage(repository: repo));
    expect(find.textContaining('Reminders are being queued'), findsOneWidget);
    expect(find.text('Delivered: 1'), findsOneWidget);
    expect(find.text('Not sent: 2'), findsOneWidget);
    expect(find.text('Failed: 1'), findsOneWidget);
    expect(find.text('Meena · Consent not given'), findsOneWidget);
    expect(find.text('Kiran · Provider failure'), findsOneWidget);
    expect(find.textContaining('Moved ·'), findsNothing);
    expect(find.byKey(const ValueKey('reminder-pause')), findsOneWidget);
  });
}
