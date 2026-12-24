import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/clinic_settings/presentation/clinic_onboarding.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

const _clinic = ClinicProfile(
  id: 'c',
  name: 'Aarogya Clinic',
  address: '24, 12th Main Road, Indiranagar, Bengaluru 560038',
  phone: '+91 80 4123 5600',
);

void main() {
  testWidgets('03 / 33 / 34 / 35 clinic onboarding', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final (step, name) in const [
      (0, '03-onboarding-practice'),
      (1, '33-onboarding-hours'),
      (2, '34-onboarding-team'),
      (3, '35-onboarding-review'),
    ]) {
      for (final width in [1512.0, 390.0]) {
        await captureScreen(
          tester,
          '$name-${width.toInt()}',
          reviewApp(
            ClinicOnboardingScreen(
              clinic: _clinic,
              initialStep: step,
              onSave: (_) async {},
              onInvite: (_, _, _) async {},
            ),
          ),
          width: width,
          height: width > 500 ? 1000 : 1800,
        );
      }
    }
  });
}
