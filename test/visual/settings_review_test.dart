import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/clinic_settings/presentation/clinic_settings_panels.dart';
import 'package:clinic_solution/ui/widgets/app_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

const _clinic = ClinicProfile(
  id: 'demo',
  name: 'Aarogya Clinic',
  code: 'cln-2048',
  phone: '+91 80 4123 5600',
  address: '24, 12th Main Road, Indiranagar, Bengaluru 560038',
  sharePrescriptionsWithPatients: true,
  operationalV2: true,
);

/// The same arrangement ClinicSetupScreen uses for a selected clinic.
Widget _page(double width) => SingleChildScrollView(
  padding: const EdgeInsets.all(24),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const AppPageHeading(
        title: 'Clinic settings & role access',
        introduction:
            'Manage the clinic profile, operating hours and the role '
            'boundaries for Doctor, Staff and Patient workflows.',
      ),
      const SizedBox(height: 24),
      Flex(
        direction: width < 1000 ? Axis.vertical : Axis.horizontal,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            fit: FlexFit.loose,
            flex: width < 1000 ? 0 : 1,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClinicProfileCard(
                  clinic: _clinic,
                  actions: TextButton(
                    onPressed: () {},
                    child: const Text('Edit'),
                  ),
                ),
                const SizedBox(height: 16),
                OperatingHoursCard(clinic: _clinic, onEdit: () {}),
                const SizedBox(height: 16),
                const RoleAccessMatrix(),
              ],
            ),
          ),
          const SizedBox(width: 16, height: 16),
          SizedBox(
            width: width < 1000 ? double.infinity : 300,
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClinicOverviewCard(clinic: _clinic, enabledModules: 6),
                SizedBox(height: 16),
                ClinicPrivacyCard(clinic: _clinic),
              ],
            ),
          ),
        ],
      ),
    ],
  ),
);

void main() {
  testWidgets('13 clinic settings and role access', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '13-settings-${width.toInt()}',
        reviewApp(Scaffold(body: _page(width))),
        width: width,
        height: width > 500 ? 1700 : 3000,
      );
    }
  });

  test('initials come from the first two words', () {
    expect(clinicInitials('Aarogya Clinic Indiranagar'), 'AC');
    expect(clinicInitials('  maruti '), 'M');
  });
}
