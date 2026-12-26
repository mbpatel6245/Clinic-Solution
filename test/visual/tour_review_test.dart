import 'package:clinic_solution/core/utils/locale_provider.dart';
import 'package:clinic_solution/features/tutorial/tour_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'visual_harness.dart';

void main() {
  testWidgets('guide before sign-in', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final (audience, title, steps) in [
      ('clinic', 'I work at a clinic', 7),
      ('patient', 'I am a patient', 6),
    ]) {
      for (var step = 0; step <= steps; step++) {
        await captureScreen(
          tester,
          'tour-$audience-$step',
          ChangeNotifierProvider(
            key: ValueKey('$audience-$step'),
            create: (_) => LocaleProvider(restore: false),
            child: reviewApp(const TourScreen(video: true)),
          ),
          width: 390,
          height: 844,
          beforeCapture: (tester) async {
            if (step == 0) return;
            await tester.tap(find.text(title));
            await tester.pumpAndSettle();
            for (var i = 1; i < step; i++) {
              await tester.tap(find.text('Continue'));
              await tester.pumpAndSettle();
            }
          },
        );
      }
    }
  });
}
