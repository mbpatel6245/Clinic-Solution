import 'package:clinic_solution/core/platform/scoped_clinic_callable.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/branches/data/branches_repository.dart';
import 'package:clinic_solution/features/branches/presentation/clinic_branches_section.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Unused implements ClinicStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo extends BranchesRepository {
  _Repo(BranchCommand command, this.list)
    : super('main', store: _Unused(), command: command);
  final List<ClinicProfile> list;
  @override
  Stream<List<ClinicProfile>> branches() => Stream.value(list);
  @override
  String newOperationId() => 'op1';
}

const _main = ClinicProfile(
  id: 'main',
  name: 'Maruti Clinic',
  address: 'Adajan',
);

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(1200, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a Clinic plan with room adds a branch through the server', (
    tester,
  ) async {
    final calls = <Map<String, Object?>>[];
    var used = 1;
    final repo = _Repo((input) async {
      calls.add(input);
      if (input['action'] == 'create') used = 2;
      return {'used': used, 'limit': 2, 'canAdd': used < 2, 'branchId': 'b1'};
    }, const []);
    await _pump(
      tester,
      ClinicBranchesSection(
        clinic: _main,
        memberClinicIds: const ['main'],
        onSwitch: (_) async {},
        repository: repo,
      ),
    );
    expect(find.text('Branches and locations'), findsOneWidget);
    expect(
      find.text('1 of 2 locations used, including this clinic'),
      findsOneWidget,
    );
    expect(find.text('Main clinic'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Add branch'));
    await tester.pumpAndSettle();
    final confirm = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(FilledButton, 'Add branch'),
    );
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byType(TextField).first, 'Maruti Clinic Vesu');
    await tester.enterText(find.byType(TextField).at(1), 'Vesu, Surat');
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(calls.last, {'action': 'status'});
    final create = calls.firstWhere((c) => c['action'] == 'create');
    expect(create['operationId'], 'op1');
    expect(create['name'], 'Maruti Clinic Vesu');
    expect(create['address'], 'Vesu, Surat');
    expect(find.textContaining('Branch added'), findsOneWidget);
    expect(
      find.text('2 of 2 locations used, including this clinic'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add branch'))
          .onPressed,
      isNull,
      reason: 'the plan is full',
    );
  });

  testWidgets('a full plan explains the limit and lists branches', (
    tester,
  ) async {
    final switched = <String>[];
    final repo = _Repo(
      (input) async => input['action'] == 'restore'
          ? throw const ClinicCallableFailure(
              'failed-precondition',
              message: 'plan-limit-locations: this plan allows 1 location(s)',
            )
          : {'used': 2, 'limit': 1, 'canAdd': false, 'overLimit': true},
      const [
        ClinicProfile(id: 'b1', name: 'Maruti Vesu', parentClinicId: 'main'),
        ClinicProfile(
          id: 'b2',
          name: 'Maruti Pal',
          active: false,
          parentClinicId: 'main',
        ),
      ],
    );
    await _pump(
      tester,
      ClinicBranchesSection(
        clinic: _main,
        memberClinicIds: const ['main', 'b1'],
        onSwitch: (id) async => switched.add(id),
        repository: repo,
      ),
    );
    expect(
      find.textContaining('more locations than your plan'),
      findsOneWidget,
    );
    expect(find.text('Maruti Vesu'), findsOneWidget);
    expect(find.text('Archived'), findsOneWidget);
    await tester.tap(find.text('Switch to branch'));
    expect(switched, ['b1']);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Restore'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('a branch points to the main clinic and asks nothing', (
    tester,
  ) async {
    final calls = <Map<String, Object?>>[];
    await _pump(
      tester,
      ClinicBranchesSection(
        clinic: const ClinicProfile(
          id: 'b1',
          name: 'Maruti Vesu',
          parentClinicId: 'main',
          parentClinicName: 'Maruti Clinic',
        ),
        memberClinicIds: const ['b1'],
        onSwitch: (_) async {},
        repository: _Repo((input) async {
          calls.add(input);
          return const {};
        }, const []),
      ),
    );
    expect(
      find.textContaining('This is a branch of Maruti Clinic'),
      findsOneWidget,
    );
    expect(find.text('Add branch'), findsNothing);
    expect(calls, isEmpty);
  });

  test('server refusals become plain messages', () async {
    Future<String> reason(ClinicCallableFailure f) async {
      try {
        await _Repo((_) async => throw f, const []).status();
      } on BranchFailure catch (e) {
        return e.key;
      }
      return '';
    }

    expect(
      await reason(
        const ClinicCallableFailure(
          'failed-precondition',
          message: 'plan-limit-locations: x',
        ),
      ),
      'limitReached',
    );
    expect(
      await reason(
        const ClinicCallableFailure('already-exists', message: 'name-taken: x'),
      ),
      'nameTaken',
    );
    expect(
      await reason(const ClinicCallableFailure('permission-denied')),
      'notAllowed',
    );
    expect(
      await reason(const ClinicCallableFailure('unknown', uncertain: true)),
      'tryAgain',
    );
  });
}
