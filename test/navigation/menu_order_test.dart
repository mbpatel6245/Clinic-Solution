import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/ui/navigation/menu_order.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final role in AppRole.values) {
    test('${role.name}: every page has one place, home first', () {
      final order = menuOrder({role});
      expect(order.first, AppFeature.dashboard);
      expect(order.toSet().length, order.length);
      // Owner pages are only shown under All clinics.
      expect(
        order.toSet(),
        containsAll(role.features.difference(ownerFeatures)),
      );
    });
  }

  test('All clinics lists the owner pages, settings last', () {
    final order = menuOrder({AppRole.platformOwner}, allClinics: true);
    expect(order.toSet(), {
      AppFeature.dashboard,
      AppFeature.team,
      AppFeature.clinicSetup,
      ...ownerFeatures,
    });
    expect(order.take(2), [AppFeature.dashboard, AppFeature.ownerClinics]);
    expect(order.last, AppFeature.clinicSetup);
  });

  test('each role starts with its daily work', () {
    List<AppFeature> top(AppRole role) => menuOrder({role}).take(3).toList();
    expect(top(AppRole.doctor), [
      AppFeature.dashboard,
      AppFeature.reception,
      AppFeature.appointments,
    ]);
    expect(top(AppRole.pharmacyOperator), [
      AppFeature.dashboard,
      AppFeature.prescriptionList,
      AppFeature.inventory,
    ]);
    expect(top(AppRole.vaccinator), [
      AppFeature.dashboard,
      AppFeature.vaccination,
      AppFeature.appointments,
    ]);
    expect(top(AppRole.accountant), [
      AppFeature.dashboard,
      AppFeature.billing,
      AppFeature.finance,
    ]);
  });

  test('two roles keep both sets of daily pages near the top', () {
    final order = menuOrder({AppRole.receptionist, AppRole.pharmacyOperator});
    expect(order.toSet().length, order.length);
    expect(
      order.take(5),
      containsAll([
        AppFeature.reception,
        AppFeature.prescriptionList,
        AppFeature.inventory,
      ]),
    );
    expect(order.last, AppFeature.staffMessages);
  });
}
