import 'package:clinic_solution/core/platform/push_notifications.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:clinic_solution/ui/widgets/push_prompt_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/accessibility.dart';

class _FakePush implements PushControls {
  _FakePush(this.current, {this.afterEnable = PushState.on});
  PushState current;
  final PushState afterEnable;
  int enables = 0;
  @override
  Future<PushState> state() async => current;
  @override
  Future<PushState> enable() async {
    enables++;
    return current = afterEnable;
  }

  @override
  Future<PushState> disable() async => current = PushState.off;
  @override
  Future<void> sendTest() async {}
}

Future<void> _pump(
  WidgetTester tester,
  PushControls push, {
  bool patient = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: PushPromptBanner(key: UniqueKey(), patient: patient, push: push),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final banner = find.byKey(const Key('push-prompt'));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('asks only after a tap, then goes away', (tester) async {
    final push = _FakePush(PushState.notAsked);
    await _pump(tester, push);
    expect(banner, findsOneWidget);
    expect(push.enables, 0);
    expect(find.textContaining('books online'), findsOneWidget);
    await expectAccessible(tester);
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(push.enables, 1);
    expect(banner, findsNothing);
  });

  testWidgets('stays closed once closed', (tester) async {
    final push = _FakePush(PushState.notAsked);
    await _pump(tester, push, patient: true);
    expect(find.textContaining('appointment reminders'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await _pump(tester, push, patient: true);
    expect(banner, findsNothing);
    expect(push.enables, 0);
  });

  testWidgets('dismissing the system prompt keeps the offer', (tester) async {
    await _pump(
      tester,
      _FakePush(PushState.notAsked, afterEnable: PushState.notAsked),
    );
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(banner, findsOneWidget);
  });

  for (final state in [
    PushState.on,
    PushState.off,
    PushState.blocked,
    PushState.unsupported,
  ]) {
    testWidgets('is not shown when notifications are ${state.name}', (
      tester,
    ) async {
      await _pump(tester, _FakePush(state));
      expect(banner, findsNothing);
    });
  }
}
