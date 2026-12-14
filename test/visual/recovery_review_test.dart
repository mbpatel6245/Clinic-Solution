import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/ui/views/forgot/forgot_password_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

class _NoAuth implements ClinicAuth {
  @override
  User? get currentUser => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('31 account recovery', (tester) async {
    if (!figmaReview) return;
    ClinicAuth.instance = _NoAuth();
    addTearDown(ClinicAuth.resetForTesting);
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '31-recovery-${width.toInt()}',
        reviewApp(const ForgotPasswordScreen()),
        width: width,
        height: width > 500 ? 900 : 1700,
      );
    }
  });
}
