import 'dart:async';
import 'dart:math' as math;

import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/core/design/app_theme.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/features/patient_portal/data/patient_portal_repository.dart';
import 'package:clinic_solution/features/patient_portal/presentation/patient_portal_sections.dart';
import 'package:clinic_solution/ui/views/home/enterprise/enterprise_screens.dart';
import 'package:clinic_solution/ui/widgets/app_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../visual/visual_harness.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

class _ConsentRepository extends PatientPortalRepository {
  _ConsentRepository(ClinicStore store, this.saved)
    : super('c1', store: store, command: (_) async => {});
  final Stream<PortalConsents> saved;
  @override
  Stream<PortalConsents> consents(String patientId) => saved;
}

class _NoStore extends Fake implements ClinicStore {}

Widget _app(Widget child) =>
    reviewApp(Scaffold(body: SingleChildScrollView(child: child)));

SwitchListTile _tile(WidgetTester tester, Finder finder) =>
    tester.widget<SwitchListTile>(finder);

void main() {
  // WCAG 1.4.11: a control's shape needs 3:1 against what is behind it.
  // Locked switches are exempt, but have to stay visible too.
  test('switches stand out from every panel colour', () {
    final theme = AppTheme.forLocale(const Locale('en')).switchTheme;
    for (final background in [
      AppColors.surface,
      AppColors.canvas,
      AppColors.soft,
    ]) {
      for (final locked in [false, true]) {
        final off = {if (locked) WidgetState.disabled};
        final on = {...off, WidgetState.selected};
        final least = locked ? 2.5 : 3.0;
        for (final color in [
          theme.trackOutlineColor!.resolve(off)!,
          theme.trackColor!.resolve(on)!,
        ]) {
          expect(_contrast(color, background), greaterThan(least));
        }
        for (final states in [off, on]) {
          expect(
            _contrast(
              theme.thumbColor!.resolve(states)!,
              theme.trackColor!.resolve(states)!,
            ),
            greaterThan(least),
          );
        }
      }
    }
  });

  testWidgets('a module switch moves at once, then waits for the save', (
    tester,
  ) async {
    final save = Completer<void>();
    var calls = 0;
    await tester.pumpWidget(
      _app(
        ModuleSwitchList(
          enabled: const {ClinicModule.patients},
          locked: (m) => m == ClinicModule.patients,
          subtitle: (_, on) => '$on',
          onChanged: (_, _) {
            calls++;
            return save.future;
          },
        ),
      ),
    );
    final pharmacy = find.byKey(const ValueKey('module-pharmacy'));
    final billing = find.byKey(const ValueKey('module-billing'));
    expect(
      _tile(tester, find.byKey(const ValueKey('module-patients'))).onChanged,
      isNull,
    );
    await tester.tap(pharmacy);
    await tester.pump();
    expect(_tile(tester, pharmacy).value, isTrue);
    expect(_tile(tester, billing).onChanged, isNull);
    save.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(_tile(tester, pharmacy).value, isFalse);
    expect(_tile(tester, billing).onChanged, isNotNull);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('a saved module switch keeps its place when data arrives early', (
    tester,
  ) async {
    final save = Completer<void>();
    var enabled = <ClinicModule>{};
    late StateSetter refresh;
    await tester.pumpWidget(
      _app(
        StatefulBuilder(
          builder: (context, setState) {
            refresh = setState;
            return ModuleSwitchList(
              enabled: enabled,
              subtitle: (_, on) => '$on',
              onChanged: (_, _) => save.future,
            );
          },
        ),
      ),
    );
    final pharmacy = find.byKey(const ValueKey('module-pharmacy'));
    await tester.tap(pharmacy);
    refresh(() => enabled = {ClinicModule.pharmacy});
    await tester.pump();
    expect(_tile(tester, pharmacy).value, isTrue);
    save.complete();
    await tester.pumpAndSettle();
    expect(_tile(tester, pharmacy).value, isTrue);
  });

  testWidgets('consent switches wait for the saved choices', (tester) async {
    final saved = StreamController<PortalConsents>();
    addTearDown(saved.close);
    await tester.pumpWidget(
      _app(
        PortalProfileSection(
          repository: _ConsentRepository(_NoStore(), saved.stream),
          patientId: 'p1',
        ),
      ),
    );
    await tester.pump();
    final tiles = find.byType(SwitchListTile);
    expect(tiles, findsNWidgets(4));
    expect(_tile(tester, tiles.first).onChanged, isNull);
    saved.add(const PortalConsents(email: true));
    await tester.pumpAndSettle();
    expect(_tile(tester, tiles.first).onChanged, isNotNull);
    expect(_tile(tester, tiles.at(2)).value, isTrue);
  });

  testWidgets('switch review render', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    Widget rows(void Function(bool)? changed) => Column(
      children: [
        for (final on in [true, false])
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              '${changed == null ? 'Locked' : 'Can be changed'}, '
              '${on ? 'on' : 'off'}',
            ),
            value: on,
            onChanged: changed,
          ),
      ],
    );
    Widget states(BuildContext context, String title, bool old) => Theme(
      data: old
          ? Theme.of(context).copyWith(switchTheme: const SwitchThemeData())
          : Theme.of(context),
      child: AppSection(
        title: title,
        child: Column(children: [rows((_) {}), rows(null)]),
      ),
    );
    await captureScreen(
      tester,
      'switches',
      reviewApp(
        Scaffold(
          body: Builder(
            builder: (context) => Padding(
              padding: const EdgeInsets.all(24),
              child: ResponsiveGrid(
                minimumItemWidth: 340,
                children: [
                  states(context, 'Before', true),
                  states(context, 'After', false),
                ],
              ),
            ),
          ),
        ),
      ),
      width: 860,
      height: 380,
    );
    await captureScreen(
      tester,
      'module-switches',
      _app(
        Padding(
          padding: const EdgeInsets.all(24),
          child: AppSection(
            title: 'Purchased modules',
            child: ModuleSwitchList(
              enabled: const {
                ClinicModule.patients,
                ClinicModule.clinical,
                ClinicModule.billing,
              },
              locked: (m) =>
                  m == ClinicModule.patients || m == ClinicModule.clinical,
              subtitle: (_, on) => on ? 'On' : 'Off',
              onChanged: (_, _) async {},
            ),
          ),
        ),
      ),
      width: 860,
      height: 1000,
    );
  });
}
