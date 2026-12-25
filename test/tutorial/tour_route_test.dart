import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/design/app_theme.dart';
import 'package:clinic_solution/core/utils/locale_provider.dart';
import 'package:clinic_solution/features/tutorial/tour_screen.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:clinic_solution/ui/navigation/navigation.dart';
import 'package:clinic_solution/ui/views/login/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SignedOut implements ClinicAuth {
  @override
  User? get currentUser => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('sign-in opens the guide, and skipping it returns there', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    ClinicAuth.instance = _SignedOut();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => LocaleProvider(restore: false),
        child: MaterialApp.router(
          routerConfig: router,
          theme: AppTheme.light,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);

    await tester.ensureVisible(find.text('How Uvilo works'));
    await tester.tap(find.text('How Uvilo works'));
    await tester.pumpAndSettle();
    expect(find.byType(TourScreen), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.byType(TourScreen), findsNothing);
    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
