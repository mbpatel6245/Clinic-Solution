import 'package:clinic_solution/core/platform/scoped_clinic_callable.dart';
import 'package:clinic_solution/features/owner/data/owner_dashboard_repository.dart';
import 'package:clinic_solution/features/owner/presentation/owner_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _stats = {
  'totals': {
    'clinics': 2,
    'patients': 42,
    'staff': 6,
    'appointments_30d': 17,
    'web_requests_open': 3,
    'invoiced_30d': 12000,
    'collected_30d': 9000,
    'records_this_month': 55,
    'pending_signups': 1,
    'deletion_requests': 1,
  },
  'clinics': [
    {
      'id': 'c1',
      'name': 'Maruti Clinic',
      'code': 'MARUTI',
      'active': true,
      'patients': 40,
      'staff': 5,
      'appointments_30d': 15,
      'upcoming': 4,
      'web_requests_open': 3,
      'invoiced_30d': 12000,
      'collected_30d': 9000,
      'records_this_month': 50,
      'record_limit': 100,
      'plan': 'Free',
      'plan_status': 'none',
      'published': true,
    },
    {'id': 'c2', 'name': 'Second', 'active': false, 'plan': 'Solo'},
  ],
};

Widget _host(OwnerDashboardRepository repo) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(child: OwnerDashboard(repository: repo)),
  ),
);

void main() {
  test('parses statistics from the server', () {
    final s = OwnerStats.fromMap(_stats);
    expect(s.total('patients'), 42);
    expect(s.total('missing'), 0);
    expect(s.clinics.first.usage, 0.5);
    expect(s.clinics.first.published, isTrue);
    expect(s.clinics.last.active, isFalse);
    expect(s.clinics.last.recordLimit, isNull);
    expect(s.clinics.last.usage, isNull);
  });

  testWidgets('shows totals, clinic rows and closes a deletion request', (
    tester,
  ) async {
    final calls = <Map<String, Object?>>[];
    final repo = OwnerDashboardRepository(
      call: (input) async {
        calls.add(input);
        return input['action'] == 'stats'
            ? Map<String, dynamic>.from(_stats)
            : {'status': 'done'};
      },
      deletions: () => Stream.value(const [
        DeletionRequest(uid: 'u9', email: 'gone@example.com', role: 'patient'),
      ]),
    );
    await tester.binding.setSurfaceSize(const Size(1400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();

    expect(find.text('Platform statistics'), findsOneWidget);
    expect(find.text('42'), findsOneWidget);
    expect(find.text('Maruti Clinic'), findsOneWidget);
    expect(find.text('50 / 100'), findsOneWidget);
    expect(find.text('Solo'), findsOneWidget);
    expect(find.text('gone@example.com'), findsOneWidget);

    await tester.tap(find.byKey(const Key('owner-done-u9')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('owner-confirm-done')));
    await tester.pumpAndSettle();
    expect(calls.map((c) => c['action']), contains('closeDeletion'));
    expect(
      calls.firstWhere((c) => c['action'] == 'closeDeletion')['uid'],
      'u9',
    );
    // Refreshes the statistics after closing.
    expect(calls.where((c) => c['action'] == 'stats').length, 2);
  });

  testWidgets('tells a non-owner they cannot see statistics', (tester) async {
    final repo = OwnerDashboardRepository(
      call: (_) async => throw const ClinicCallableFailure('permission-denied'),
      deletions: () => Stream.value(const []),
    );
    await tester.pumpWidget(_host(repo));
    await tester.pumpAndSettle();
    expect(
      find.text('Only the product owner can see platform statistics.'),
      findsOneWidget,
    );
    expect(find.text('No open deletion requests.'), findsOneWidget);
  });
}
