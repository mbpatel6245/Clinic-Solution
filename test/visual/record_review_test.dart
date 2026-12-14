import 'package:clinic_solution/ui/views/home/revamp/patient_workspace.dart';
import 'package:flutter_test/flutter_test.dart';

import 'review_fixtures.dart';
import 'visual_harness.dart';

void main() {
  testWidgets('patient overview', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        'patient-overview-${width.toInt()}',
        reviewApp(
          PatientWorkspaceView(
            patient: reviewPatients().first,
            visits: reviewVisits(),
            onPreview: (_) {},
            onBook: () {},
          ),
        ),
        width: width,
        height: width > 500 ? 1500 : 3000,
      );
    }
  });
}
