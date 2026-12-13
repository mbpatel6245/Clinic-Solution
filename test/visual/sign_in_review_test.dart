import 'package:clinic_solution/ui/widgets/auth_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

void main() {
  testWidgets('02 sign-in layout', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '02-sign-in-${width.toInt()}',
        reviewApp(
          AuthLayout(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Welcome back.',
                  style: TextStyle(fontSize: 34, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 24),
                AuthTextField(
                  controller: TextEditingController(),
                  labelText: 'Email',
                ),
                const SizedBox(height: 20),
                FilledButton(onPressed: () {}, child: const Text('Sign in')),
              ],
            ),
          ),
        ),
        width: width,
        height: width > 500 ? 1000 : 1200,
      );
    }
  });
}
