import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only doctors write signed records', () {
    bool signed(Set<AppRole> roles) => mayPrescribe(roles, signedRecords: true);
    expect(signed({AppRole.doctor}), isTrue);
    expect(signed({AppRole.clinicAdmin, AppRole.doctor}), isTrue);
    expect(signed({AppRole.clinicAdmin}), isFalse);
    expect(signed({AppRole.branchManager}), isFalse);
  });

  test('clinics on the older records keep admin access', () {
    expect(mayPrescribe({AppRole.clinicAdmin}, signedRecords: false), isTrue);
    expect(mayPrescribe({AppRole.receptionist}, signedRecords: false), isFalse);
  });
}
