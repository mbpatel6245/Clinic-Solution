import 'package:clinic_solution/features/clinical/presentation/prescription_review.dart';
import 'package:flutter_test/flutter_test.dart';

import 'review_fixtures.dart';
import 'visual_harness.dart';

void main() {
  testWidgets('09 prescription review', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '09-prescription-review-${width.toInt()}',
        reviewApp(
          PrescriptionReview(
            record: reviewVisits().first,
            clinicName: reviewClinic.name,
          ),
        ),
        width: width,
        height: width > 500 ? 1500 : 3200,
      );
    }
  });
}
