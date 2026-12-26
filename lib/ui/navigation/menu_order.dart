import '../../core/auth/app_role.dart';

/// "All clinics": running the platform, with rarely used pages last.
const _platformOrder = [
  AppFeature.dashboard,
  AppFeature.ownerClinics,
  AppFeature.ownerAccounts,
  AppFeature.team,
  AppFeature.ownerPlans,
  AppFeature.ownerServices,
  AppFeature.ownerActivity,
  AppFeature.ownerData,
  AppFeature.clinicSetup,
];

/// Running a clinic: today's patients and money first, setup last.
const _managerOrder = [
  AppFeature.dashboard,
  AppFeature.reception,
  AppFeature.appointments,
  AppFeature.patients,
  AppFeature.billing,
  AppFeature.createPrescription,
  AppFeature.prescriptionList,
  AppFeature.patientInbox,
  AppFeature.staffMessages,
  AppFeature.reports,
  AppFeature.finance,
  AppFeature.inventory,
  AppFeature.laboratory,
  AppFeature.vaccination,
  AppFeature.reminders,
  AppFeature.treatmentPlans,
  AppFeature.prescriptionTemplates,
  AppFeature.team,
  AppFeature.clinicSetup,
  AppFeature.dataExchange,
];

/// Each role's pages, most used in a normal day first. On phones the first
/// four are the bottom bar and the rest are under More.
List<AppFeature> _orderFor(AppRole role) => switch (role) {
  AppRole.platformOwner ||
  AppRole.clinicAdmin ||
  AppRole.branchManager => _managerOrder,
  AppRole.doctor => const [
    AppFeature.dashboard,
    AppFeature.reception,
    AppFeature.appointments,
    AppFeature.patients,
    AppFeature.createPrescription,
    AppFeature.prescriptionList,
    // Only where the clinic lets doctors collect payment.
    AppFeature.billing,
    AppFeature.laboratory,
    AppFeature.patientInbox,
    AppFeature.treatmentPlans,
    AppFeature.prescriptionTemplates,
    AppFeature.vaccination,
    AppFeature.reminders,
    AppFeature.staffMessages,
  ],
  AppRole.receptionist => const [
    AppFeature.dashboard,
    AppFeature.reception,
    AppFeature.appointments,
    AppFeature.patients,
    AppFeature.billing,
    AppFeature.reminders,
    AppFeature.patientInbox,
    AppFeature.staffMessages,
  ],
  AppRole.pharmacyOperator => const [
    AppFeature.dashboard,
    AppFeature.prescriptionList,
    AppFeature.inventory,
    AppFeature.billing,
    AppFeature.staffMessages,
  ],
  AppRole.vaccinator => const [
    AppFeature.dashboard,
    AppFeature.vaccination,
    AppFeature.appointments,
    AppFeature.reminders,
    AppFeature.laboratory,
    AppFeature.patientInbox,
    AppFeature.staffMessages,
  ],
  AppRole.accountant => const [
    AppFeature.dashboard,
    AppFeature.billing,
    AppFeature.finance,
    AppFeature.reports,
    AppFeature.dataExchange,
    AppFeature.staffMessages,
  ],
  AppRole.patient => const [
    AppFeature.dashboard,
    AppFeature.appointments,
    AppFeature.patientRecords,
    AppFeature.patientBilling,
    AppFeature.patientMessages,
    AppFeature.patientProfile,
  ],
};

/// The menu order for someone holding [roles]. With several roles a page
/// takes its highest place in any of them, so a doctor who also runs the
/// clinic keeps both sets of daily pages near the top. Staff messages take
/// their lowest place: they end the short menus, which would lift them above
/// another role's daily pages.
List<AppFeature> menuOrder(Set<AppRole> roles, {bool allClinics = false}) {
  if (allClinics) return _platformOrder;
  final orders = [
    for (final role in AppRole.values)
      if (roles.contains(role)) _orderFor(role),
  ];
  int highest(int a, int b) => a > b ? a : b;
  final longest = orders.map((o) => o.length).fold(0, highest);
  final messagesPlace = orders
      .map((o) => o.indexOf(AppFeature.staffMessages))
      .fold(-1, highest);
  return {
    for (var place = 0; place < longest; place++)
      for (final order in orders)
        if (place < order.length &&
            (order[place] != AppFeature.staffMessages ||
                place == messagesPlace))
          order[place],
  }.toList();
}
