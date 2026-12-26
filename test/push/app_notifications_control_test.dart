import 'package:clinic_solution/core/platform/push_notifications.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:clinic_solution/ui/widgets/app_notifications_control.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePush implements PushControls {
  _FakePush(this.current, {this.afterEnable = PushState.on});
  PushState current;
  final PushState afterEnable;
  int enables = 0, disables = 0, tests = 0;
  bool testFails = false;
  @override
  Future<void> sendTest() async {
    tests++;
    if (testFails) throw StateError('no');
  }

  @override
  Future<PushState> state() async => current;
  @override
  Future<PushState> enable() async {
    enables++;
    return current = afterEnable;
  }

  @override
  Future<PushState> disable() async {
    disables++;
    return current = PushState.off;
  }
}

Future<void> _pump(WidgetTester tester, PushControls push) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: AppNotificationsControl(push: push)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('never prompts on its own; Turn on asks, then shows on', (
    tester,
  ) async {
    final push = _FakePush(PushState.notAsked);
    await _pump(tester, push);
    expect(push.enables, 0, reason: 'no permission prompt without a tap');
    expect(find.text('Off'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('push-turn-on')));
    await tester.pumpAndSettle();
    expect(push.enables, 1);
    expect(find.text('On for this device'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('push-turn-off')));
    await tester.pumpAndSettle();
    expect(push.disables, 1);
    expect(find.byKey(const ValueKey('push-turn-on')), findsOneWidget);
  });

  testWidgets('a test goes to this device, and a failure is said', (
    tester,
  ) async {
    final push = _FakePush(PushState.on);
    await _pump(tester, push);
    await tester.tap(find.byKey(const ValueKey('push-send-test')));
    await tester.pump();
    expect(push.tests, 1);
    expect(find.textContaining('about 10 seconds'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    push.testFails = true;
    await tester.tap(find.byKey(const ValueKey('push-send-test')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('could not be sent'), findsOneWidget);
  });

  testWidgets('a refused prompt explains device settings, with no button', (
    tester,
  ) async {
    await _pump(tester, _FakePush(PushState.blocked));
    expect(find.text('Blocked in device settings'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('desktop builds say where notifications work', (tester) async {
    await _pump(tester, _FakePush(PushState.unsupported));
    expect(find.textContaining('Android and iPhone apps'), findsOneWidget);
  });
}
