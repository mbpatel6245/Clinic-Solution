import 'dart:async';

import 'package:clinic_solution/features/owner/data/owner_dashboard_repository.dart';
import 'package:clinic_solution/features/owner/data/paid_services_repository.dart';
import 'package:clinic_solution/features/owner/presentation/paid_services_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeRepo extends PaidServicesRepository {
  _FakeRepo(this.paid, this.notify);
  final Map<String, dynamic>? paid, notify;
  final savedRules = <Map<String, PaidServiceRule>>[];
  final savedChannels = <Map<String, bool>>[];

  @override
  Stream<Map<String, dynamic>?> paidSettings() => Stream.value(paid);
  @override
  Stream<Map<String, dynamic>?> notificationSettings() => Stream.value(notify);
  @override
  Future<void> saveRules(Map<String, PaidServiceRule> rules) async =>
      savedRules.add(rules);
  @override
  Future<void> saveChannels(Map<String, bool> channels) async =>
      savedChannels.add(channels);
}

final _stats = OwnerStats.fromMap({
  'totals': {'clinics': 2},
  'clinics': [
    {
      'id': 'c1',
      'name': 'Maruti Clinic',
      'paid_usage': {'ai': 7},
    },
    {'id': 'c2', 'name': 'Second'},
  ],
  'paid_usage': {'whatsapp': 120, 'ai': 7},
  'paid_configured': {'video': false, 'ai': true},
});

Widget _host(PaidServicesRepository repo) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: OwnerPaidServicesSection(
        stats: Future.value(_stats),
        repository: repo,
      ),
    ),
  ),
);

void main() {
  test('settings default to on with no limit and read channel switches', () {
    final s = PaidServiceSettings.fromMaps(
      {
        'services': {
          'ai': {
            'enabled': false,
            'monthly_limit': 50,
            'blocked_clinics': ['c2'],
          },
        },
      },
      {
        'channels': {'sms': false},
      },
    );
    expect(s.isOn('ai'), isFalse);
    expect(s.rule('ai').monthlyLimit, 50);
    expect(s.rule('ai').blocked, {'c2'});
    expect(s.isOn('video'), isTrue);
    expect(s.rule('video').monthlyLimit, 0);
    expect(s.isOn('sms'), isFalse);
    expect(s.isOn('whatsapp'), isTrue);
    expect(_stats.clinics.first.paidUsage['ai'], 7);
    expect(_stats.paidConfigured['video'], isFalse);
  });

  testWidgets('owner switches services, sets a limit and stops a clinic', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeRepo({}, {});
    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();

    expect(find.text('Paid services'), findsOneWidget);
    expect(find.text('This month: 120'), findsOneWidget);
    expect(find.text('Not set up on the server yet'), findsOneWidget);

    // A message channel goes to the Global notifications switch.
    await tester.tap(find.byKey(const ValueKey('paid-whatsapp-switch')));
    await tester.pumpAndSettle();
    expect(repo.savedChannels.single['whatsapp'], isFalse);
    expect(repo.savedChannels.single['email'], isTrue);

    // Other services use their own switch.
    await tester.tap(find.byKey(const ValueKey('paid-ai-switch')));
    await tester.pumpAndSettle();
    expect(repo.savedRules.last['ai']!.enabled, isFalse);

    await tester.tap(find.byKey(const ValueKey('paid-video-limit')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('paid-limit-field')), 'x');
    await tester.tap(find.byKey(const ValueKey('paid-limit-save')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a whole number up to 1,000,000.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('paid-limit-field')),
      '40',
    );
    await tester.tap(find.byKey(const ValueKey('paid-limit-save')));
    await tester.pumpAndSettle();
    expect(repo.savedRules.last['video']!.monthlyLimit, 40);

    await tester.tap(find.byKey(const ValueKey('paid-ai-clinics')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('This month: 7'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('paid-clinic-c2')));
    await tester.tap(find.byKey(const ValueKey('paid-clinics-save')));
    await tester.pumpAndSettle();
    expect(repo.savedRules.last['ai']!.blocked, {'c2'});
  });

  testWidgets('a load failure says so', (tester) async {
    final repo = _ErrorRepo();
    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();
    expect(find.text('Could not load paid services.'), findsOneWidget);
  });
}

class _ErrorRepo extends _FakeRepo {
  _ErrorRepo() : super(null, null);
  @override
  Stream<Map<String, dynamic>?> paidSettings() => Stream.error('denied');
}
