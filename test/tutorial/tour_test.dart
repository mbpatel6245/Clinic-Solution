import 'package:clinic_solution/core/design/app_theme.dart';
import 'package:clinic_solution/core/utils/locale_provider.dart';
import 'package:clinic_solution/features/tutorial/app_tour.dart';
import 'package:clinic_solution/features/tutorial/tour_screen.dart';
import 'package:clinic_solution/features/tutorial/tour_scenes.dart';
import 'package:clinic_solution/features/tutorial/tour_steps.dart';
import 'package:clinic_solution/l10n/app_languages.dart';
import 'package:clinic_solution/l10n/catalog/label_catalog.g.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/accessibility.dart';

Future<GoRouter> _open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
  bool video = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  Widget page(String name) => Scaffold(body: Text('page $name'));
  final router = GoRouter(
    initialLocation: '/tour',
    routes: [
      GoRoute(
        path: '/tour',
        builder: (_, _) => TourScreen(video: video),
      ),
      for (final path in ['/login', '/find', '/invite'])
        GoRoute(path: path, builder: (_, _) => page(path)),
      GoRoute(
        path: '/register',
        builder: (_, state) => page('register ${state.uri.query}'),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => LocaleProvider(restore: false),
      child: Builder(
        builder: (context) {
          final locale = context.watch<LocaleProvider>().locale;
          return MaterialApp.router(
            routerConfig: router,
            locale: locale,
            theme: AppTheme.forLocale(locale),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: AdaptiveTheme(child: child!),
            ),
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Future<void> _tap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('first start', () {
    Future<bool> due({
      bool signedIn = false,
      bool web = false,
      TargetPlatform platform = TargetPlatform.android,
    }) async {
      await AppTour.load(signedIn: signedIn, web: web, platform: platform);
      return AppTour.due;
    }

    test('phones show the guide until it is finished', () async {
      expect(await due(), isTrue);
      expect(await due(platform: TargetPlatform.iOS), isTrue);
      await AppTour.finish();
      expect(AppTour.due, isFalse);
      expect(await due(), isFalse);
    });

    test('the web and computers start on sign-in', () async {
      expect(await due(web: true), isFalse);
      expect(await due(platform: TargetPlatform.windows), isFalse);
      expect(await due(platform: TargetPlatform.linux), isFalse);
    });

    test('someone already signed in never gets it, also later', () async {
      expect(await due(signedIn: true), isFalse);
      expect(await due(), isFalse);
    });
  });

  testWidgets('clinic guide runs to registration and is remembered', (
    tester,
  ) async {
    await _open(tester);
    await expectAccessible(tester);
    await _tap(tester, 'I work at a clinic');
    for (final title in [
      'Run the front desk',
      'Write prescriptions',
      'Save typing with AI',
      'See patients by video',
      'Get your video fee first',
      'Keep bills clear',
      'Keep working offline',
    ]) {
      expect(find.text(title), findsOneWidget);
      await expectAccessible(tester);
      await _tap(tester, 'Continue');
    }
    expect(find.text('Step 8 of 8'), findsOneWidget);
    expect(find.text('Continue'), findsNothing);
    await expectAccessible(tester);
    await _tap(tester, 'Register your clinic');
    expect(find.text('page register for=clinic'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('APP_TOUR_SEEN'), isTrue);
  });

  testWidgets('patient guide can be swiped and ends at booking', (
    tester,
  ) async {
    await _open(tester);
    await _tap(tester, 'I am a patient');
    expect(find.text('Find a clinic and book'), findsOneWidget);
    for (var step = 2; step <= 6; step++) {
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Step $step of 6'), findsOneWidget);
    }
    await _tap(tester, 'Find a clinic and book a visit');
    expect(find.text('page /find'), findsOneWidget);
  });

  testWidgets('a build without video visits does not teach them', (
    tester,
  ) async {
    await _open(tester, video: false);
    await _tap(tester, 'I work at a clinic');
    expect(find.text('Step 1 of 6'), findsOneWidget);
    for (final audience in TourAudience.values) {
      expect(
        tourStepsFor(audience, video: false).map((step) => step.scene),
        isNot(anyOf(contains(TourScene.video), contains(TourScene.videoFee))),
      );
    }
  });

  testWidgets('skip opens sign-in', (tester) async {
    await _open(tester);
    await _tap(tester, 'Skip');
    expect(find.text('page /login'), findsOneWidget);
  });

  testWidgets('the phone back button goes one step back', (tester) async {
    await _open(tester);
    await _tap(tester, 'I am a patient');
    await _tap(tester, 'Continue');
    expect(find.text('Step 2 of 6'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Step 1 of 6'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Welcome to Uvilo'), findsOneWidget);
  });

  testWidgets('language can be changed before signing in', (tester) async {
    await _open(tester);
    await tester.tap(find.byTooltip('Language'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'हिन्दी'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Uvilo में आपका स्वागत है'), findsOneWidget);
  });

  testWidgets('fits a small phone with double text size', (tester) async {
    await _open(tester, size: const Size(320, 568), textScale: 2);
    for (final (audience, steps) in [
      ('I work at a clinic', 8),
      ('I am a patient', 6),
    ]) {
      await _tap(tester, audience);
      for (var step = 1; step < steps; step++) {
        await _tap(tester, 'Continue');
      }
      for (var step = 0; step < steps; step++) {
        await _tap(tester, 'Back');
      }
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('pictures stand still when motion is turned off', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Center(child: TourPicture(TourScene.queue)),
        ),
      ),
    );
    await tester.pump();
    final parts = tester.widgetList<FadeTransition>(
      find.descendant(
        of: find.byType(TourPicture),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(parts, isNotEmpty);
    expect(parts.every((part) => part.opacity.value == 1), isTrue);
  });

  testWidgets('every picture fits in every language', (tester) async {
    for (final language in AppLanguages.all) {
      for (final scene in TourScene.values) {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey('${language.code}-$scene'),
            locale: Locale(language.code),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Center(child: TourPicture(scene)),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$language $scene');
      }
    }
  });

  test('every text of the guide exists in every language', () {
    final keys = {
      ...labelCatalog['en']!.keys.where((key) => key.startsWith('tour.')),
      for (final steps in tourSteps.values)
        for (final step in steps)
          for (final (space, key) in [
            step.title,
            ...step.body,
            ...tourSceneLabels[step.scene]!,
          ])
            '$space.$key',
      'signin.createPatient',
      'signin.registerClinic',
      'signin.haveInvite',
      'signin.findOrBook',
      'onboard.stepOf',
      'onboard.back',
      'onboard.continue',
    };
    for (final language in AppLanguages.all) {
      final missing = keys.difference(
        labelCatalog[language.code]!.keys.toSet(),
      );
      expect(missing, isEmpty, reason: '${language.code} lacks $missing');
    }
  });
}
