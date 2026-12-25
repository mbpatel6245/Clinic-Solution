enum ClinicModule {
  patients,
  reception,
  appointments,
  clinical,
  pharmacy,
  vaccination,
  reminders,
  billing,
  expenses,
  reports,
  dataExchange,
  laboratory;

  static ClinicModule? fromValue(String value) {
    final normalized = value.trim().toLowerCase().replaceAll(
      RegExp(r'[\s_-]+'),
      '',
    );
    for (final module in values) {
      if (module.name.toLowerCase() == normalized) return module;
    }
    return null;
  }

  String get displayName => switch (this) {
    patients => 'Patient registry',
    reception => 'Reception & queue',
    appointments => 'Appointments',
    clinical => 'Clinical records',
    pharmacy => 'Pharmacy & inventory',
    vaccination => 'Vaccination',
    reminders => 'Reminders',
    billing => 'Billing & payments',
    expenses => 'Expenses',
    reports => 'Reports & analytics',
    dataExchange => 'Import & export',
    laboratory => 'Laboratory',
  };

  String get storageValue => this == dataExchange ? 'data_exchange' : name;
}

enum AppFeature {
  dashboard,
  patients,
  createPrescription,
  prescriptionList,
  appointments,
  reception,
  inventory,
  vaccination,
  reminders,
  billing,
  finance,
  reports,
  dataExchange,
  team,
  clinicSetup,
  prescriptionTemplates,
  treatmentPlans,
  laboratory,
  staffMessages,
  patientInbox,
  // Patient portal pages; only the patient role has them.
  patientRecords,
  patientBilling,
  patientMessages,
  patientProfile,
  // Platform pages; only the product owner has them, in "All clinics".
  ownerClinics,
  ownerAccounts,
  ownerPlans,
  ownerServices,
  ownerActivity,
  ownerData,
}

/// Pages for running the whole platform.
const ownerFeatures = {
  AppFeature.ownerClinics,
  AppFeature.ownerAccounts,
  AppFeature.ownerPlans,
  AppFeature.ownerServices,
  AppFeature.ownerActivity,
  AppFeature.ownerData,
};

/// Pages that exist only in the patient portal.
const patientPortalFeatures = {
  AppFeature.patientRecords,
  AppFeature.patientBilling,
  AppFeature.patientMessages,
  AppFeature.patientProfile,
};

Set<AppFeature> get _staffFeatures => AppFeature.values.toSet()
  ..removeAll(patientPortalFeatures)
  ..removeAll(ownerFeatures);

enum AppPermission {
  view,
  create,
  edit,
  archive,
  approve,
  importData,
  exportData,
  collectPayment,
  refundPayment,
  viewFinancialReports,
  configureClinic,
  manageTeam,
}

enum AppRole {
  platformOwner,
  clinicAdmin,
  branchManager,
  doctor,
  receptionist,
  pharmacyOperator,
  vaccinator,
  accountant,
  patient;

  static AppRole fromValue(String? value) {
    final normalized = (value ?? '').trim().toLowerCase().replaceAll(
      RegExp(r'[\s_-]+'),
      '',
    );
    return switch (normalized) {
      'owner' ||
      'superadmin' ||
      'platformowner' ||
      'productowner' => AppRole.platformOwner,
      'admin' ||
      'administrator' ||
      'clinicadmin' ||
      'clinicowner' => AppRole.clinicAdmin,
      'manager' || 'branchmanager' => AppRole.branchManager,
      'patient' || 'user' || 'guest' => AppRole.patient,
      'pharmacy' ||
      'pharmacist' ||
      'pharmacyoperator' => AppRole.pharmacyOperator,
      'reception' || 'receptionist' => AppRole.receptionist,
      'vaccination' || 'vaccinator' || 'nurse' => AppRole.vaccinator,
      'accounts' || 'accountant' => AppRole.accountant,
      'doctor' || 'physician' || 'independentdoctor' => AppRole.doctor,
      _ => AppRole.doctor,
    };
  }

  String get storageValue => switch (this) {
    platformOwner => 'platform_owner',
    clinicAdmin => 'clinic_admin',
    branchManager => 'branch_manager',
    pharmacyOperator => 'pharmacy_operator',
    _ => name,
  };

  String get displayName => switch (this) {
    platformOwner => 'Platform Owner',
    clinicAdmin => 'Clinic Admin',
    branchManager => 'Branch Manager',
    doctor => 'Doctor',
    receptionist => 'Receptionist',
    patient => 'Patient',
    pharmacyOperator => 'Pharmacy Operator',
    vaccinator => 'Nurse / Vaccinator',
    accountant => 'Accountant',
  };

