import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a new clinic starts with every module, and AI off', () {
    final clinic = ClinicProfile(
      id: 'c1',
      name: 'New clinic',
      enabledModules: ClinicProfile.newClinicModules,
    );
    final saved = ClinicProfile.fromMap(clinic.toMap(), 'c1');
    expect(saved.enabledModules, ClinicModule.values.toSet());
    expect(saved.aiEnabled, isFalse);
  });
}
