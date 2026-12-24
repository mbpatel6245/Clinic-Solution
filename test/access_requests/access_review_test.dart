import 'package:clinic_solution/core/platform/scoped_clinic_callable.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/features/access_requests/data/access_requests_repository.dart';
import 'package:clinic_solution/features/access_requests/presentation/access_request_pages.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility.dart';

class _Unused implements ClinicStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

var _ids = 0;

class _Repo extends AccessRequestsRepository {
  _Repo(AccessCommand command)
    : super('c1', store: _Unused(), command: command);
  @override
  String newOperationId() => 'op${_ids++}';
}

const _request = AccessRequest(
  id: 'r1',
  requesterUid: 'u1',
  requesterName: 'Priya Nair',
  requesterRoles: ['receptionist'],
  task: 'billing',
  detail: 'I take payments at the front desk every evening',
  status: 'pending',
  version: 3,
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
  testWidgets('decision needs a reason and sends the version it was read at', (
    tester,
  ) async {
    final calls = <Map<String, Object?>>[];
    final repo = _Repo((input) async {
      calls.add(input);
      return const {'status': 'approved'};
    });
    await _pump(tester, AccessReviewPage(repository: repo, request: _request));
    expect(find.text('Access review and team lifecycle'), findsOneWidget);
    expect(
      find.textContaining('Existing permissions unchanged'),
      findsOneWidget,
    );
    expect(find.textContaining('Priya Nair · Receptionist'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('access-decide')));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    expect(calls, isEmpty);
    await tester.tap(find.byKey(const ValueKey('access-decision-approve')));
    await tester.enterText(
      find.byKey(const ValueKey('access-note')),
      'Approved for evening desk payments',
    );
    await tester.tap(find.byKey(const ValueKey('access-decide')));
    await tester.pumpAndSettle();
    expect(calls.single['action'], 'decide');
    expect(calls.single['decision'], 'approve');
    expect(calls.single['version'], 3);
    expect(calls.single['requestId'], 'r1');
  });

  testWidgets('a stale request tells the administrator to reload', (
    tester,
  ) async {
    final repo = _Repo(
      (_) async => throw const ClinicCallableFailure('aborted'),
    );
    await _pump(tester, AccessReviewPage(repository: repo, request: _request));
    await tester.enterText(
      find.byKey(const ValueKey('access-note')),
      'Which payments exactly?',
    );
    await tester.tap(find.byKey(const ValueKey('access-decide')));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    expect(find.textContaining('changed since you opened it'), findsOneWidget);
  });

  testWidgets('staff request needs a task and a real reason', (tester) async {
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
            onPressed: () => showAccessRequestDialog(context, repository: repo),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    await tester.enterText(find.byKey(const ValueKey('access-detail')), 'pls');
    await tester.tap(find.byKey(const ValueKey('access-send')));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
    await tester.tap(find.byKey(const ValueKey('access-task-reports')));
    await tester.enterText(
      find.byKey(const ValueKey('access-detail')),
      'Monthly collection report for the owner',
    );
    await tester.tap(find.byKey(const ValueKey('access-send')));
    await tester.pumpAndSettle();
    expect(calls.single['action'], 'request');
    expect(calls.single['task'], 'reports');
    expect(find.byType(AlertDialog), findsNothing);
  });
}
