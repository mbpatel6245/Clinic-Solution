import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/utils/locale_provider.dart';
import 'package:clinic_solution/features/account/presentation/account_security_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'visual_harness.dart';

class _NoAuth implements ClinicAuth {
  @override
  User? get currentUser => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('50 preferences and security', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '50-preferences-${width.toInt()}',
        ChangeNotifierProvider(
          create: (_) => LocaleProvider(restore: false),
          child: reviewApp(
            AccountSecurityScreen(
              auth: _NoAuth(),
              call: (_) async => const {},
              onSignedOut: (_) async {},
            ),
          ),
        ),
        width: width,
        height: width > 500 ? 1150 : 2300,
      );
    }
  });
}
