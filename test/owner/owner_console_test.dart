import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/core/platform/scoped_clinic_callable.dart';
import 'package:clinic_solution/features/announcements/platform_announcement.dart';
import 'package:clinic_solution/features/owner/data/owner_dashboard_repository.dart';
import 'package:clinic_solution/features/owner/presentation/owner_accounts_page.dart';
import 'package:clinic_solution/features/owner/presentation/owner_clinics_page.dart';
import 'package:clinic_solution/features/owner/presentation/owner_overview_page.dart';
import 'package:clinic_solution/features/owner/presentation/owner_plans_page.dart';
import 'package:clinic_solution/features/payments/data/payments_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/accessibility.dart';
import 'owner_fixtures.dart';

Future<void> _pump(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(1400, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: page)));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('statistics parse, with old servers too', () {
    final s = OwnerStats.fromMap(ownerStatsFixture);
    expect(s.clinics.first.usage, 0.9);
    expect(s.clinics[1].paymentDue, isTrue);
    expect(s.trash.single.name, 'Old Clinic');
    expect(OwnerStats.fromMap(const {}).trash, isEmpty);
    expect(s.clinics.last.grantUntil, isNull);
  });

  testWidgets('the overview shows income and what needs attention', (
    tester,
  ) async {
    final server = FakeOwnerServer();
    final opened = <AppFeature>[];
    await _pump(
      tester,
      OwnerOverviewPage(
        console: server.console,
        onOpen: opened.add,
        announcement: Stream.value(null),
      ),
    );
    expect(find.text('₹4,998'), findsOneWidget);
    expect(find.text('New sign-ups to approve: 1'), findsOneWidget);
    expect(
      find.text('Maruti Clinic: 90 of 100 records used this month'),
      findsOneWidget,
    );
    await tester.tap(find.text('Open').first);
    expect(opened, [AppFeature.ownerClinics]);
    expect(server.console.clinicId, 'c1');

    await tester.tap(find.byKey(const Key('owner-announce')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('owner-announce-text')),
      'Maintenance tonight',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('owner-announce-save')));
    await tester.pumpAndSettle();
    expect(server.last('setAnnouncement')!['message'], 'Maintenance tonight');
  });

  testWidgets('a clinic is deleted from its page after confirming', (
    tester,
  ) async {
    final server = FakeOwnerServer();
    await _pump(
      tester,
      OwnerClinicsPage(
        console: server.console,
        onEnter: (_) {},
        onCreate: () {},
        onApprove: (_, _) async => false,
        billing: Stream.value(billingFixture),
      ),
    );
    await tester.enterText(
      find.byKey(const Key('owner-clinic-search')),
      'maru',
    );
    await tester.pump();
    expect(find.text('Shanti Clinic'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('clinic-c1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('owner-delete-clinic')));
    await tester.pumpAndSettle();
    expect(server.last('trashClinic'), isNull);
    await tester.tap(find.byKey(const Key('owner-confirm')));
    await tester.pumpAndSettle();
    expect(server.last('trashClinic')!['clinicId'], 'c1');
    // Back on the list, where it can be restored.
    expect(find.text('Deleted clinics'), findsOneWidget);
  });

  testWidgets('opening a page again shows what changed since', (tester) async {
    final server = FakeOwnerServer()..statsAnswer = const {'clinics': []};
    await _pump(
      tester,
      OwnerClinicsPage(
        console: server.console,
        onEnter: (_) {},
        onCreate: () {},
        onApprove: (_, _) async => false,
      ),
    );
    expect(find.textContaining('No clinics yet'), findsOneWidget);
    server.statsAnswer = ownerStatsFixture;
    server.console.pageOpened();
    await tester.pumpAndSettle();
    expect(find.text('Maruti Clinic'), findsOneWidget);
  });

  testWidgets('a clinic that registered itself waits on the Clinics page', (
    tester,
  ) async {
    final server = FakeOwnerServer();
    final approved = <String>[];
    Map<String, String> offered = const {};
    await _pump(
      tester,
      OwnerClinicsPage(
        console: server.console,
        onEnter: (_) {},
        onCreate: () {},
        onApprove: (request, clinics) async {
          approved.add('${request.uid} ${request.clinicName} ${request.role}');
          offered = clinics;
          return true;
        },
      ),
    );
    expect(find.text('Waiting for approval (1)'), findsOneWidget);
    expect(find.text('Shah Clinic'), findsOneWidget);
    // Approved accounts and people without a clinic request are not listed.
    expect(find.byKey(const ValueKey('request-u1')), findsNothing);
    await expectAccessible(tester);

    final before = server.calls.where((c) => c['action'] == 'accounts').length;
    await tester.tap(find.byKey(const ValueKey('request-approve-n1')));
    await tester.pumpAndSettle();
    expect(approved, ['n1 Shah Clinic doctor']);
    expect(offered['c1'], 'Maruti Clinic');
    expect(
      server.calls.where((c) => c['action'] == 'accounts').length,
      before + 1,
    );

    await tester.tap(find.byKey(const ValueKey('request-reject-n1')));
    await tester.pumpAndSettle();
    expect(server.last('deleteAccount'), isNull);
    await tester.tap(find.byKey(const Key('owner-confirm')));
    await tester.pumpAndSettle();
    expect(server.last('deleteAccount')!['uid'], 'n1');
  });

  testWidgets('waiting clinics that cannot load say so', (tester) async {
    final server = FakeOwnerServer()..refuse['accounts'] = Exception('offline');
    await _pump(
      tester,
      OwnerClinicsPage(
        console: server.console,
        onEnter: (_) {},
        onCreate: () {},
        onApprove: (_, _) async => false,
      ),
    );
    expect(find.text('Waiting for approval'), findsOneWidget);
    expect(find.text('Maruti Clinic'), findsOneWidget);
    server.refuse.clear();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Shah Clinic'), findsOneWidget);
  });

  testWidgets('a clinic is deleted straight from the list', (tester) async {
    final server = FakeOwnerServer();
    var created = 0;
    await _pump(
      tester,
      OwnerClinicsPage(
        console: server.console,
        onEnter: (_) {},
        onCreate: () => created++,
        onApprove: (_, _) async => false,
      ),
    );
    await tester.tap(find.byKey(const Key('owner-new-clinic')));
    expect(created, 1);
    await tester.tap(find.byKey(const ValueKey('clinic-delete-c1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('owner-confirm')));
    await tester.pumpAndSettle();
    expect(server.last('trashClinic')!['clinicId'], 'c1');
    server.console.showClinics('paying');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('clinic-c1')), findsNothing);
    expect(find.byKey(const ValueKey('clinic-c2')), findsOneWidget);
  });

  testWidgets('a refused delete says why and stays on the clinic', (
    tester,
  ) async {
    final server = FakeOwnerServer()
      ..refuse['trashClinic'] = const ClinicCallableFailure(
        'failed-precondition',
        message: 'subscription-active',
      );
    server.console.openClinic('c1');
    await _pump(
      tester,
      OwnerClinicsPage(
        console: server.console,
        onEnter: (_) {},
        onCreate: () {},
        onApprove: (_, _) async => false,
      ),
    );
    await tester.tap(find.byKey(const Key('owner-delete-clinic')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('owner-confirm')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Razorpay still charges'), findsOneWidget);
    await tester.tap(find.byKey(const Key('owner-refused-close')));
    await tester.pumpAndSettle();
    expect(server.console.clinicId, 'c1');
  });

  testWidgets('deleting for good needs the clinic name typed', (tester) async {
    final server = FakeOwnerServer();
    await _pump(
      tester,
      OwnerClinicsPage(
        console: server.console,
        onEnter: (_) {},
        onCreate: () {},
        onApprove: (_, _) async => false,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('purge-t1')));
    await tester.pumpAndSettle();
    FilledButton confirm() =>
        tester.widget(find.byKey(const Key('owner-confirm')));
    expect(confirm().onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('owner-confirm-field')),
      'old clinic',
    );
    await tester.pump();
    expect(confirm().onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('owner-confirm')));
    await tester.pumpAndSettle();
    expect(server.last('purgeClinic')!['confirmName'], 'old clinic');
  });

  testWidgets('a deleted clinic shows its erase date and can be kept', (
    tester,
  ) async {
    final server = FakeOwnerServer();
    await _pump(
      tester,
      OwnerClinicsPage(
        console: server.console,
        onEnter: (_) {},
        onCreate: () {},
        onApprove: (_, _) async => false,
      ),
    );
    expect(
      find.textContaining('Records will be erased on Mar 15, 2027'),
      findsOneWidget,
    );
    server.statsAnswer = {
      ...ownerStatsFixture,
      'trash': [
        {'id': 't1', 'name': 'Old Clinic', 'kept': true, 'erase_at': null},
      ],
    };
    await tester.tap(find.byKey(const ValueKey('keep-t1')));
    await tester.pumpAndSettle();
    expect(server.last('keepDeletedClinic')!['keep'], isTrue);
    expect(find.textContaining('Records are kept until'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('keep-t1')));
    await tester.pumpAndSettle();
    expect(server.last('keepDeletedClinic')!['keep'], isFalse);
  });

  testWidgets('records left by a removed clinic can be erased', (tester) async {
    final server = FakeOwnerServer();
    await _pump(
      tester,
      OwnerClinicsPage(
        console: server.console,
        onEnter: (_) {},
        onCreate: () {},
        onApprove: (_, _) async => false,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('erase-ghost')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('owner-confirm-field')),
      'Gone Clinic',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('owner-confirm')));
    await tester.pumpAndSettle();
    expect(server.last('eraseLeftovers')!['clinicId'], 'ghost');
  });

  testWidgets('a clinic gets a free plan with its own limits', (tester) async {
    final server = FakeOwnerServer();
    server.console.openClinic('c1');
    await _pump(
      tester,
      OwnerClinicsPage(
        console: server.console,
        onEnter: (_) {},
        onCreate: () {},
        onApprove: (_, _) async => false,
        billing: Stream.value(billingFixture),
      ),
    );
    await tester.tap(find.byKey(const Key('owner-grant')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Solo').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('limit-doctors')).last,
      '3',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('grant-save')));
    await tester.pumpAndSettle();
    final sent = server.last('setPlanOverride')!;
    expect(sent['planCode'], 'solo_monthly');
    expect(sent['limits'], {'doctors': 3});
    expect(sent['until'], isNull);
  });

  testWidgets('plans are edited and limits applied after confirming', (
    tester,
  ) async {
    final server = FakeOwnerServer();
    await _pump(
      tester,
      OwnerPlansPage(
        console: server.console,
        onShowPaying: () {},
        billing: Stream.value(billingFixture),
      ),
    );
    await tester.tap(find.byKey(const Key('owner-enforce')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('owner-confirm')));
    await tester.pumpAndSettle();
    expect(server.last('setEnforcePlans')!['on'], isTrue);

    await tester.tap(find.byKey(const ValueKey('plan-edit-solo_monthly')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('limit-staff')), '');
    await tester.tap(find.byKey(const Key('plan-save')));
    await tester.pumpAndSettle();
    final sent = server.last('savePlan')!;
    expect(sent['amountPaise'], 149900);
    expect((sent['limits'] as Map)['staff'], isNull);
    expect((sent['limits'] as Map)['doctors'], 1);
  });

  testWidgets('accounts can be suspended; owner accounts cannot', (
    tester,
  ) async {
    final server = FakeOwnerServer();
    await _pump(
      tester,
      OwnerAccountsPage(console: server.console, onApprove: () {}),
    );
    // The roles held in the clinic, not the one chosen at sign-up.
    expect(
      find.text('Doctor, Receptionist · asha@example.com'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('account-menu-o')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('account-menu-u1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Suspend'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('owner-confirm-field')),
      'Left',
    );
    await tester.tap(find.byKey(const Key('owner-confirm')));
    await tester.pumpAndSettle();
    expect(server.last('setAccountSuspended'), containsPair('reason', 'Left'));
    await tester.tap(find.byKey(const ValueKey('owner-delete-u9')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('owner-confirm')));
    await tester.pumpAndSettle();
    expect(server.last('deleteAccount')!['uid'], 'u9');
  });

  testWidgets('a notice shows to staff until closed, not to patients', (
    tester,
  ) async {
    const notice = PlatformAnnouncement(id: '7', message: 'Back at 9 PM');
    Widget banner(bool patient) => PlatformAnnouncementBanner(
      key: ValueKey(patient),
      patient: patient,
      stream: Stream.value(notice),
    );
    await _pump(tester, banner(true));
    expect(find.text('Back at 9 PM'), findsNothing);
    await _pump(tester, banner(false));
    expect(find.text('Back at 9 PM'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('Back at 9 PM'), findsNothing);
  });

  test('the clinic app picks the better of the paid and the given plan', () {
    final plans = plansFrom(billingFixture);
    final soon = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    ClinicSubscription sub(Map<String, dynamic> m) =>
        ClinicSubscription.fromMap(m);
    expect(currentPlan(plans, null)!.code, 'free');
    expect(
      currentPlan(
        plans,
        sub({
          'override': {'plan_code': 'solo_monthly', 'until': soon},
        }),
      )!.code,
      'solo_monthly',
    );
    expect(
      currentPlan(
        plans,
        sub({
          'override': {'plan_code': 'solo_monthly', 'until': 5},
        }),
      )!.code,
      'free',
    );
  });
}
