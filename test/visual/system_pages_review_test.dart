import 'package:clinic_solution/features/public_site/presentation/system_pages.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

void main() {
  testWidgets('53 contact and 56 not found', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '56-not-found-${width.toInt()}',
        reviewApp(const NotFoundScreen()),
        width: width,
        height: width > 500 ? 1050 : 1900,
      );
      await captureScreen(
        tester,
        '53-contact-${width.toInt()}',
        reviewApp(const ContactScreen()),
        width: width,
        height: width > 500 ? 1300 : 2400,
      );
    }
  });
}