  Set<AppFeature> get features => switch (this) {
    platformOwner => {..._staffFeatures, ...ownerFeatures},
    clinicAdmin => _staffFeatures,
    branchManager =>
      _staffFeatures
        ..remove(AppFeature.clinicSetup)
        ..remove(AppFeature.team),
    doctor => {
      AppFeature.patientInbox,
      AppFeature.prescriptionTemplates,
      AppFeature.treatmentPlans,
      AppFeature.laboratory,
      AppFeature.staffMessages,
      AppFeature.dashboard,
      AppFeature.patients,
      AppFeature.createPrescription,
      AppFeature.prescriptionList,
      AppFeature.reception,
      AppFeature.appointments,
      AppFeature.vaccination,
      AppFeature.reminders,
    },
    receptionist => {
      AppFeature.patientInbox,
      AppFeature.staffMessages,
      AppFeature.dashboard,
      AppFeature.patients,
      AppFeature.reception,
      AppFeature.appointments,
      AppFeature.billing,
      AppFeature.reminders,
    },
    patient => {
      AppFeature.dashboard,
      AppFeature.appointments,
      ...patientPortalFeatures,
    },
    pharmacyOperator => {
      AppFeature.staffMessages,
      AppFeature.dashboard,
      AppFeature.prescriptionList,
      AppFeature.inventory,
      AppFeature.billing,
    },
    vaccinator => {
      AppFeature.patientInbox,
      AppFeature.laboratory,
      AppFeature.staffMessages,
      AppFeature.dashboard,
      AppFeature.appointments,
      AppFeature.vaccination,
      AppFeature.reminders,
    },
    accountant => {
      AppFeature.staffMessages,
      AppFeature.dashboard,
      AppFeature.billing,
      AppFeature.finance,
      AppFeature.reports,
      AppFeature.dataExchange,
    },
  };

  Set<AppPermission> get permissions => switch (this) {
    platformOwner => AppPermission.values.toSet(),
    clinicAdmin =>
      AppPermission.values.toSet()..remove(AppPermission.configureClinic),
    branchManager =>
      AppPermission.values.toSet()..remove(AppPermission.configureClinic),
    doctor => {
      AppPermission.view,
      AppPermission.create,
      AppPermission.edit,
      AppPermission.approve,
    },
    receptionist || pharmacyOperator || vaccinator => {
      AppPermission.view,
      AppPermission.create,
      AppPermission.edit,
      AppPermission.collectPayment,
    },
    accountant => {
      AppPermission.view,
      AppPermission.create,
      AppPermission.edit,
      AppPermission.archive,
      AppPermission.collectPayment,
      AppPermission.refundPayment,
      AppPermission.viewFinancialReports,
      AppPermission.importData,
      AppPermission.exportData,
    },
    patient => {AppPermission.view, AppPermission.create},
  };

  bool can(AppFeature feature) => features.contains(feature);
  bool isAllowed(AppPermission permission) => permissions.contains(permission);
}

/// Who writes prescriptions. Signed records (`clinical_v3`, the default) are
/// written by the clinic's doctors only: the server refuses everyone else.
bool mayPrescribe(Set<AppRole> roles, {required bool signedRecords}) =>
    roles.any((role) => role.can(AppFeature.createPrescription)) &&
    (!signedRecords || roles.contains(AppRole.doctor));

ClinicModule? moduleForFeature(AppFeature feature) => switch (feature) {
  AppFeature.dashboard ||
  AppFeature.team ||
  AppFeature.clinicSetup ||
  AppFeature.staffMessages ||
  AppFeature.patientInbox ||
  AppFeature.patientRecords ||
  AppFeature.patientMessages ||
  AppFeature.patientProfile ||
  AppFeature.ownerClinics ||
  AppFeature.ownerAccounts ||
  AppFeature.ownerPlans ||
  AppFeature.ownerServices ||
  AppFeature.ownerActivity ||
  AppFeature.ownerData => null,
  AppFeature.patientBilling => ClinicModule.billing,
  AppFeature.prescriptionTemplates ||
  AppFeature.treatmentPlans => ClinicModule.clinical,
  AppFeature.laboratory => ClinicModule.laboratory,
  AppFeature.patients => ClinicModule.patients,
  AppFeature.createPrescription ||
  AppFeature.prescriptionList => ClinicModule.clinical,
  AppFeature.appointments => ClinicModule.appointments,
  AppFeature.reception => ClinicModule.reception,
  AppFeature.inventory => ClinicModule.pharmacy,
  AppFeature.vaccination => ClinicModule.vaccination,
  AppFeature.reminders => ClinicModule.reminders,
  AppFeature.billing => ClinicModule.billing,
  AppFeature.finance => ClinicModule.expenses,
  AppFeature.reports => ClinicModule.reports,
  AppFeature.dataExchange => ClinicModule.dataExchange,
};
