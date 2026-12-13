import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/features/front_desk/presentation/no_show_review.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

void main() {
  testWidgets('60 no-show review', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    final visit = AppointmentModel(
      id: 'a1',
      patientName: 'Neha Desai',
      phone: '',
      scheduledAt: DateTime(2026, 10, 20, 12),
      practitionerName: 'Dr. Ananya Mehta',
    );
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '60-no-show-${width.toInt()}',
        reviewApp(
          Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => reviewNoShow(
                  context,
                  appointment: visit,
                  changes: ChangeNotifier(),
                  authorized: () => true,
                  now: () => DateTime(2026, 10, 20, 12, 20),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        width: width,
        height: width > 500 ? 1100 : 2000,
        beforeCapture: (tester) => tester.tap(find.text('open')),
      );
    }
  });
}
