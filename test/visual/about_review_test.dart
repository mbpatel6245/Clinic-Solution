import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/design/app_theme.dart';
import 'package:clinic_solution/core/design/clinic_brand.dart';
import 'package:clinic_solution/core/utils/locale_provider.dart';
import 'package:clinic_solution/features/public_site/presentation/about_screen.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:clinic_solution/ui/views/login/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'visual_harness.dart';

Widget _framed(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  builder: (context, child) => BrandedAppFrame(
    onAbout: () {},
    child: AdaptiveTheme(child: child!),
  ),
  theme: AppTheme.forLocale(const Locale('en')),
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  home: child,
);

class _NoAuth implements ClinicAuth {
  @override
  User? get currentUser => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('About & support page and the Orbyteza footer', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    ClinicAuth.instance = _NoAuth();
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        'about-${width.toInt()}',
        _framed(const AboutScreen()),
        width: width,
        height: width > 500 ? 1700 : 3300,
      );
      await captureScreen(
        tester,
        'login-branding-${width.toInt()}',
        ChangeNotifierProvider(
          create: (_) => LocaleProvider(restore: false),
          child: _framed(LoginScreen()),
        ),
        width: width,
        height: width > 500 ? 980 : 900,
      );
    }
  });
}
