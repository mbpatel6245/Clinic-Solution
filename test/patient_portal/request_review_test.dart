import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/features/patient_portal/data/patient_portal_repository.dart';
import 'package:clinic_solution/features/patient_portal/presentation/patient_request_dialogs.dart';
import 'package:clinic_solution/features/patient_portal/presentation/request_review_pages.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility.dart';

class _Unused implements ClinicStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

var _ids = 0;

class _Repo extends PatientPortalRepository {
  _Repo(PortalCommand command)
    : super('c1', store: _Unused(), command: command);
  @override
  String newOperationId() => 'op${_ids++}';
}

final _future = DateTime.now().add(const Duration(days: 3));
final _start = DateTime(_future.year, _future.month, _future.day, 10, 30);

PortalRequest _reschedule({String status = 'pending'}) => PortalRequest(
  id: 'q1',
  kind: 'reschedule',
  scope: 'logistics',
  status: status,
  patientId: 'p1',
  patientName: 'Rajesh Kumar',
  originalStart: _start,
  proposedStart: _start.add(const Duration(days: 1)),
  offeredStart: status == 'offered'
      ? _start.add(const Duration(days: 1, hours: 1))
      : null,
  reason: 'Work meeting',
  reviewNote: status == 'offered' ? 'Closest free time' : '',
);

PortalRequest _billing({String status = 'pending', double? approved}) =>
    PortalRequest(
      id: 'b1',
      kind: 'billing_review',
      scope: 'billing',
      status: status,
      patientId: 'p1',
      patientName: 'Rajesh Kumar',
      invoiceId: 'inv1',
      invoiceTotal: 1000,
      invoicePaid: 900,
      field: 'refund',
      approvedAmount: approved,
      reason: 'Charged twice for the lab test',
      reviewNote: status == 'pending' ? '' : 'Duplicate lab line',
    );

Future<void> _pump(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(1400, 1400);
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
  testWidgets('staff offer needs a note and leaves the booking alone', (
    tester,
  ) async {
    final calls = <Map<String, Object?>>[];
    final repo = _Repo((input) async {
      calls.add(input);
      return const {'status': 'offered'};
    });
    await _pump(
      tester,
      StaffRequestReviewPage(repository: repo, request: _reschedule()),
    );
    expect(find.text('Review reschedule request'), findsWidgets);
    await tester.tap(find.text('Send offer for this time'));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    expect(calls, isEmpty);
    await tester.enterText(
      find.byKey(const ValueKey('review-note')),
      'Tuesday is full, this is the closest time',
    );
    await tester.tap(find.text('Send offer for this time'));
    await tester.pumpAndSettle();
    expect(calls.single['kind'], 'reviewRequest');
    expect(calls.single['decision'], 'offer');
    expect(calls.single['requestId'], 'q1');
    expect(
      DateTime.parse(calls.single['start']! as String),
      _start.add(const Duration(days: 1)).toUtc(),
    );
  });

  testWidgets('patient accepts an offer only after reviewing it', (
    tester,
  ) async {
    final calls = <Map<String, Object?>>[];
    final repo = _Repo((input) async {
      calls.add(input);
      return const {'status': 'approved'};
    });
    await _pump(
      tester,
      PatientRequestPage(
        repository: repo,
        request: _reschedule(status: 'offered'),
      ),
    );
    expect(find.text('Review your new appointment offer'), findsWidgets);
    await tester.tap(find.text('Accept and confirm new time'));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    expect(calls, isEmpty);
    await tester.tap(find.byKey(const ValueKey('offer-reviewed')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accept and confirm new time'));
    await tester.pumpAndSettle();
    expect(calls.single['kind'], 'respondOffer');
    expect(calls.single['accept'], true);
    expect(find.text('Clinic response available'), findsOneWidget);
  });

  testWidgets('a taken offered time shows the unavailable state', (
    tester,
  ) async {
    final repo = _Repo(
      (_) async => throw const PortalFailure('already-exists'),
    );
    await _pump(
      tester,
      PatientRequestPage(
        repository: repo,
        request: _reschedule(status: 'offered'),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('offer-reviewed')));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    await tester.tap(find.text('Accept and confirm new time'));
    await tester.pumpAndSettle();
    expect(find.text('That appointment time is unavailable'), findsWidgets);
    expect(find.text('Accept and confirm new time'), findsNothing);
    expect(find.byKey(const ValueKey('offer-decline')), findsOneWidget);
  });

  testWidgets('billing approval is explained, capped and moves no money', (
    tester,
  ) async {
    final calls = <Map<String, Object?>>[];
    final repo = _Repo((input) async {
      calls.add(input);
      return const {'status': 'approved'};
    });
    await _pump(
      tester,
      StaffRequestReviewPage(repository: repo, request: _billing()),
    );
    expect(find.text('Billing adjustment request'), findsWidgets);
    expect(find.textContaining('No adjustment approved'), findsOneWidget);
    await tester.tap(find.text('Approve and record'));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    expect(calls, isEmpty, reason: 'a note is required');
    await tester.enterText(
      find.byKey(const ValueKey('review-note')),
      'Lab test was billed twice',
    );
    await tester.enterText(find.byKey(const ValueKey('review-amount')), '950');
    await tester.tap(find.text('Approve and record'));
    await tester.pumpAndSettle();
    expect(calls, isEmpty, reason: 'more than was paid');
    await tester.enterText(find.byKey(const ValueKey('review-amount')), '200');
    await tester.tap(find.text('Approve and record'));
    await tester.pumpAndSettle();
    expect(calls.single['kind'], 'reviewRequest');
    expect(calls.single['decision'], 'approve');
    expect(calls.single['amount'], 200);
  });

  testWidgets('patient sees an approved amount that is not yet refunded', (
    tester,
  ) async {
    final repo = _Repo((_) async => const {});
    await _pump(
      tester,
      PatientRequestPage(
        repository: repo,
        request: _billing(status: 'approved', approved: 200),
      ),
    );
    expect(find.text('Approved, not yet refunded'), findsOneWidget);
    expect(find.textContaining('not yet refunded'), findsWidgets);
    expect(find.textContaining('200'), findsWidgets);
  });

  testWidgets('records copy request needs a scope before sending', (
    tester,
  ) async {
    final calls = <Map<String, Object?>>[];
    final repo = _Repo((input) async {
      calls.add(input);
      return const {'status': 'pending'};
    });
    await _pump(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () =>
                showDataCopyRequestDialog(context, repository: repo),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    await tester.tap(find.byKey(const ValueKey('request-send')));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    expect(find.textContaining('at least 5'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('request-scope')),
      'Visit notes and lab reports from 2026',
    );
    await tester.tap(find.byKey(const ValueKey('request-send')));
    await tester.pumpAndSettle();
    expect(calls.single['kind'], 'requestDataCopy');
    expect(calls.single['scope'], 'Visit notes and lab reports from 2026');
    expect(find.byType(AlertDialog), findsNothing);
  });
}
