import 'dart:math' as math;

import 'package:clinic_solution/core/design/app_theme.dart';
import 'package:clinic_solution/ui/widgets/app_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

Widget _app(Widget child) => MaterialApp(
  theme: AppTheme.light,
  home: Scaffold(body: Center(child: child)),
);

void main() {
  test('text colours keep 4.5:1 on every background they are used on', () {
    const backgrounds = [
      AppColors.surface,
      AppColors.canvas,
      AppColors.navigation,
      AppColors.soft,
    ];
    for (final text in [
      AppColors.primary,
      AppColors.primaryDark,
      AppColors.ink,
      AppColors.inkMuted,
      AppColors.info,
      AppColors.warning,
      AppColors.danger,
    ]) {
      for (final background in backgrounds) {
        expect(
          _contrast(text, background),
          greaterThanOrEqualTo(4.5),
          reason: '$text on $background',
        );
      }
    }
    for (final (text, background) in [
      (AppColors.info, AppColors.infoSoft),
      (AppColors.warning, AppColors.warningSoft),
      (AppColors.danger, AppColors.dangerSoft),
      (AppColors.allergy, AppColors.allergySoft),
      (AppColors.inverse, AppColors.primary),
    ]) {
      expect(_contrast(text, background), greaterThanOrEqualTo(4.5));
    }
  });

  test('control outlines keep 3:1', () {
    for (final background in [AppColors.surface, AppColors.canvas]) {
      expect(_contrast(AppColors.control, background), greaterThanOrEqualTo(3));
    }
    final border =
        AppTheme.light.inputDecorationTheme.enabledBorder!
            as OutlineInputBorder;
    expect(border.borderSide.color, AppColors.control);
  });

  testWidgets('page and section titles are headings', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        const Column(
          children: [
            AppPageHeading(title: 'Patients'),
            AppSection(title: 'Directory', child: Text('Nobody yet')),
          ],
        ),
      ),
    );
    final page = tester.getSemantics(find.text('Patients'));
    expect(page, isSemantics(label: 'Patients', isHeader: true));
    expect(page.headingLevel, 1);
    final section = tester.getSemantics(find.text('Directory'));
    expect(section, isSemantics(label: 'Directory', isHeader: true));
    expect(section.headingLevel, 2);
    semantics.dispose();
  });

  testWidgets('a labelled field is named even when it is filled in', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(const LabelledField(label: 'Reason', child: TextField())),
    );
    await tester.enterText(find.byType(TextField), 'Travel');
    await tester.pump();
    expect(
      tester.getSemantics(find.byType(TextField)),
      isSemantics(label: 'Reason', value: 'Travel', isTextField: true),
    );
    semantics.dispose();
  });

  testWidgets('a picker field works from the keyboard and shows focus', (
    tester,
  ) async {
    var opened = 0;
    await tester.pumpWidget(
      _app(
        AppPickerField(
          label: 'Visit time',
          value: '10:30',
          icon: Icons.schedule,
          onTap: () => opened++,
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(
      tester.widget<InputDecorator>(find.byType(InputDecorator)).isFocused,
      isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(opened, 1);
    final semantics = tester.ensureSemantics();
    await tester.pump();
    expect(
      tester.getSemantics(find.byType(AppPickerField)),
      isSemantics(isButton: true, hasTapAction: true),
    );
    semantics.dispose();
    await expectAccessible(tester);
  });

  testWidgets('loading indicators say they are loading', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(const Column(children: [AppSpinner(), AppLoadingBar()])),
    );
    expect(find.bySemanticsLabel('Loading'), findsNWidgets(2));
    semantics.dispose();
  });

  testWidgets('a focused button has a dark ring', (tester) async {
    await tester.pumpWidget(
      _app(FilledButton(onPressed: () {}, child: const Text('Save'))),
    );
    BorderSide side() =>
        (tester
                    .widget<Material>(
                      find.descendant(
                        of: find.byType(FilledButton),
                        matching: find.byType(Material),
                      ),
                    )
                    .shape!
                as OutlinedBorder)
            .side;
    expect(side().width, isNot(2));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(side(), const BorderSide(color: AppColors.ink, width: 2));
  });
}
