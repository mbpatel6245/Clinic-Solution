import '../../../shared/presentation/adaptive_workspace.dart';
import '../../../core/design/uvilo_theme.dart';
import '../../../features/announcements/platform_announcement.dart';
import '../../../features/owner/presentation/owner_accounts_page.dart';
import '../../../features/owner/presentation/owner_activity_page.dart';
import '../../../features/owner/presentation/owner_clinics_page.dart';
import '../../../features/owner/presentation/owner_console.dart';
import '../../../features/owner/presentation/owner_overview_page.dart';
import '../../../features/owner/presentation/owner_plans_page.dart';
import '../../../features/owner/presentation/owner_services_page.dart';
import '../../../features/front_desk/presentation/front_desk_components.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/auth/login_portal.dart';
import '../../../core/auth/password_rule.dart';
import '../../../features/patient_portal/presentation/patient_inbox_screen.dart';
import '../../../features/access_requests/presentation/restricted_workspace.dart';
import '../../../features/patient_portal/presentation/patient_portal_pages.dart';
import '../../../core/design/app_theme.dart';
import '../../../core/platform/app_insights.dart';
import '../../../core/utils/locale_provider.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../data/datasources/workflow_models.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../services/firestore_services.dart';
import '../../../services/session_controller.dart';
import '../../widgets/push_prompt_banner.dart';
import '../../widgets/sign_out.dart';
import 'appointment/tab_appointments.dart';
import 'dashboard/clinic_overview.dart';
import 'new_prescription/prescription_patient_chooser.dart';
import 'new_prescription/prescription_history.dart';
import 'new_prescription/tab_new_prescription.dart';
import 'prescription_list/tab_prescription_list.dart';
import 'stock_inward/tab_stock_inward_screen.dart';
import 'team/team_roles_screen.dart';
import 'enterprise/enterprise_screens.dart';
import 'sync_status_banner.dart';
import '../../../core/design/revamp_labels.dart';
import 'revamp/practice_dashboard.dart';
import 'revamp/patient_registry.dart';
import 'revamp/workspace_navigation.dart';
import 'revamp/clinical_workspaces.dart';
import 'revamp/patient_workspace.dart';
import '../../../data/datasources/patient_intake.dart';
import '../../../l10n/app_languages.dart';
import '../../../l10n/ui_text.dart';
import '../../widgets/app_design.dart';
import '../../navigation/menu_order.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.open, this.opened});

  /// The page a tapped notification asks for, as an [AppFeature] name. Pages
  /// this person may not see, and unknown names, are ignored.
  final String? open;

  /// The address that carried [open]: a new one opens the page again.
  final Uri? opened;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// The open page. Kept by name, not position, so switching a module on or
  /// off never moves someone to a different page.
  AppFeature? _selected;
  PatientModel? _workspacePatient;
  PatientModel? _bookingPatient;
  PatientModel? _prescriptionPatient;
  PrescriptionModel? _prescriptionToEdit;
  PrescriptionTemplate? _prescriptionTemplate;
  String _queueAppointmentId = '';
  int _prescriptionFormVersion = 0;

  /// Counts taps on Book from the patient's home, so the form opens at once.
  int _bookRequests = 0;
  String? _lastClinicId;
  late final _console = OwnerConsole();
  bool _passwordDialogShown = false;
  late AppFeature? _toOpen = AppFeature.values.asNameMap()[widget.open];

  @override
  void didUpdateWidget(HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.opened != widget.opened) {
      _toOpen = AppFeature.values.asNameMap()[widget.open];
    }
  }

  @override
  void dispose() {
    _console.dispose();
    super.dispose();
  }

  void _selectFeature(
    List<_WorkspaceDestination> destinations,
    AppFeature feature,
  ) {
    final index = destinations.indexWhere((item) => item.feature == feature);
    if (index < 0) return;
    if (context.read<SessionController>().isAllClinics) _console.pageOpened();
    setState(() {
      _workspacePatient = null;
      _bookingPatient = null;
      _selected = feature;
      if (feature == AppFeature.createPrescription &&
          (_prescriptionPatient != null ||
              _prescriptionToEdit != null ||
              _prescriptionTemplate != null)) {
        _prescriptionPatient = null;
        _prescriptionToEdit = null;
        _prescriptionTemplate = null;
        _queueAppointmentId = '';
        _prescriptionFormVersion++;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final labels = RevampLabels.of(context);
    final session = context.watch<SessionController>();
    // Figma 54: an account signed out without asking leaves the workspace
    // at once, so no patient data stays on screen.
    if (session.sessionExpired) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go('/session-expired');
      });
      return const Scaffold(body: SizedBox.shrink());
    }
    if (session.isLoading) {
      return const Scaffold(body: Center(child: AppSpinner()));
    }
    final workspaceScope =
        '${ClinicAuth.instance.currentUser?.uid}:${session.activeClinicId}';
    if (_lastClinicId != workspaceScope) {
      _lastClinicId = workspaceScope;
      _selected = null;
      _workspacePatient = null;
      _bookingPatient = null;
      _prescriptionPatient = null;
      _prescriptionToEdit = null;
      _prescriptionTemplate = null;
      _queueAppointmentId = '';
      _prescriptionFormVersion++;
    }
    if (session.mustChangePassword && !_passwordDialogShown) {
      _passwordDialogShown = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _setRequiredPassword(context),
      );
    }
    final otherClinic = session.clinicIds
        .where((id) => id != session.activeClinicId)
        .firstOrNull;
    if (session.accountSuspended || session.clinicSuspended) {
      return RestrictedWorkspaceScreen(
        reason: session.accountSuspended
            ? RestrictedReason.accountSuspended
            : RestrictedReason.clinicSuspended,
        name: session.displayName,
        clinicName: '',
        roles: session.roles,
        onReturnToClinic: session.accountSuspended || otherClinic == null
            ? null
            : () => session.selectClinic(otherClinic),
        onSignOut: () => _logOut(context),
      );
    }
    // Figma 55: the active clinic is no longer one of this account's
    // clinics (for example after being removed from it).
    if (!session.roles.contains(AppRole.platformOwner) &&
        !session.roles.contains(AppRole.patient) &&
        session.activeClinicId.isNotEmpty &&
        session.clinicIds.isNotEmpty &&
        !session.clinicIds.contains('default-clinic') &&
        !session.clinicIds.contains(session.activeClinicId)) {
      return RestrictedWorkspaceScreen(
        reason: RestrictedReason.wrongClinic,
        name: session.displayName,
        clinicName: '',
        roles: session.roles,
        onReturnToClinic: () => session.selectClinic(session.clinicIds.first),
        onSignOut: () => _logOut(context),
      );
    }
    context.read<FirebaseFireStore>().useClinic(session.activeClinicId);

    late List<_WorkspaceDestination> destinations;
    void openPatient(PatientModel patient) {
      final index = destinations.indexWhere(
        (d) => d.feature == AppFeature.patients,
      );
      if (index < 0) return;
      setState(() {
        _selected = AppFeature.patients;
        _workspacePatient = patient;
      });
    }

    void bookPatient(PatientModel patient) {
      final index = destinations.indexWhere(
        (d) => d.feature == AppFeature.appointments,
      );
      if (index < 0) return;
      setState(() {
        _selected = AppFeature.appointments;
        _workspacePatient = null;
        _bookingPatient = patient;
      });
    }

    void finishEntry(PatientEntryResult result) {
      if (!mounted) return;
      if (result.clinicId.isNotEmpty &&
          result.clinicId != session.activeClinicId) {
        return;
      }
      final feature = result.action == PatientEntryAction.queue
          ? AppFeature.reception
          : AppFeature.patients;
      final index = destinations.indexWhere((d) => d.feature == feature);
      if (index < 0) return;
      setState(() {
        _selected = feature;
        _workspacePatient = result.action == PatientEntryAction.openRecord
            ? result.patient
            : null;
      });
    }

    Future<void> addPatient() async {
      final clinic = session.activeClinicId;
      final result = await showPatientRegistration(context);
      if (result != null && mounted && session.activeClinicId == clinic) {
        finishEntry(result);
      }
    }

    void startNewVisit(PatientModel patient) {
      final index = destinations.indexWhere(
        (item) => item.feature == AppFeature.createPrescription,
      );
      if (index < 0) return;
      setState(() {
        _prescriptionPatient = patient;
        _queueAppointmentId = '';
        _prescriptionTemplate = null;
        _prescriptionToEdit = null;
        _prescriptionFormVersion++;
        _selected = AppFeature.createPrescription;
      });
    }

    void editPrescription(PrescriptionModel prescription) {
      final index = destinations.indexWhere(
        (item) => item.feature == AppFeature.createPrescription,
      );
      if (index < 0) return;
      setState(() {
        _prescriptionPatient = null;
        _prescriptionToEdit = prescription;
        _queueAppointmentId = '';
        _prescriptionTemplate = null;
        _prescriptionFormVersion++;
        _selected = AppFeature.createPrescription;
      });
    }

    destinations = [
      if (session.can(AppFeature.dashboard))
        _WorkspaceDestination(
          feature: AppFeature.dashboard,
          label: isFrontDeskOnly(session.roles)
              ? DeskLabels.of(context)('frontDesk')
              : session.roles.contains(AppRole.doctor) && !session.isAllClinics
              ? context.tr('doctor', 'navMyDay')
              : strings.overview,
          icon: Icons.space_dashboard_outlined,
          selectedIcon: Icons.space_dashboard,
          page: session.isAllClinics
              ? OwnerOverviewPage(
                  console: _console,
                  onOpen: (feature) => _selectFeature(destinations, feature),
                )
              : session.role == AppRole.patient
              ? PatientPortalScreen(
                  onBook: session.can(AppFeature.appointments)
                      ? () {
                          _bookRequests++;
                          _selectFeature(destinations, AppFeature.appointments);
                        }
                      : null,
                )
              : PracticeDashboard(
                  onAddPatient: addPatient,
                  onOpen: (feature) => _selectFeature(destinations, feature),
                  onStartConsultation: (appointment) async {
                    final clinicId = session.activeClinicId;
                    final patient =
                        appointment.patient ??
                        await context.read<FirebaseFireStore>().getPatient(
                          appointment.patientId,
                        );
                    if (!mounted || session.activeClinicId != clinicId) return;
                    if (patient == null) {
                      _selectFeature(destinations, AppFeature.reception);
                      return;
                    }
                    startNewVisit(patient);
                    setState(() => _queueAppointmentId = appointment.id);
                  },
                ),
        ),
      if (session.can(AppFeature.ownerClinics))
        _WorkspaceDestination(
          feature: AppFeature.ownerClinics,
          label: context.tr('console', 'nav_ownerClinics'),
          icon: Icons.apartment_outlined,
          selectedIcon: Icons.apartment,
          page: OwnerClinicsPage(
            console: _console,
            onEnter: session.selectClinic,
            features: (id) => ClinicFeaturesLoader(clinicId: id),
            onCreate: () => createClinicFlow(context),
            onApprove: (request, clinics) => approveClinicRequest(
              context,
              uid: request.uid,
              email: request.email,
              role: request.role,
              requestedClinic: request.clinicName,
              clinics: clinics,
            ),
          ),
        ),
      if (session.can(AppFeature.ownerAccounts))
        _WorkspaceDestination(
          feature: AppFeature.ownerAccounts,
          label: context.tr('console', 'nav_ownerAccounts'),
          icon: Icons.manage_accounts_outlined,
          selectedIcon: Icons.manage_accounts,
          page: OwnerAccountsPage(
            console: _console,
            onApprove: () => _selectFeature(destinations, AppFeature.team),
          ),
        ),
      if (session.can(AppFeature.ownerPlans))
        _WorkspaceDestination(
          feature: AppFeature.ownerPlans,
          label: context.tr('console', 'nav_ownerPlans'),
          icon: Icons.currency_rupee,
          selectedIcon: Icons.currency_rupee,
          page: OwnerPlansPage(
            console: _console,
            onShowPaying: () {
              _console.showClinics('paying');
              _selectFeature(destinations, AppFeature.ownerClinics);
            },
          ),
        ),
      if (session.can(AppFeature.ownerServices))
        _WorkspaceDestination(
          feature: AppFeature.ownerServices,
          label: context.tr('console', 'nav_ownerServices'),
          icon: Icons.tune_outlined,
          selectedIcon: Icons.tune,
          page: OwnerServicesPage(console: _console),
        ),
      if (session.can(AppFeature.patients))
        _WorkspaceDestination(
          feature: AppFeature.patients,
          label: labels.text('patients'),
          icon: Icons.people_outline,
          selectedIcon: Icons.people,
          page: PatientRegistry(
            onEntryResult: finishEntry,
            onOpenPatient: openPatient,
          ),
        ),
      if (session.can(AppFeature.createPrescription))
        _WorkspaceDestination(
          feature: AppFeature.createPrescription,
          label: strings.newPrescription,
          icon: Icons.note_add_outlined,
          selectedIcon: Icons.note_add,
          // The server keeps every signed prescription on a patient's
          // record, so the patient is chosen before anything is written.
          page:
              session.clinicalV3 &&
                  _prescriptionPatient == null &&
                  _prescriptionToEdit == null
              ? PrescriptionPatientChooser(
                  key: ValueKey('choose-${session.activeClinicId}'),
                  templateName: _prescriptionTemplate?.name,
                  onSelected: (patient) => setState(() {
                    _prescriptionPatient = patient;
                    _prescriptionFormVersion++;
                  }),
                )
              : PrescriptionHistory(
                  key: ValueKey(_prescriptionFormVersion),
                  patientId:
                      _prescriptionToEdit?.patient.id ??
                      _prescriptionPatient?.id ??
                      '',
                  builder: (context, history, clinicVisits) =>
                      TabNewPrescription(
                        history: history,
                        clinicVisits: clinicVisits,
                        sourceClinicId: session.activeClinicId,
                        initialPatient: _prescriptionPatient,
                        initialPrescription: _prescriptionToEdit,
                        initialTemplate: _prescriptionTemplate,
                        queueAppointmentId: _queueAppointmentId,
                        practitionerName: session.professionalName,
                        onSaved: () {
                          _prescriptionPatient = null;
                          _prescriptionToEdit = null;
                          _prescriptionTemplate = null;
                          _queueAppointmentId = '';
                          _prescriptionFormVersion++;
                          _selectFeature(
                            destinations,
                            AppFeature.prescriptionList,
                          );
                        },
                      ),
                ),
        ),
      if (session.can(AppFeature.prescriptionList))
        _WorkspaceDestination(
          feature: AppFeature.prescriptionList,
          label: strings.prescriptionList,
          icon: Icons.manage_search_outlined,
          selectedIcon: Icons.manage_search,
          page: TabPrescriptionList(
            onNewVisit: session.can(AppFeature.createPrescription)
                ? startNewVisit
                : null,
            onEditPrescription: session.can(AppFeature.createPrescription)
                ? editPrescription
                : null,
          ),
        ),
      if (session.can(AppFeature.appointments) &&
          (session.role != AppRole.patient ||
              session.activeClinicId.isNotEmpty))
        _WorkspaceDestination(
          feature: AppFeature.appointments,
          label: strings.appointments,
          icon: Icons.calendar_month_outlined,
          selectedIcon: Icons.calendar_month,
          page: TabAppointments(
            key: ValueKey(_bookingPatient?.id),
            patientOnly: session.role == AppRole.patient,
            bookRequests: _bookRequests,
            onOpenMessages: session.can(AppFeature.patientMessages)
                ? () => _selectFeature(destinations, AppFeature.patientMessages)
                : null,
            initialPatient: _bookingPatient,
            onOpenPatient: session.can(AppFeature.patients)
                ? openPatient
                : null,
            onManageSchedule: session.can(AppFeature.clinicSetup)
                ? () => _selectFeature(destinations, AppFeature.clinicSetup)
                : null,
          ),
        ),
      if (session.can(AppFeature.patientRecords))
        _WorkspaceDestination(
          feature: AppFeature.patientRecords,
          label: context.tr('portal', 'navRecords'),
          icon: Icons.description_outlined,
          selectedIcon: Icons.description,
          page: PatientRecordsPage(
            onRequestCorrection: () =>
                _selectFeature(destinations, AppFeature.patientProfile),
          ),
        ),
      if (session.can(AppFeature.patientBilling))
        _WorkspaceDestination(
          feature: AppFeature.patientBilling,
          label: context.tr('portal', 'navBills'),
          icon: Icons.receipt_long_outlined,
          selectedIcon: Icons.receipt_long,
          page: const PatientBillingPage(),
        ),
      if (session.can(AppFeature.patientMessages))
        _WorkspaceDestination(
          feature: AppFeature.patientMessages,
          label: context.tr('portal', 'messagesTitle'),
          icon: Icons.chat_bubble_outline,
          selectedIcon: Icons.chat_bubble,
          page: const PatientMessagesPage(),
        ),
      if (session.can(AppFeature.patientProfile))
        _WorkspaceDestination(
          feature: AppFeature.patientProfile,
          label: context.tr('portal', 'navProfile'),
          icon: Icons.person_outline,
          selectedIcon: Icons.person,
          page: const PatientProfilePage(),
        ),
      if (session.can(AppFeature.reception))
        _WorkspaceDestination(
          feature: AppFeature.reception,
          label: labels.text('queue'),
          icon: Icons.how_to_reg_outlined,
          selectedIcon: Icons.how_to_reg,
          page: ReceptionScreen(
            onAppointments: session.can(AppFeature.appointments)
                ? () => _selectFeature(destinations, AppFeature.appointments)
                : null,
            onPatientEntry: finishEntry,
            onStartPrescription: session.can(AppFeature.createPrescription)
                ? (patient, appointment) {
                    startNewVisit(patient);
                    setState(() => _queueAppointmentId = appointment.id);
                  }
                : null,
          ),
        ),
      if (session.can(AppFeature.inventory))
        _WorkspaceDestination(
          feature: AppFeature.inventory,
          label: labels.text('pharmacy'),
          icon: Icons.inventory_2_outlined,
          selectedIcon: Icons.inventory_2,
          page: const TabStockInward(),
        ),
      if (session.can(AppFeature.vaccination))
        _WorkspaceDestination(
          feature: AppFeature.vaccination,
          label: labels.text('vaccines'),
          icon: Icons.vaccines_outlined,
          selectedIcon: Icons.vaccines,
          page: const VaccinationScreen(),
        ),
      if (session.can(AppFeature.reminders))
        _WorkspaceDestination(
          feature: AppFeature.reminders,
          label: labels.text('reminders'),
          icon: Icons.notifications_active_outlined,
          selectedIcon: Icons.notifications_active,
          page: const RemindersScreen(),
        ),
      if (session.can(AppFeature.billing))
        _WorkspaceDestination(
          feature: AppFeature.billing,
          label: labels.text('billing'),
          icon: Icons.receipt_long_outlined,
          selectedIcon: Icons.receipt_long,
          page: const BillingScreen(),
        ),
      if (session.can(AppFeature.finance))
        _WorkspaceDestination(
          feature: AppFeature.finance,
          label: strings.finance,
          icon: Icons.account_balance_wallet_outlined,
          selectedIcon: Icons.account_balance_wallet,
          page: const FinanceLedgerScreen(),
        ),
      if (session.can(AppFeature.reports))
        _WorkspaceDestination(
          feature: AppFeature.reports,
          label: labels.text('reports'),
          icon: Icons.query_stats_outlined,
          selectedIcon: Icons.query_stats,
          page: const ReportsScreen(),
        ),
      if (session.can(AppFeature.dataExchange))
        _WorkspaceDestination(
          feature: AppFeature.dataExchange,
          label: labels.text('exchange'),
          icon: Icons.import_export_outlined,
          selectedIcon: Icons.import_export,
          page: const DataExchangeScreen(),
        ),
      if (session.can(AppFeature.team))
        _WorkspaceDestination(
          feature: AppFeature.team,
          label: strings.team,
          icon: Icons.admin_panel_settings_outlined,
          selectedIcon: Icons.admin_panel_settings,
          page: const TeamRolesScreen(),
        ),
      if (session.can(AppFeature.clinicSetup))
        _WorkspaceDestination(
          feature: AppFeature.clinicSetup,
          label: session.isAllClinics
              ? context.tr('console', 'platformTitle')
              : labels.text('setup'),
          icon: Icons.settings_suggest_outlined,
          selectedIcon: Icons.settings_suggest,
          page: session.isAllClinics
              ? const PlatformSettingsScreen()
              : const ClinicSetupScreen(),
        ),
      if (session.can(AppFeature.ownerActivity))
        _WorkspaceDestination(
          feature: AppFeature.ownerActivity,
          label: context.tr('console', 'nav_ownerActivity'),
          icon: Icons.history_outlined,
          selectedIcon: Icons.history,
          page: OwnerActivityPage(console: _console),
        ),
      if (session.can(AppFeature.ownerData))
        _WorkspaceDestination(
          feature: AppFeature.ownerData,
          label: context.tr('console', 'nav_ownerData'),
          icon: Icons.storage_outlined,
          selectedIcon: Icons.storage,
          page: PlatformDataScreen(console: _console),
        ),
      if (session.can(AppFeature.prescriptionTemplates))
        _WorkspaceDestination(
          feature: AppFeature.prescriptionTemplates,
          label: labels.text('templates'),
          icon: Icons.snippet_folder_outlined,
          selectedIcon: Icons.snippet_folder,
          page: TemplateLibraryScreen(
            onUse: !session.can(AppFeature.createPrescription)
                ? null
                : (template) {
                    final index = destinations.indexWhere(
                      (d) => d.feature == AppFeature.createPrescription,
                    );
                    if (index < 0) return;
                    setState(() {
                      _prescriptionPatient = null;
                      _prescriptionToEdit = null;
                      _prescriptionTemplate = template;
                      _prescriptionFormVersion++;
                      _selected = AppFeature.createPrescription;
                    });
                  },
          ),
        ),
      if (session.can(AppFeature.treatmentPlans))
        _WorkspaceDestination(
          feature: AppFeature.treatmentPlans,
          label: labels.text('plans'),
          icon: Icons.route_outlined,
          selectedIcon: Icons.route,
          page: const TreatmentPlansScreen(),
        ),
      if (session.can(AppFeature.laboratory))
        _WorkspaceDestination(
          feature: AppFeature.laboratory,
          label: labels.text('laboratory'),
          icon: Icons.science_outlined,
          selectedIcon: Icons.science,
          page: const LaboratoryScreen(),
        ),
      if (session.can(AppFeature.staffMessages))
        _WorkspaceDestination(
          feature: AppFeature.staffMessages,
          label: labels.text('messages'),
          icon: Icons.forum_outlined,
          selectedIcon: Icons.forum,
          page: const StaffMessagesScreen(),
        ),
      if (session.can(AppFeature.patientInbox))
        _WorkspaceDestination(
          feature: AppFeature.patientInbox,
          label: context.tr('portal', 'patientInbox'),
          icon: Icons.mark_chat_unread_outlined,
          selectedIcon: Icons.mark_chat_unread,
          page: const PatientInboxScreen(),
        ),
    ];
    final order = menuOrder(session.roles, allClinics: session.isAllClinics);
    destinations.sort(
      (a, b) => order.indexOf(a.feature).compareTo(order.indexOf(b.feature)),
    );
    if (destinations.isEmpty) {
      // Figma 55: nothing this account's roles may open here.
      return RestrictedWorkspaceScreen(
        reason: RestrictedReason.noAccess,
        name: session.displayName,
        clinicName: session.clinicName,
        roles: session.roles,
        clinicId: session.activeClinicId,
        uid: ClinicAuth.instance.currentUser?.uid ?? '',
        onSignOut: () => _logOut(context),
      );
    }
    final toOpen = _toOpen;
    if (toOpen != null) {
      _toOpen = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _selectFeature(destinations, toOpen);
      });
    }
    final selectedIndex = destinations
        .indexWhere((d) => d.feature == _selected)
        .clamp(0, destinations.length - 1);
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.medium;
    final features = destinations.map((d) => d.feature).toList();
    final selectedFeature = destinations[selectedIndex].feature;
    AppInsights.pageOpened(selectedFeature.name);
    final pages = LazyWorkspacePages(
      key: ValueKey(workspaceScope),
      features: features,
      selected: selectedFeature,
      pages: destinations.map((d) => d.page).toList(),
    );

    return Theme(
      data: Theme.of(context),
      child: AdaptiveWorkspace(
        figmaNavigation: true,
        footer: Row(
          children: [
            const CircleAvatar(
              radius: 13,
              backgroundColor: Colors.white,
              child: Icon(Icons.person_outline, size: 16),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    session.professionalName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFontSize.caption,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    session.role.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: AppFontSize.micro),
                  ),
                ],
              ),
            ),
          ],
        ),
        navigationIconBuilder: (id) {
          final icon = switch (id) {
            'dashboard' => 'imgLayoutDashboard',
            'patients' => 'imgUsers',
            'appointments' => 'imgCalendarDays',
            'reception' => 'imgListOrdered',
            'billing' => 'imgReceipt',
            'clinicSetup' => 'imgSettings2',
            _ => null,
          };
          // One icon set, tinted here: the exported SVGs carry the colours of
          // the Figma frame they came from, which hid some icons when a
          // different page was selected.
          final color = id == selectedFeature.name
              ? Colors.white
              : UviloTheme.muted;
          return icon == null
              ? Icon(
                  destinations.firstWhere((d) => d.feature.name == id).icon,
                  size: 18,
                  color: color,
                )
              : SizedBox(
                  width: 18,
                  height: 18,
                  child: SvgPicture.asset(
                    'assets/figma/phase2/n4_18003_$icon.svg',
                    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
                    excludeFromSemantics: true,
                  ),
                );
        },
        destinations: [
          for (final d in destinations)
            WorkspaceDestination(
              id: d.feature.name,
              label: d.label,
              icon: d.icon,
            ),
        ],
        selectedId: selectedFeature.name,
        onSelect: (id) =>
            _selectFeature(destinations, AppFeature.values.byName(id)),
        title: destinations[selectedIndex].label,
        clinicLabel: session.clinicName,
        actions: [
          if (session.role == AppRole.platformOwner && !session.isAllClinics)
            TextButton.icon(
              key: const Key('owner-back'),
              onPressed: session.showAllClinics,
              icon: const Icon(Icons.arrow_back, size: 18),
              label: Text(context.tr('home', 'allClinics')),
            ),
          if (session.can(AppFeature.patients))
            IconButton(
              tooltip: labels.text('addPatient'),
              onPressed: addPatient,
              icon: const Icon(Icons.person_add_alt_outlined),
            ),

          // Under All clinics the Clinics page opens them.
          if (!session.isAllClinics &&
              (session.role == AppRole.platformOwner ||
                  session.clinicIds.length > 1))
            PopupMenuButton<String>(
              tooltip: context.tr('home', 'switchClinic'),
              icon: const Icon(Icons.domain_outlined),
              onSelected: (value) => value == SessionController.allClinicsId
                  ? session.showAllClinics()
                  : session.selectClinic(value),
              itemBuilder: (_) => [
                if (session.role == AppRole.platformOwner)
                  PopupMenuItem(
                    value: SessionController.allClinicsId,
                    child: Row(
                      children: [
                        if (session.isAllClinics)
                          const Icon(Icons.check, size: 18),
                        if (session.isAllClinics) const SizedBox(width: 8),
                        Text(context.tr('home', 'allClinics')),
                      ],
                    ),
                  ),
                ...session.clinicIds.map(
                  (id) => PopupMenuItem(
                    value: id,
                    child: Row(
                      children: [
                        if (id == session.activeClinicId)
                          const Icon(Icons.check, size: 18),
                        if (id == session.activeClinicId)
                          const SizedBox(width: 8),
                        Flexible(child: Text(session.clinicNameFor(id))),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          if (!compact)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              child: SyncStatusBanner(compact: true),
            ),
          PopupMenuButton<String>(
            tooltip: strings.language,
            icon: const Icon(Icons.translate),
            onSelected: (languageCode) =>
                context.read<LocaleProvider>().setLocale(Locale(languageCode)),
            itemBuilder: (context) => [
              for (final language in AppLanguages.all)
                PopupMenuItem(
                  value: language.code,
                  child: Text(language.nativeName),
                ),
            ],
          ),
          IconButton(
            tooltip: context.tr('home', 'myProfile'),
            onPressed: () => _editProfile(context),
            icon: const Icon(Icons.account_circle_outlined),
          ),
          IconButton(
            tooltip: strings.logout,
            onPressed: () => _logOut(context),
            icon: const Icon(Icons.logout),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
        compactActions: [
          if (session.can(AppFeature.patients))
            IconButton(
              tooltip: labels.text('addPatient'),
              onPressed: addPatient,
              icon: const Icon(Icons.person_add_alt_outlined),
            ),
        ],
        compactMenu: [
          if (!session.isAllClinics &&
              (session.role == AppRole.platformOwner ||
                  session.clinicIds.length > 1))
            WorkspaceMenuAction(
              icon: Icons.domain_outlined,
              label: context.tr('home', 'switchClinic'),
              onSelected: (context) => _chooseClinic(context, session),
            ),
          WorkspaceMenuAction(
            icon: Icons.translate,
            label: strings.language,
            onSelected: _chooseLanguage,
          ),
          WorkspaceMenuAction(
            icon: Icons.account_circle_outlined,
            label: context.tr('home', 'myProfile'),
            onSelected: _editProfile,
          ),
          WorkspaceMenuAction(
            icon: Icons.logout,
            label: strings.logout,
            onSelected: _logOut,
          ),
        ],
        child: Column(
          children: [
            PlatformAnnouncementBanner(
              patient: session.role == AppRole.patient,
            ),
            PushPromptBanner(patient: session.role == AppRole.patient),
            Expanded(
              child: Stack(
                children: [
                  Offstage(offstage: _workspacePatient != null, child: pages),
                  if (_workspacePatient != null)
                    PatientWorkspace(
                      key: ValueKey(
                        '${session.activeClinicId}:${_workspacePatient!.id}',
                      ),
                      patient: _workspacePatient!,
                      embedded: true,
                      onBack: () => setState(() => _workspacePatient = null),
                      onBook: session.can(AppFeature.appointments)
                          ? () => bookPatient(_workspacePatient!)
                          : null,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _logOut(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('home', 'logOut')),
        content: Text(context.tr('home', 'areYouSureYouWant')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('home', 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('home', 'logOut2')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await signOutToLogin(context);
  }

  /// Phone version of the header language menu: a bottom sheet list.
  Future<void> _chooseLanguage(BuildContext context) async {
    final current = Localizations.localeOf(context).languageCode;
    final code = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final language in AppLanguages.all)
                ListTile(
                  title: Text(language.nativeName),
                  trailing: language.code == current
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(sheetContext, language.code),
                ),
            ],
          ),
        ),
      ),
    );
    if (code != null && context.mounted) {
      await context.read<LocaleProvider>().setLocale(Locale(code));
    }
  }

  /// Phone version of the header clinic switcher: a bottom sheet list.
  Future<void> _chooseClinic(
    BuildContext context,
    SessionController session,
  ) async {
    final value = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              if (session.role == AppRole.platformOwner)
                ListTile(
                  leading: const Icon(Icons.apps_outlined),
                  title: Text(context.tr('home', 'allClinics')),
                  trailing: session.isAllClinics
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(
                    sheetContext,
                    SessionController.allClinicsId,
                  ),
                ),
              for (final id in session.clinicIds)
                ListTile(
                  leading: const Icon(Icons.domain_outlined),
                  title: Text(session.clinicNameFor(id)),
                  trailing: id == session.activeClinicId
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.pop(sheetContext, id),
                ),
            ],
          ),
        ),
      ),
    );
    if (value == null) return;
    if (value == SessionController.allClinicsId) {
      session.showAllClinics();
    } else {
      session.selectClinic(value);
    }
  }

  Future<void> _editProfile(BuildContext context) async {
    final authUser = ClinicAuth.instance.currentUser;
    if (authUser == null) return;
    final session = context.read<SessionController>();
    final name = TextEditingController(text: session.displayName);
    final phone = TextEditingController();
    final email = TextEditingController(text: authUser.email ?? '');
    final profile = await ClinicStore.instance
        .collection('users')
        .doc(authUser.uid)
        .get();
    phone.text = profile.data()?['phone']?.toString() ?? '';
    if (!context.mounted) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('home', 'myProfile')),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: InputDecoration(
                  labelText: context.tr('home', 'name'),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(
                  labelText: context.tr('home', 'email'),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: context.tr('home', 'phone'),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () {
                    Navigator.pop(dialogContext, false);
                    // That page asks for the current password first.
                    context.push('/account-security');
                  },
                  icon: const Icon(Icons.password_outlined),
                  label: Text(context.tr('home', 'changePassword')),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () {
                    Navigator.pop(dialogContext, false);
                    context.push('/account-security');
                  },
                  icon: const Icon(Icons.security_outlined),
                  label: Text(context.tr('account', 'securityTitle')),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () {
                    Navigator.pop(dialogContext, false);
                    context.push('/about');
                  },
                  icon: const Icon(Icons.support_agent_outlined),
                  label: Text(context.tr('brand', 'aboutSupport')),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('home', 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('home', 'save')),
          ),
        ],
      ),
    );
    if (saved != true || !context.mounted) return;
    final service = context.read<FirebaseFireStore>();
    await authUser.updateDisplayName(name.text.trim());
    await service.updateMemberDetails(
      authUser.uid,
      name: name.text,
      phone: phone.text,
    );
    final requestedEmail = email.text.trim().toLowerCase();
    if (requestedEmail.isNotEmpty && requestedEmail != authUser.email) {
      await authUser.verifyBeforeUpdateEmail(requestedEmail);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${context.tr('home', 'emailCheck')} $requestedEmail',
            ),
          ),
        );
      }
    }
  }

  Future<void> _setRequiredPassword(BuildContext context) async {
    final password = TextEditingController();
    final confirmation = TextEditingController();
    String? problem;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setLocal) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: Text(context.tr('home', 'setYourNewPassword')),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr('home', 'passwordRequiredHint')),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: password,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: context.tr('home', 'newPassword'),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  TextField(
                    controller: confirmation,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: context.tr('home', 'confirmPassword'),
                      errorText: problem,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () {
                  final accepted = PasswordRule.accepts(
                    password.text,
                    email: ClinicAuth.instance.currentUser?.email ?? '',
                  );
                  if (!accepted || password.text != confirmation.text) {
                    setLocal(
                      () => problem = accepted
                          ? context.tr('home', 'passwordDiffers')
                          : context.tr('account', 'passwordRule'),
                    );
                    return;
                  }
                  Navigator.pop(dialogContext, true);
                },
                child: Text(context.tr('home', 'updatePassword')),
              ),
            ],
          ),
        ),
      ),
    );
    if (saved == true) {
      try {
        await ClinicAuth.instance.currentUser!.updatePassword(password.text);
        if (context.mounted) {
          await context.read<SessionController>().markPasswordChanged();
        }
      } catch (_) {
        _passwordDialogShown = false;
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(context.tr('home', 'pleaseSignInAgainThen')),
            ),
          );
        }
      }
    } else {
      _passwordDialogShown = false;
    }
  }
}

class _WorkspaceDestination {
  const _WorkspaceDestination({
    required this.feature,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.page,
  });

  final AppFeature feature;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget page;
}
