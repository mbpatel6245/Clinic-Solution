import '../../../../features/payments/presentation/cancel_bill_dialog.dart';
import '../../../../features/payments/presentation/new_invoice_dialog.dart';
import '../../../../features/payments/data/payments_repository.dart';
import '../../../../features/branches/presentation/clinic_branches_section.dart';
import '../../../../features/clinic_settings/presentation/clinic_onboarding.dart';
import '../../../../features/clinic_settings/presentation/clinic_settings_panels.dart';
import '../../../../features/payments/presentation/bill_document.dart';
import '../../../../features/payments/domain/upi.dart';
import '../../../../features/payments/presentation/payment_widgets.dart';
import '../../../../features/payments/presentation/upi_payment.dart';
import '../../../../features/clinical/presentation/clinical_artifact_labels.dart';
import '../../../../features/clinical/presentation/patient_clinical_copies.dart';
import '../../../../features/patient_portal/presentation/patient_portal_sections.dart';
import '../../../../features/reminder_rule/presentation/reminder_rule_page.dart';
import '../../../../features/patient_portal/presentation/patient_inbox_screen.dart'
    show BillingRequestsSection;
import '../../../../features/public_site/presentation/clinic_page_publisher.dart';
import '../../../../features/owner/data/owner_dashboard_repository.dart';
import '../../../../features/owner/presentation/owner_console.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import '../../../../features/data_export/presentation/clinic_export_card.dart';
import '../../../../features/waiting_room/presentation/token_display_screen.dart';
import '../../../../features/appointments/data/operational_repository.dart';
import '../../../../features/appointments/presentation/arrival_review.dart';
import '../../../../features/front_desk/presentation/cancel_visit_dialog.dart';
import '../../../../features/front_desk/presentation/no_show_review.dart';
import '../../../../features/patients/presentation/patient_picker.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/platform/scoped_clinic_callable.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../../core/auth/app_role.dart';
import '../../../../core/design/app_theme.dart';
import '../../../../core/utils/csv.dart';
import '../../../../core/utils/form_checks.dart';
import '../../../../features/clinical/presentation/clinical_record_overview.dart';
import '../../../../features/referrals/presentation/referral_letters_panel.dart';
import '../../../../features/vaccination/presentation/vaccine_schedule_dialog.dart';
import '../../../../features/video_consult/data/video_consult_repository.dart';
import '../../../../features/video_consult/presentation/video_fee_clinic.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../core/design/revamp_labels.dart';
import '../../../../data/datasources/clinical_models.dart';
import '../../../../data/datasources/enterprise_models.dart';
import '../../../../data/datasources/record_correction.dart';
import '../../../widgets/correction_history.dart';
import '../../../../services/firestore_services.dart';
import '../../../../services/session_controller.dart';
import '../../../widgets/app_design.dart';
import '../revamp/complete_booking.dart';
import '../../../widgets/clock_field.dart';
import 'notification_templates_screen.dart';
import '../revamp/queue_workspace.dart';
import '../revamp/patient_registry.dart';
import '../revamp/patient_workspace.dart';
import '../../../../data/datasources/patient_intake.dart';
import '../../../../l10n/ui_text.dart';

String _money(BuildContext context, double value) =>
    NumberFormat.simpleCurrency(name: 'INR').format(value);

void _notice(BuildContext context, String message) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text(message)));

/// The parts of Clinic settings, shown one at a time.
enum _SettingsTab { details, publicPage, features, branches, plan }

class ClinicSetupScreen extends StatefulWidget {
  const ClinicSetupScreen({super.key});

  @override
  State<ClinicSetupScreen> createState() => _ClinicSetupScreenState();
}

class _ClinicSetupScreenState extends State<ClinicSetupScreen> {
  _SettingsTab _tab = _SettingsTab.details;

  @override
  Widget build(BuildContext context) {
    final service = context.read<FirebaseFireStore>();
    final session = context.watch<SessionController>();
    final isOwner = session.role == AppRole.platformOwner;
    return StreamBuilder<List<ClinicProfile>>(
      stream: isOwner
          ? service.streamAllClinics()
          : service.streamClinics([session.activeClinicId]),
      builder: (context, snapshot) {
        final clinics = snapshot.data ?? const <ClinicProfile>[];
        ClinicProfile? selectedClinic;
        for (final clinic in clinics) {
          if (clinic.id == session.activeClinicId) selectedClinic = clinic;
        }
        final manager = session.roles.any(
          (r) => const {
            AppRole.platformOwner,
            AppRole.clinicAdmin,
            AppRole.branchManager,
          }.contains(r),
        );
        final tabs = [
          _SettingsTab.details,
          if (manager) _SettingsTab.publicPage,
          _SettingsTab.features,
          if (manager) _SettingsTab.branches,
          // A branch shares its main clinic's plan; it is managed there.
          if (manager && selectedClinic?.isBranch == false) _SettingsTab.plan,
        ];
        final tab = tabs.contains(_tab) ? _tab : _SettingsTab.details;
        return AppPage(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _heading(
                context,
                context.tr('settings', 'title'),
                context.tr('settings', 'intro'),
              ),
              const SizedBox(height: AppSpacing.lg),
              if (!snapshot.hasData && !snapshot.hasError)
                const Center(child: AppSpinner())
              else if (selectedClinic == null) ...[
                const SizedBox(height: AppSpacing.lg),
                AppSection(
                  child: Text(context.tr('admin', 'selectAClinicToEdit')),
                ),
              ] else ...[
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final t in tabs)
                      ChoiceChip(
                        key: ValueKey('settings-tab-${t.name}'),
                        label: Text(context.tr('settings', 'tab_${t.name}')),
                        selected: t == tab,
                        onSelected: (_) => setState(() => _tab = t),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                if (tab == _SettingsTab.details)
                  LayoutBuilder(
                    builder: (context, box) {
                      final clinic = selectedClinic!;
                      final main = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (clinicSetupIncomplete(clinic)) ...[
                            _SetupBanner(
                              onContinue: () =>
                                  _openOnboarding(context, clinic),
                            ),
                            const SizedBox(height: AppSpacing.md),
                          ],
                          ClinicProfileCard(
                            clinic: clinic,
                            actions: Wrap(
                              spacing: AppSpacing.xs,
                              children: [
                                FilledButton.icon(
                                  onPressed: () =>
                                      _editClinic(context, selectedClinic!),
                                  icon: const Icon(Icons.edit_outlined),
                                  label: Text(
                                    context.tr('admin', 'editProfile'),
                                  ),
                                ),
                                if (isOwner)
                                  TextButton.icon(
                                    key: const Key('setup-delete-clinic'),
                                    style: TextButton.styleFrom(
                                      foregroundColor: AppColors.danger,
                                    ),
                                    onPressed: () =>
                                        _deleteClinic(context, selectedClinic!),
                                    icon: const Icon(Icons.delete_outline),
                                    label: Text(
                                      context.tr('admin', 'deleteClinic'),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          OperatingHoursCard(
                            clinic: clinic,
                            onEdit: () => _editClinic(context, clinic),
                          ),
                        ],
                      );
                      final side = Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ClinicOverviewCard(
                            clinic: clinic,
                            enabledModules: ClinicModule.values
                                .where(
                                  (m) =>
                                      session.platformEnabledModules.contains(
                                        m,
                                      ) &&
                                      (m == ClinicModule.patients ||
                                          m == ClinicModule.clinical ||
                                          clinic.enabledModules.contains(m)),
                                )
                                .length,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          ClinicPrivacyCard(clinic: clinic),
                          const SizedBox(height: AppSpacing.md),
                          AppointmentRemindersCard(
                            key: ValueKey('reminders-${clinic.id}'),
                            clinicId: clinic.id,
                            clinicName: clinic.name,
                          ),
                        ],
                      );
                      if (box.maxWidth < 1000) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            main,
                            const SizedBox(height: AppSpacing.md),
                            side,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: main),
                          const SizedBox(width: AppSpacing.md),
                          SizedBox(width: 300, child: side),
                        ],
                      );
                    },
                  ),
                if (tab == _SettingsTab.features)
                  ClinicFeaturesSection(clinic: selectedClinic),
                if (tab == _SettingsTab.publicPage) ...[
                  ClinicPagePublisherSection(
                    key: ValueKey('public-${selectedClinic.id}'),
                    clinicId: selectedClinic.id,
                    clinicName: selectedClinic.name,
                  ),
                  if (clinicVideoEnabled) ...[
                    const SizedBox(height: AppSpacing.lg),
                    ClinicVideoFeeSection(
                      key: ValueKey('video-fee-${selectedClinic.id}'),
                      clinicId: selectedClinic.id,
                    ),
                  ],
                ],
                if (tab == _SettingsTab.branches)
                  ClinicBranchesSection(
                    key: ValueKey('branches-${selectedClinic.id}'),
                    clinic: selectedClinic,
                    memberClinicIds: session.clinicIds,
                    onSwitch: session.selectClinic,
                  ),
                if (tab == _SettingsTab.plan)
                  ClinicPlanSection(
                    key: ValueKey('plan-${selectedClinic.id}'),
                    clinicId: selectedClinic.id,
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _openOnboarding(
    BuildContext context,
    ClinicProfile clinic,
  ) async {
    final service = context.read<FirebaseFireStore>();
    final locale = Localizations.localeOf(context).languageCode;
    final launched = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ClinicOnboardingScreen(
          clinic: clinic,
          onSave: service.saveClinic,
          onInvite: (name, email, role) => service.inviteTeamMember(
            email,
            role,
            name: name,
            clinicId: clinic.id,
            roles: [role],
            locale: locale,
          ),
        ),
      ),
    );
    if (launched == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('onboard', 'launched'))),
      );
    }
  }

  Future<void> _editClinic(BuildContext context, ClinicProfile clinic) async {
    final isOwner =
        context.read<SessionController>().role == AppRole.platformOwner;
    final name = TextEditingController(text: clinic.name);
    final code = TextEditingController(text: clinic.code);
    final phone = TextEditingController(text: clinic.phone);
    final address = TextEditingController(text: clinic.address);
    final upiId = TextEditingController(text: clinic.upiId);
    final openingTime = TextEditingController(text: clinic.openingTime);
    final closingTime = TextEditingController(text: clinic.closingTime);
    var active = clinic.active;
    var sharePrescriptions = clinic.sharePrescriptionsWithPatients;
    var shareArtifacts = clinic.shareClinicalArtifactsWithPatients;
    var aiEnabled = clinic.aiEnabled;
    var doctorsCollect = clinic.doctorsCollectPayment;
    var workingDays = <int>{...clinic.workingDays};
    var problem = '';
    String check(BuildContext context) => name.text.trim().isEmpty
        ? context.tr('admin', 'clinicNameNeeded')
        : phone.text.trim().isNotEmpty && !isPhoneNumber(phone.text)
        ? context.tr('revamp', 'invalidPhone')
        : upiId.text.trim().isNotEmpty && !isUpiId(upiId.text)
        ? context.tr('payments', 'upiIdInvalid')
        : !isOpeningHours(openingTime.text, closingTime.text)
        ? context.tr('onboard', 'badHours')
        : workingDays.isEmpty
        ? context.tr('onboard', 'pickADay')
        : '';
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(context.tr('admin', 'clinicProfile')),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: name,
                    decoration: InputDecoration(
                      labelText: context.tr('admin', 'clinicName'),
                    ),
                  ),
                  if (isOwner)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(context.tr('admin', 'clinicActive')),
                      subtitle: Text(
                        context.tr('admin', 'disabledClinicsCannotBeUsed'),
                      ),
                      value: active,
                      onChanged: (value) => setState(() => active = value),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: code,
                    decoration: InputDecoration(
                      labelText: context.tr('admin', 'clinicCode'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: phone,
                    decoration: InputDecoration(
                      labelText: context.tr('admin', 'phone'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: address,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: context.tr('admin', 'address'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('clinic-upi-id'),
                    controller: upiId,
                    autocorrect: false,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: context.tr('payments', 'upiId'),
                      helperText: context.tr('payments', 'upiIdHelp'),
                      helperMaxLines: 3,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ClockField(
                          controller: openingTime,
                          label: context.tr('onboard', 'opensAt'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ClockField(
                          controller: closingTime,
                          label: context.tr('onboard', 'closesAt'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      context.tr('admin', 'openDays'),
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children:
                          [
                                (1, context.tr('admin', 'mon')),
                                (2, context.tr('admin', 'tue')),
                                (3, context.tr('admin', 'wed')),
                                (4, context.tr('admin', 'thu')),
                                (5, context.tr('admin', 'fri')),
                                (6, context.tr('admin', 'sat')),
                                (7, context.tr('admin', 'sun')),
                              ]
                              .map(
                                (day) => FilterChip(
                                  label: Text(day.$2),
                                  selected: workingDays.contains(day.$1),
                                  onSelected: (selected) => setState(() {
                                    workingDays = {...workingDays};
                                    selected
                                        ? workingDays.add(day.$1)
                                        : workingDays.remove(day.$1);
                                  }),
                                ),
                              )
                              .toList(),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      context.tr('admin', 'sharePrescriptionsWithPatients'),
                    ),
                    subtitle: Text(
                      context.tr('admin', 'enablesTheShareOptionWhen'),
                    ),

                    value: sharePrescriptions,
                    onChanged: (value) =>
                        setState(() => sharePrescriptions = value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(ArtifactLabels.of(context)('sharingSetting')),
                    subtitle: Text(
                      ArtifactLabels.of(context)('sharingSettingHint'),
                    ),
                    value: shareArtifacts,
                    onChanged: (value) =>
                        setState(() => shareArtifacts = value),
                  ),
                  SwitchListTile(
                    key: const ValueKey('clinic-doctors-collect'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.tr('payments', 'doctorsCollect')),
                    subtitle: Text(
                      context.tr('payments', 'doctorsCollectHint'),
                    ),
                    value: doctorsCollect,
                    onChanged: (value) =>
                        setState(() => doctorsCollect = value),
                  ),
                  SwitchListTile(
                    key: const ValueKey('clinic-ai-enabled'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.tr('aiAssist', 'settingTitle')),
                    subtitle: Text(context.tr('aiAssist', 'settingHint')),
                    value: aiEnabled,
                    onChanged: (value) => setState(() => aiEnabled = value),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (problem.isNotEmpty) _FormProblem(problem),
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.tr('admin', 'cancel')),
            ),
            FilledButton(
              onPressed: () {
                final found = check(context);
                if (found.isEmpty) {
                  Navigator.pop(context, true);
                } else {
                  setState(() => problem = found);
                }
              },
              child: Text(context.tr('admin', 'save')),
            ),
          ],
        ),
      ),
    );
    if (saved == true && context.mounted) {
      if (clinic.active && !active) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(context.tr('admin', 'disableClinic')),
            content: Text('Disable ${clinic.name} for all assigned members?'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(context.tr('admin', 'cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(context.tr('admin', 'disable')),
              ),
            ],
          ),
        );
        if (confirmed != true || !context.mounted) return;
      }
      try {
        await context.read<FirebaseFireStore>().saveClinic(
          clinic.copyWith(
            name: name.text.trim(),
            code: code.text.trim(),
            phone: phone.text.trim(),
            address: address.text.trim(),
            upiId: upiId.text.trim(),
            active: active,
            openingTime: openingTime.text.trim(),
            closingTime: closingTime.text.trim(),
            workingDays: workingDays,
            sharePrescriptionsWithPatients: sharePrescriptions,
            shareClinicalArtifactsWithPatients: shareArtifacts,
            aiEnabled: aiEnabled,
            doctorsCollectPayment: doctorsCollect,
          ),
        );
        if (context.mounted) {
          _notice(context, context.tr('admin', 'clinicSaved'));
        }
      } catch (error) {
        if (context.mounted) {
          _notice(
            context,
            context.tr(
              'admin',
              error is StateError &&
                      error.message == FirebaseFireStore.clinicNameTaken
                  ? 'clinicNameTaken'
                  : 'clinicNotSaved',
            ),
          );
        }
      }
    }
  }

  Future<void> _deleteClinic(BuildContext context, ClinicProfile clinic) async {
    final session = context.read<SessionController>();
    final deleted = await deleteClinicFlow(
      context,
      OwnerDashboardRepository(),
      clinic.id,
      clinic.name,
    );
    if (deleted) await session.showAllClinics();
  }
}

/// Asks for a name, creates the clinic and opens it to finish its setup.
Future<void> createClinicFlow(BuildContext context) async {
  final name = TextEditingController();
  var sharePrescriptions = false;
  final saved = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(context.tr('admin', 'createClinic')),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _field(name, context.tr('admin', 'clinicName')),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  context.tr('admin', 'sharePrescriptionsWithPatients'),
                ),
                subtitle: Text(
                  context.tr('admin', 'doctorsCanStillChooseSharing'),
                ),
                value: sharePrescriptions,
                onChanged: (value) =>
                    setState(() => sharePrescriptions = value),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('admin', 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('admin', 'create')),
          ),
        ],
      ),
    ),
  );
  if (saved != true || name.text.trim().isEmpty || !context.mounted) return;
  final String id;
  try {
    id = await context.read<FirebaseFireStore>().createClinic(
      name.text,
      sharePrescriptionsWithPatients: sharePrescriptions,
    );
  } catch (error) {
    if (context.mounted) {
      _notice(
        context,
        error is StateError
            ? context.tr('console', 'nameTaken')
            : context.tr('console', 'err_generic'),
      );
    }
    return;
  }
  if (context.mounted) {
    await context.read<SessionController>().selectClinic(id);
  }
}

/// Settings that apply to every clinic, for the product owner.
class PlatformSettingsScreen extends StatelessWidget {
  const PlatformSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => AppPage(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPageHeading(
          title: context.tr('console', 'platformTitle'),
          introduction: context.tr('console', 'platformIntro'),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSection(
          title: context.tr('admin', 'smsEmailTemplates'),
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.edit_notifications_outlined),
            title: Text(context.tr('admin', 'manageMessageTemplates')),
            subtitle: Text(
              context.tr('admin', 'accountInvitationAppointmentReminderAnd'),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const NotificationTemplatesScreen(),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _PlatformModulesCard(
          enabledModules: context
              .watch<SessionController>()
              .platformEnabledModules,
        ),
        const SizedBox(height: AppSpacing.lg),
        StreamBuilder<PlatformNotificationSettings>(
          stream: context
              .read<FirebaseFireStore>()
              .streamPlatformNotificationSettings(),
          builder: (context, snapshot) => _GlobalNotificationSettingsCard(
            settings: snapshot.data ?? const PlatformNotificationSettings(),
          ),
        ),
      ],
    ),
  );
}

class _PlatformModulesCard extends StatelessWidget {
  const _PlatformModulesCard({required this.enabledModules});

  final Set<ClinicModule> enabledModules;

  @override
  Widget build(BuildContext context) => AppSection(
    title: context.tr('admin', 'platformModules'),
    child: ModuleSwitchList(
      enabled: enabledModules,
      subtitle: (_, on) => context.tr(
        'admin',
        on ? 'availableToClinicsThatPurchased' : 'hiddenAndBlockedForEvery',
      ),
      onChanged: (module, on) {
        final disabled = ClinicModule.values.toSet()..removeAll(enabledModules);
        on ? disabled.remove(module) : disabled.add(module);
        return context.read<FirebaseFireStore>().savePlatformModuleSettings(
          PlatformModuleSettings(disabledModules: disabled),
        );
      },
    ),
  );
}

const _coreModules = {ClinicModule.patients, ClinicModule.clinical};

/// The feature switches of one clinic. Only the platform owner can turn them;
/// everyone else sees what is on.
class ClinicFeaturesSection extends StatelessWidget {
  const ClinicFeaturesSection({super.key, required this.clinic});

  final ClinicProfile clinic;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final isOwner = session.role == AppRole.platformOwner;
    final platform = session.platformEnabledModules;
    return AppSection(
      title: isOwner
          ? context.tr('settings', 'tab_features')
          : context.tr('admin', 'purchasedModules'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isOwner) ...[
            Text(context.tr('admin', 'moduleAskUvilo')),
            const SizedBox(height: AppSpacing.sm),
          ],
          ModuleSwitchList(
            key: ValueKey('modules-${clinic.id}'),
            enabled: {
              ...clinic.enabledModules,
              ..._coreModules,
            }.intersection(platform),
            locked: (module) =>
                !isOwner ||
                _coreModules.contains(module) ||
                !platform.contains(module),
            subtitle: (module, _) => context.tr(
              'admin',
              !platform.contains(module)
                  ? 'disabledPlatformWide'
                  : _coreModules.contains(module)
                  ? 'coreClinicalModule'
                  : isOwner
                  ? 'optionalEnableWhenThisClinic'
                  : clinic.enabledModules.contains(module)
                  ? 'moduleOn'
                  : 'moduleOff',
            ),
            onChanged: (module, on) {
              final modules = {...clinic.enabledModules};
              on ? modules.add(module) : modules.remove(module);
              return context.read<FirebaseFireStore>().saveClinicModules(
                clinic.id,
                modules,
              );
            },
          ),
        ],
      ),
    );
  }
}

/// [ClinicFeaturesSection] for a clinic known only by its id, as on the
/// owner's clinic page.
class ClinicFeaturesLoader extends StatefulWidget {
  const ClinicFeaturesLoader({super.key, required this.clinicId});

  final String clinicId;

  @override
  State<ClinicFeaturesLoader> createState() => _ClinicFeaturesLoaderState();
}

class _ClinicFeaturesLoaderState extends State<ClinicFeaturesLoader> {
  late final _clinics = context.read<FirebaseFireStore>().streamClinics([
    widget.clinicId,
  ]);

  @override
  Widget build(BuildContext context) => StreamBuilder<List<ClinicProfile>>(
    stream: _clinics,
    builder: (context, snapshot) {
      final clinic = snapshot.data?.firstOrNull;
      if (clinic != null) return ClinicFeaturesSection(clinic: clinic);
      return AppSection(
        title: context.tr('settings', 'tab_features'),
        child: snapshot.hasData || snapshot.hasError
            ? Text(context.tr('admin', 'featuresNotLoaded'))
            : const Center(child: AppSpinner()),
      );
    },
  );
}

/// One switch per module. A tapped switch moves at once and the list waits for
/// the save, because each save sends the whole set and a second one started
/// early would undo the first. A failed save moves the switch back and says so.
class ModuleSwitchList extends StatefulWidget {
  const ModuleSwitchList({
    super.key,
    required this.enabled,
    required this.subtitle,
    required this.onChanged,
    this.locked,
  });

  final Set<ClinicModule> enabled;
  final bool Function(ClinicModule module)? locked;
  final String Function(ClinicModule module, bool on) subtitle;
  final Future<void> Function(ClinicModule module, bool on) onChanged;

  @override
  State<ModuleSwitchList> createState() => _ModuleSwitchListState();
}

class _ModuleSwitchListState extends State<ModuleSwitchList> {
  bool _saving = false;

  /// The last tapped switch, shown as tapped until the saved set arrives.
  (ClinicModule, bool)? _tapped;

  @override
  void didUpdateWidget(ModuleSwitchList old) {
    super.didUpdateWidget(old);
    if (!setEquals(old.enabled, widget.enabled)) _tapped = null;
  }

  Future<void> _change(ClinicModule module, bool on) async {
    setState(() {
      _saving = true;
      _tapped = (module, on);
    });
    try {
      await widget.onChanged(module, on);
    } catch (_) {
      if (mounted) {
        setState(() => _tapped = null);
        _notice(context, context.tr('admin', 'couldNotSaveCheckYour'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (index, module) in ClinicModule.values.indexed) ...[
        if (index > 0) const Divider(height: 1),
        _tile(module),
      ],
    ],
  );

  Widget _tile(ClinicModule module) {
    final on = _tapped?.$1 == module
        ? _tapped!.$2
        : widget.enabled.contains(module);
    return SwitchListTile(
      key: ValueKey('module-${module.name}'),
      contentPadding: EdgeInsets.zero,
      secondary: CircleAvatar(
        backgroundColor: AppColors.soft,
        child: Icon(_moduleIcon(module), color: AppColors.ink),
      ),
      title: Text(module.displayName),
      subtitle: Text(widget.subtitle(module, on)),
      value: on,
      onChanged: _saving || (widget.locked?.call(module) ?? false)
          ? null
          : (value) => _change(module, value),
    );
  }
}

class _GlobalNotificationSettingsCard extends StatelessWidget {
  const _GlobalNotificationSettingsCard({required this.settings});

  final PlatformNotificationSettings settings;

  @override
  Widget build(BuildContext context) => AppSection(
    title: context.tr('admin', 'globalNotifications'),
    trailing: Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('global-send-test'),
          onPressed: () => _sendTest(context),
          icon: const Icon(Icons.send_outlined),
          label: Text(context.tr('admin', 'sendTest')),
        ),
        FilledButton.icon(
          onPressed: () => _configure(context),
          icon: const Icon(Icons.notifications_active_outlined),
          label: Text(context.tr('admin', 'configureProviders')),
        ),
      ],
    ),
    child: Wrap(
      spacing: AppSpacing.lg,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Chip(label: Text(context.tr('admin', 'clinicNotificationsMsg91'))),
        Chip(label: Text(context.tr('admin', 'automaticFallbackDisabled'))),
        Text(context.tr('admin', 'appliesToEveryClinicCredentials')),
      ],
    ),
  );

  /// Sends one test message through the live setup. App notifications go to
  /// the owner's own signed-in devices.
  Future<void> _sendTest(BuildContext context) async {
    var channel = 'whatsapp';
    final recipient = TextEditingController();
    final send = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(context.tr('admin', 'sendTest')),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: channel,
                  decoration: InputDecoration(
                    labelText: context.tr('admin', 'notificationChannels'),
                  ),
                  items: [
                    for (final c in const ['whatsapp', 'email', 'sms', 'push'])
                      DropdownMenuItem(
                        value: c,
                        child: Text(context.tr('admin', 'channel_$c')),
                      ),
                  ],
                  onChanged: (v) => setState(() => channel = v ?? channel),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (channel == 'push')
                  Text(context.tr('admin', 'testPushHint'))
                else
                  TextField(
                    controller: recipient,
                    decoration: InputDecoration(
                      labelText: context.tr('admin', 'testRecipient'),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(context.tr('admin', 'cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(context.tr('admin', 'sendTest')),
            ),
          ],
        ),
      ),
    );
    final to = recipient.text.trim();
    recipient.dispose();
    if (send != true || !context.mounted) return;
    final transport = ScopedClinicCallable('platform');
    try {
      final result = await transport.call('sendTestNotification', {
        'channel': channel,
        'recipient': to,
      });
      if (context.mounted) {
        _notice(
          context,
          result['ok'] == true
              ? context.tr('admin', 'testSent')
              : '${context.tr('admin', 'testNotSent')} (${result['status'] ?? ''})',
        );
      }
    } on ClinicCallableFailure catch (error) {
      if (context.mounted) {
        _notice(
          context,
          '${context.tr('admin', 'testNotSent')} ${error.message}'.trim(),
        );
      }
    } finally {
      transport.close();
    }
  }

  Future<void> _configure(BuildContext context) async {
    const primary = 'msg91';
    const fallback = 'twilio';
    const fallbackEnabled = false;
    final country = TextEditingController(text: settings.defaultCountryCode);
    final msg91Sms = TextEditingController(text: settings.msg91SmsTemplateId);
    final msg91WaTemplate = TextEditingController(
      text: settings.msg91WhatsappTemplateName,
    );
    final msg91WaNamespace = TextEditingController(
      text: settings.msg91WhatsappNamespace,
    );
    final msg91WaNumber = TextEditingController(
      text: settings.msg91WhatsappIntegratedNumber,
    );
    final msg91WaLanguage = TextEditingController(
      text: settings.msg91WhatsappLanguage,
    );
    final channels = Map<String, bool>.of(settings.channels);
    final msg91EmailTemplate = TextEditingController(
      text: settings.msg91EmailTemplateId,
    );
    final msg91EmailDomain = TextEditingController(
      text: settings.msg91EmailDomain,
    );
    final msg91EmailFrom = TextEditingController(text: settings.msg91EmailFrom);
    final msg91EmailName = TextEditingController(
      text: settings.msg91EmailFromName,
    );
    final twilioService = TextEditingController(
      text: settings.twilioMessagingServiceSid,
    );
    final twilioSmsFrom = TextEditingController(text: settings.twilioSmsFrom);
    final twilioSmsContent = TextEditingController(
      text: settings.twilioSmsContentSid,
    );
    final twilioWaFrom = TextEditingController(
      text: settings.twilioWhatsappFrom,
    );
    final twilioWaContent = TextEditingController(
      text: settings.twilioWhatsappContentSid,
    );
    final sendGridFrom = TextEditingController(
      text: settings.sendGridFromEmail,
    );
    final sendGridName = TextEditingController(text: settings.sendGridFromName);
    final sendGridTemplate = TextEditingController(
      text: settings.sendGridTemplateId,
    );
    final callbackUrl = TextEditingController(
      text: settings.twilioStatusCallbackUrl,
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(context.tr('admin', 'globalNotificationProviders')),
          content: SizedBox(
            width: 720,
            height: MediaQuery.sizeOf(context).height * .72,
            child: ListView(
              children: [
                Text(context.tr('admin', 'configureMsg91SenderAndTemplate')),
                const SizedBox(height: AppSpacing.md),
                Text(context.tr('admin', 'msg91HandlesClinicMessagesFirebase')),
                _field(country, context.tr('admin', 'defaultPhoneCountryCode')),
                const SizedBox(height: AppSpacing.md),
                Text(
                  context.tr('admin', 'notificationChannels'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(context.tr('admin', 'notificationChannelsHint')),
                for (final c in const ['email', 'sms', 'whatsapp', 'push'])
                  SwitchListTile(
                    key: ValueKey('global-channel-$c'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.tr('admin', 'channel_$c')),
                    value: channels[c] != false,
                    onChanged: (v) => setState(() => channels[c] = v),
                  ),
                const SizedBox(height: AppSpacing.md),
                _providerFields(
                  context,
                  title: context.tr('admin', 'msg91Identifiers'),
                  children: [
                    _field(msg91Sms, context.tr('admin', 'smsFlowTemplateId')),
                    _field(
                      msg91WaTemplate,
                      context.tr('admin', 'whatsappTemplateName'),
                    ),
                    _field(
                      msg91WaNamespace,
                      context.tr('admin', 'whatsappNamespace'),
                    ),
                    _field(
                      msg91WaNumber,
                      context.tr('admin', 'whatsappIntegratedNumber'),
                    ),
                    _field(
                      msg91WaLanguage,
                      context.tr('admin', 'whatsappTemplateLanguage'),
                    ),
                    _field(
                      msg91EmailTemplate,
                      context.tr('admin', 'emailTemplateId'),
                    ),
                    _field(
                      msg91EmailDomain,
                      context.tr('admin', 'verifiedEmailDomain'),
                    ),
                    _field(
                      msg91EmailFrom,
                      context.tr('admin', 'emailSenderAddress'),
                    ),
                    _field(
                      msg91EmailName,
                      context.tr('admin', 'emailSenderName'),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(context.tr('admin', 'cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(context.tr('admin', 'applyToAllClinics')),
            ),
          ],
        ),
      ),
    );
    if (saved == true && context.mounted) {
      await context.read<FirebaseFireStore>().savePlatformNotificationSettings(
        PlatformNotificationSettings(
          primaryProvider: primary,
          fallbackProvider: fallback,
          fallbackEnabled: fallbackEnabled,
          defaultCountryCode: country.text,
          msg91SmsTemplateId: msg91Sms.text,
          msg91WhatsappTemplateName: msg91WaTemplate.text,
          msg91WhatsappNamespace: msg91WaNamespace.text,
          msg91WhatsappIntegratedNumber: msg91WaNumber.text,
          msg91WhatsappLanguage: msg91WaLanguage.text,
          channels: channels,
          msg91EmailTemplateId: msg91EmailTemplate.text,
          msg91EmailDomain: msg91EmailDomain.text,
          msg91EmailFrom: msg91EmailFrom.text,
          msg91EmailFromName: msg91EmailName.text,
          twilioMessagingServiceSid: twilioService.text,
          twilioSmsFrom: twilioSmsFrom.text,
          twilioSmsContentSid: twilioSmsContent.text,
          twilioWhatsappFrom: twilioWaFrom.text,
          twilioWhatsappContentSid: twilioWaContent.text,
          sendGridFromEmail: sendGridFrom.text,
          sendGridFromName: sendGridName.text,
          sendGridTemplateId: sendGridTemplate.text,
          twilioStatusCallbackUrl: callbackUrl.text,
        ),
      );
      if (context.mounted) {
        _notice(
          context,
          context.tr('admin', 'globalNotificationSettingsUpdated'),
        );
      }
    }
    for (final controller in [
      country,
      msg91Sms,
      msg91WaTemplate,
      msg91WaNamespace,
      msg91WaNumber,
      msg91WaLanguage,
      msg91EmailTemplate,
      msg91EmailDomain,
      msg91EmailFrom,
      msg91EmailName,
      twilioService,
      twilioSmsFrom,
      twilioSmsContent,
      twilioWaFrom,
      twilioWaContent,
      sendGridFrom,
      sendGridName,
      sendGridTemplate,
      callbackUrl,
    ]) {
      controller.dispose();
    }
  }

  Widget _providerFields(
    BuildContext context, {
    required String title,
    required List<Widget> children,
  }) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    initiallyExpanded: true,
    title: AppHeading(
      level: 2,
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    ),
    children: children
        .map(
          (child) => Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: child,
          ),
        )
        .toList(),
  );
}

/// Records of every clinic by module. Showing them is logged first.
class PlatformDataScreen extends StatefulWidget {
  const PlatformDataScreen({super.key, required this.console});
  final OwnerConsole console;

  @override
  State<PlatformDataScreen> createState() => _PlatformDataScreenState();
}

class _PlatformDataScreenState extends State<PlatformDataScreen> {
  bool _open = false, _busy = false;

  Future<void> _show() async {
    setState(() => _busy = true);
    try {
      await widget.console.repository.run('openAllData');
      if (mounted) setState(() => _open = true);
    } catch (error) {
      if (mounted) _notice(context, ownerError(context, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppPage(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPageHeading(
          title: context.tr('console', 'dataTitle'),
          introduction: context.tr('console', 'dataIntro'),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (!_open)
          AppSection(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton(
                key: const Key('owner-show-data'),
                onPressed: _busy ? null : _show,
                child: Text(context.tr('console', 'dataShow')),
              ),
            ),
          )
        else
          StreamBuilder<List<ClinicProfile>>(
            stream: context.read<FirebaseFireStore>().streamAllClinics(),
            builder: (context, snapshot) => snapshot.hasData
                ? _PlatformDataExplorer(clinics: snapshot.data!)
                : snapshot.hasError
                ? Text(ownerError(context, snapshot.error!))
                : const Center(child: AppSpinner()),
          ),
      ],
    ),
  );
}

class PatientPortalScreen extends StatelessWidget {
  const PatientPortalScreen({super.key, this.onBook});

  /// Opens the appointment booking screen.
  final VoidCallback? onBook;

  @override
  Widget build(BuildContext context) {
    final service = context.read<FirebaseFireStore>();
    final userId = ClinicAuth.instance.currentUser?.uid ?? '';
    final session = context.watch<SessionController>();
    return AppPage(
      child: StreamBuilder<List<ClinicProfile>>(
        stream: service.streamPublicClinics(),
        builder: (context, clinicSnapshot) {
          final clinics = clinicSnapshot.data ?? const <ClinicProfile>[];
          final chosen = session.activeClinicId.isNotEmpty;
          final clinicNames = {
            for (final clinic in clinics) clinic.id: clinic.name,
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PortalHeader(
                name: session.displayName,
                onBook: chosen ? onBook : null,
              ),
              if (!chosen) ...[
                const SizedBox(height: AppSpacing.lg),
                AppSection(
                  title: context.tr(
                    'admin',
                    chosen ? 'yourClinic' : 'chooseYourClinic',
                  ),
                  child: SizedBox(
                    height: clinics.isEmpty ? 80 : 210,
                    child: clinics.isEmpty
                        ? Center(
                            child: Text(
                              context.tr('admin', 'noClinicsAreAvailable'),
                            ),
                          )
                        : ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: clinics.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: AppSpacing.sm),
                            itemBuilder: (context, index) {
                              final clinic = clinics[index];
                              final open = clinic.isOpenAt(DateTime.now());
                              final selected =
                                  clinic.id == session.activeClinicId;
                              return SizedBox(
                                width: 260,
                                child: Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(
                                      AppSpacing.md,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          clinic.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.titleMedium,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          open
                                              ? context.tr('admin', 'openNow')
                                              : context.tr(
                                                  'admin',
                                                  'closedNow',
                                                ),
                                          style: TextStyle(
                                            color: open
                                                ? AppColors.primary
                                                : Theme.of(
                                                    context,
                                                  ).colorScheme.error,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '${clinic.openingTime}–${clinic.closingTime}',
                                        ),
                                        const Spacer(),
                                        FilledButton.tonal(
                                          onPressed: selected
                                              ? null
                                              : () =>
                                                    service.selectPatientClinic(
                                                      clinic.id,
                                                    ),
                                          child: Text(
                                            selected
                                                ? context.tr(
                                                    'admin',
                                                    'selectedClinic',
                                                  )
                                                : context.tr(
                                                    'admin',
                                                    'chooseClinic',
                                                  ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              StreamBuilder<List<AppointmentModel>>(
                stream: service.streamAppointmentsForUser(userId),
                builder: (context, snapshot) {
                  final visits = snapshot.data ?? const <AppointmentModel>[];
                  return AppSection(
                    title: context.tr('admin', 'yourVisits'),
                    child: snapshot.hasError
                        ? Text(context.tr('portal', 'loadError'))
                        : !snapshot.hasData
                        ? const AppLoadingBar()
                        : visits.isEmpty
                        ? Text(context.tr('admin', 'noClinicVisitsYet'))
                        : Column(
                            children: visits
                                .take(8)
                                .map(
                                  (visit) => ListTile(
                                    dense: true,
                                    leading: const Icon(
                                      Icons.event_note_outlined,
                                    ),
                                    title: Text(
                                      clinicNames[visit.clinicId] ??
                                          visit.patientName,
                                    ),
                                    subtitle: Text(
                                      '${DateFormat.yMMMd().add_jm().format(visit.scheduledAt)} · ${RevampLabels.of(context).appointmentStatus(visit.status)}',
                                    ),
                                    trailing: PortalVisitChangeButton(
                                      visit: visit,
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                  );
                },
              ),
              if (chosen) ...[
                const SizedBox(height: AppSpacing.lg),
                StreamBuilder<List<PrescriptionModel>>(
                  stream: service.streamPatientPrescriptions(userId),
                  builder: (context, records) =>
                      StreamBuilder<List<AppointmentModel>>(
                        stream: service.streamAppointmentsForUser(userId),
                        builder: (context, visits) {
                          final shared =
                              [...records.data ?? const <PrescriptionModel>[]]
                                ..sort(
                                  (a, b) => b.visitTimestamp.compareTo(
                                    a.visitTimestamp,
                                  ),
                                );
                          final now = DateTime.now();
                          final upcoming =
                              (visits.data ?? const <AppointmentModel>[])
                                  .where(
                                    (v) =>
                                        v.scheduledAt.isAfter(now) &&
                                        !{
                                          'cancelled',
                                          'no_show',
                                          'completed',
                                        }.contains(v.status),
                                  )
                                  .toList()
                                ..sort(
                                  (a, b) =>
                                      a.scheduledAt.compareTo(b.scheduledAt),
                                );
                          // An empty chart says nothing to a new patient.
                          if (shared.isEmpty) {
                            return AppSection(
                              title: context.tr('portal', 'recordsTitle'),
                              child: Text(
                                context.tr('portal', 'recordsAfterVisit'),
                              ),
                            );
                          }
                          return ClinicalRecordOverview(
                            patient: shared.first.patient,
                            visits: shared,
                            upcoming: upcoming.firstOrNull,
                          );
                        },
                      ),
                ),
              ],
              if (chosen && clinics.length > 1) ...[
                const SizedBox(height: AppSpacing.lg),
                AppSection(
                  title: context.tr(
                    'admin',
                    chosen ? 'yourClinic' : 'chooseYourClinic',
                  ),
                  child: SizedBox(
                    height: clinics.isEmpty ? 80 : 210,
                    child: clinics.isEmpty
                        ? Center(
                            child: Text(
                              context.tr('admin', 'noClinicsAreAvailable'),
                            ),
                          )
                        : ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: clinics.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: AppSpacing.sm),
                            itemBuilder: (context, index) {
                              final clinic = clinics[index];
                              final open = clinic.isOpenAt(DateTime.now());
                              final selected =
                                  clinic.id == session.activeClinicId;
                              return SizedBox(
                                width: 260,
                                child: Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(
                                      AppSpacing.md,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          clinic.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.titleMedium,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          open
                                              ? context.tr('admin', 'openNow')
                                              : context.tr(
                                                  'admin',
                                                  'closedNow',
                                                ),
                                          style: TextStyle(
                                            color: open
                                                ? AppColors.primary
                                                : Theme.of(
                                                    context,
                                                  ).colorScheme.error,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '${clinic.openingTime}–${clinic.closingTime}',
                                        ),
                                        const Spacer(),
                                        FilledButton.tonal(
                                          onPressed: selected
                                              ? null
                                              : () =>
                                                    service.selectPatientClinic(
                                                      clinic.id,
                                                    ),
                                          child: Text(
                                            selected
                                                ? context.tr(
                                                    'admin',
                                                    'selectedClinic',
                                                  )
                                                : context.tr(
                                                    'admin',
                                                    'chooseClinic',
                                                  ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ),
              ],
              // Messages, bills, profile and records have their own pages
              // once a clinic is chosen; before that, released copies
              // stay reachable here.
              if (session.activeClinicId.isEmpty) ...[
                const SizedBox(height: AppSpacing.lg),
                PatientClinicalCopies(key: ValueKey(userId), userId: userId),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Figma "Patient portal · Home" header.
class _PortalHeader extends StatelessWidget {
  const _PortalHeader({required this.name, this.onBook});
  final String name;
  final VoidCallback? onBook;
  @override
  Widget build(BuildContext context) {
    final initials = name
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p.characters.first.toUpperCase())
        .join();
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 16,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 60,
              height: 60,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: AppColors.soft,
                shape: BoxShape.circle,
              ),
              child: Text(
                initials.isEmpty ? '?' : initials,
                style: const TextStyle(
                  color: AppColors.primary,
                  fontSize: AppFontSize.section,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Flexible(
              child: Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AppHeading(
                    level: 1,
                    child: Text(
                      name.isEmpty ? context.tr('admin', 'myCare') : name,
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: AppFontSize.headline,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  AppStatusPill(
                    context.tr('admin', 'myCare'),
                    tone: AppStatusTone.positive,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (onBook != null)
          FilledButton.icon(
            onPressed: onBook,
            icon: const Icon(Icons.add, size: 16),
            label: Text(AppLocalizations.of(context)!.bookAppointment),
          ),
      ],
    );
  }
}

class _PlatformDataExplorer extends StatefulWidget {
  const _PlatformDataExplorer({required this.clinics});

  final List<ClinicProfile> clinics;

  @override
  State<_PlatformDataExplorer> createState() => _PlatformDataExplorerState();
}

class _PlatformDataExplorerState extends State<_PlatformDataExplorer> {
  ClinicModule _module = ClinicModule.patients;
  String _query = '';
  bool _deleting = false;

  static final _dataModules = ClinicModule.values
      .where(
        (module) =>
            module != ClinicModule.reports &&
            module != ClinicModule.dataExchange,
      )
      .toList();

  @override
  Widget build(BuildContext context) {
    final clinicNames = {
      for (final clinic in widget.clinics) clinic.id: clinic.name,
    };
    return AppSection(
      title: context.tr('admin', 'allClinicModuleData'),
      trailing: TextButton.icon(
        onPressed: _deleting ? null : () => _deleteAll(context),
        icon: const Icon(Icons.delete_sweep_outlined),
        label: Text(context.tr('admin', 'deleteModuleDataAcrossClinics')),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<ClinicModule>(
                  initialValue: _module,
                  decoration: InputDecoration(
                    labelText: context.tr('admin', 'module'),
                  ),
                  items: _dataModules
                      .map(
                        (module) => DropdownMenuItem(
                          value: module,
                          child: Text(module.displayName),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() {
                    _module = value ?? _module;
                    _query = '';
                  }),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: TextFormField(
                  decoration: InputDecoration(
                    labelText: context.tr('admin', 'searchRecords'),
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) => setState(() => _query = value),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          StreamBuilder<List<PlatformModuleRecord>>(
            stream: context.read<FirebaseFireStore>().streamAllModuleRecords(
              _module,
            ),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text('Unable to load records: ${snapshot.error}');
              }
              if (!snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: AppSpinner(),
                );
              }
              final query = _query.trim().toLowerCase();
              // Records of a deleted clinic stay stored while it can be
              // restored, but they are no longer that clinic's live data.
              final live = snapshot.data!
                  .where((r) => clinicNames.containsKey(r.clinicId))
                  .toList();
              final hidden = snapshot.data!.length - live.length;
              final records = live.where((record) {
                if (query.isEmpty) return true;
                return [
                  clinicNames[record.clinicId] ?? record.clinicId,
                  record.id,
                  ...record.data.values.map((value) => '$value'),
                ].join(' ').toLowerCase().contains(query);
              }).toList();
              final note = hidden == 0
                  ? null
                  : Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Text(
                        context
                            .tr('console', 'dataHidden')
                            .replaceAll('{n}', '$hidden'),
                      ),
                    );
              if (records.isEmpty) {
                return Column(
                  children: [
                    ?note,
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Text(context.tr('admin', 'noMatchingRecords')),
                    ),
                  ],
                );
              }
              final list = SizedBox(
                height: 420,
                child: ListView.separated(
                  itemCount: records.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final record = records[index];
                    return ListTile(
                      dense: true,
                      visualDensity: VisualDensity.compact,
                      leading: CircleAvatar(
                        child: Icon(_moduleIcon(_module), size: 18),
                      ),
                      title: Text(_recordTitle(record.data)),
                      subtitle: Text(
                        '${clinicNames[record.clinicId] ?? record.clinicId} • ${_recordSummary(record.data)}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        tooltip: context.tr('admin', 'deleteRecord'),
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _deleteRecord(context, record),
                      ),
                    );
                  },
                ),
              );
              return note == null ? list : Column(children: [note, list]);
            },
          ),
        ],
      ),
    );
  }

  String _recordTitle(Map<String, dynamic> data) {
    // Patients keep their name in parts, on the record itself.
    final patient = data['patient'] ?? data;
    final embeddedName = patient is Map
        ? [patient['first_name'], patient['middle_name'], patient['last_name']]
              .where((value) => value?.toString().trim().isNotEmpty == true)
              .join(' ')
        : '';
    for (final key in ['patient_name', 'name', 'title', 'description']) {
      final value = data[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return embeddedName.isEmpty ? context.tr('admin', 'record') : embeddedName;
  }

  String _recordSummary(Map<String, dynamic> data) {
    final values = <String>[];
    for (final key in ['status', 'reason', 'category', 'amount', 'phone']) {
      final value = data[key];
      if (value != null && '$value'.trim().isNotEmpty) values.add('$value');
    }
    final medicines = data['medicines'];
    if (medicines is Iterable) {
      values.addAll(
        medicines
            .whereType<Map>()
            .map((item) => item['name']?.toString() ?? '')
            .where((name) => name.isNotEmpty)
            .take(2),
      );
    }
    return values.isEmpty
        ? context.tr('admin', 'storedModuleRecord')
        : values.take(3).join(' • ');
  }

  Future<void> _deleteRecord(
    BuildContext context,
    PlatformModuleRecord record,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('admin', 'deleteRecord2')),
        content: Text(
          'Permanently delete this ${_module.displayName} record from its clinic?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('admin', 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('admin', 'delete')),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await context.read<FirebaseFireStore>().deletePlatformModuleRecord(
        _module,
        record,
      );
    }
  }

  Future<void> _deleteAll(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete all ${_module.displayName} data?'),
        content: Text(context.tr('admin', 'thisPermanentlyDeletesThisModule')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('admin', 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('admin', 'deleteAll')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    setState(() => _deleting = true);
    try {
      final count = await context.read<FirebaseFireStore>().deleteModuleData(
        _module,
        onlyClinics: {for (final clinic in widget.clinics) clinic.id},
      );
      if (context.mounted) {
        _notice(
          context,
          context
              .tr('admin', 'deletedModuleRecords')
              .replaceAll('{count}', '$count'),
        );
      }
    } on StoreException catch (error) {
      if (context.mounted) {
        _notice(
          context,
          error.code == 'permission-denied'
              ? context.tr('admin', 'deletionWasDeniedSignOut')
              : context.tr('admin', 'deletionCouldNotFinishCheck'),
        );
      }
    } catch (_) {
      if (context.mounted) {
        _notice(context, context.tr('admin', 'deletionCouldNotFinishRefresh'));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }
}

IconData _moduleIcon(ClinicModule module) => switch (module) {
  ClinicModule.patients => Icons.people_alt_outlined,
  ClinicModule.reception => Icons.how_to_reg_outlined,
  ClinicModule.appointments => Icons.calendar_month_outlined,
  ClinicModule.clinical => Icons.medical_information_outlined,
  ClinicModule.pharmacy => Icons.local_pharmacy_outlined,
  ClinicModule.vaccination => Icons.vaccines_outlined,
  ClinicModule.reminders => Icons.notifications_active_outlined,
  ClinicModule.billing => Icons.receipt_long_outlined,
  ClinicModule.expenses => Icons.account_balance_wallet_outlined,
  ClinicModule.reports => Icons.query_stats_outlined,
  ClinicModule.dataExchange => Icons.import_export_outlined,
  ClinicModule.laboratory => Icons.science_outlined,
};

class ReceptionScreen extends StatelessWidget {
  const ReceptionScreen({
    super.key,
    this.onStartPrescription,
    this.onPatientEntry,
    this.onAppointments,
  });
  final ValueChanged<PatientEntryResult>? onPatientEntry;
  final VoidCallback? onAppointments;

  final void Function(PatientModel, AppointmentModel)? onStartPrescription;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final canRegister =
        session.can(AppFeature.patients) && session.can(AppFeature.reception);
    return StreamBuilder<ClinicProfile>(
      stream: context.read<FirebaseFireStore>().streamActiveClinic(),
      builder: (context, clinic) {
        if (!clinic.hasData) {
          return Center(
            child: clinic.hasError
                ? Text(RevampLabels.of(context).text('loadError'))
                : const AppSpinner(),
          );
        }
        if (clinic.data!.id != session.activeClinicId) {
          return const SizedBox.shrink();
        }
        return StreamBuilder<List<AppointmentModel>>(
          stream: context.read<FirebaseFireStore>().streamAppointments(),
          builder: (context, snapshot) => QueueWorkspace(
            clinic: clinic.data!,
            onAppointments: onAppointments,
            onTokenScreen: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => TokenDisplayScreen(
                  clinic: clinic.data!,
                  appointments: context
                      .read<FirebaseFireStore>()
                      .streamAppointments(),
                ),
              ),
            ),
            onCallToken: (item) =>
                context.read<FirebaseFireStore>().callAppointmentToken(item.id),
            onReviewedArrival: (item) => _handleQueueAction(
              context,
              item,
              'confirmed',
              arrivalReviewed: true,
            ),
            items: snapshot.data ?? const [],
            loading: !snapshot.hasData && !snapshot.hasError,
            hasError: snapshot.hasError,
            onRegister: canRegister ? () => _registerWalkIn(context) : null,
            canPrescribe: onStartPrescription != null,
            onAction: (item, action) =>
                _handleQueueAction(context, item, action),
          ),
        );
      },
    );
  }

  Future<void> _handleQueueAction(
    BuildContext context,
    AppointmentModel appointment,
    String action, {
    bool arrivalReviewed = false,
  }) async {
    final service = context.read<FirebaseFireStore>();
    final actorId = ClinicAuth.instance.currentUser?.uid;
    final clinicId = context.read<SessionController>().activeClinicId;
    if (action == 'no_show') {
      final reason = await reviewNoShow(
        context,
        appointment: appointment,
        changes: context.read<SessionController>(),
        authorized: () =>
            ClinicAuth.instance.currentUser?.uid == actorId &&
            service.activeClinicId == clinicId,
      );
      if (reason == null ||
          !context.mounted ||
          ClinicAuth.instance.currentUser?.uid != actorId ||
          service.activeClinicId != clinicId) {
        return;
      }
      await service.recordAppointmentNoShow(appointment.id, reason);
      return;
    }
    if (action == 'complete') {
      final clinic = await service.streamActiveClinic().first;
      if (!context.mounted || clinic.id != clinicId) return;
      await completeBooking(context, appointment, clinic);
      return;
    }
    if (action != 'prescribe') {
      if (action == 'confirmed') {
        if ((!arrivalReviewed &&
                !await reviewArrival(
                  context,
                  appointment,
                  changes: context.read<SessionController>(),
                  authorized: () =>
                      ClinicAuth.instance.currentUser?.uid == actorId &&
                      service.activeClinicId == clinicId,
                )) ||
            !context.mounted) {
          return;
        }
        final clinic = await service.streamActiveClinic().first;
        if (!context.mounted ||
            ClinicAuth.instance.currentUser?.uid != actorId ||
            clinic.id != clinicId ||
            context.read<SessionController>().activeClinicId != clinic.id) {
          return;
        }
        if (clinic.operationalV2) {
          final repository = FirebaseOperationalRepository(clinic.id);
          try {
            await repository.command({
              'kind': 'checkIn',
              'operationId': repository.newOperationId(),
              'doctorId': appointment.practitionerId,
              'appointmentId': appointment.id,
              'start': appointment.scheduledAt.toUtc().toIso8601String(),
              'identityChecked': true,
              'arrivalConsent': true,
            });
          } finally {
            repository.close();
          }
          return;
        }
        await service.recordAppointmentArrival(appointment.id);
        return;
      }
      if (action == 'cancelled' &&
          !await confirmCancelVisit(context, appointment.patientName)) {
        return;
      }
      await service.updateAppointmentStatus(appointment.id, action);
      return;
    }
    final patient =
        appointment.patient ?? await service.getPatient(appointment.patientId);
    if (patient == null || !context.mounted) {
      if (context.mounted) {
        _notice(context, context.tr('admin', 'patientProfileIsMissingFor'));
      }
      return;
    }
    onStartPrescription?.call(patient, appointment);
  }

  Future<void> _registerWalkIn(BuildContext context) async {
    final result = await showPatientRegistration(
      context,
      mode: PatientEntryMode.walkIn,
    );
    if (result == null || !context.mounted) return;
    if (onPatientEntry != null) {
      onPatientEntry!(result);
    } else if (result.action == PatientEntryAction.openRecord) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => PatientWorkspace(patient: result.patient),
        ),
      );
    }
  }
}

class BillingScreen extends StatelessWidget {
  const BillingScreen({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder<List<ClinicInvoice>>(
    stream: context.read<FirebaseFireStore>().streamInvoices(),
    builder: (context, snapshot) {
      final frontDesk = context.watch<SessionController>().billsTodayOnly;
      final today = DateTime.now();
      final invoices = (snapshot.data ?? const <ClinicInvoice>[])
          .where(
            (invoice) =>
                !frontDesk ||
                (invoice.issuedAt.year == today.year &&
                    invoice.issuedAt.month == today.month &&
                    invoice.issuedAt.day == today.day),
          )
          .toList();
      final billed = invoices.fold<double>(
        0,
        (total, item) => total + item.billed,
      );
      final collected = invoices.fold<double>(
        0,
        (total, item) => total + item.amountPaid,
      );
      return AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppPageHeading(
              title: context.tr('admin', 'billingPayments'),
              introduction: context.tr('admin', 'splitDoctorClinicPharmacyAnd'),
              actions: [
                FilledButton.icon(
                  onPressed: () => showNewInvoiceDialog(context),
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(context.tr('admin', 'newInvoice')),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            if (_reviewsBilling(context))
              BillingRequestsSection(
                key: ValueKey(context.read<SessionController>().activeClinicId),
                clinicId: context.read<SessionController>().activeClinicId,
              ),
            if (!frontDesk) ...[
              ResponsiveGrid(
                children: [
                  AppMetricCard(
                    label: context.tr('admin', 'billed'),
                    value: _money(context, billed),
                  ),
                  AppMetricCard(
                    label: context.tr('admin', 'collected'),
                    value: _money(context, collected),
                  ),
                  AppMetricCard(
                    label: context.tr('admin', 'outstanding'),
                    value: _money(
                      context,
                      invoices.fold(0, (total, item) => total + item.balance),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
            ],
            AppSection(
              title: context.tr('admin', 'billingPayments'),
              child: invoices.isEmpty
                  ? Text(context.tr('admin', 'noInvoicesFound'))
                  : _InvoiceTable(invoices: invoices, money: _money),
            ),
          ],
        ),
      );
    },
  );

  /// Billing reviews go to clinic administrators and accounts staff.
  static bool _reviewsBilling(BuildContext context) {
    final session = context.read<SessionController>();
    return !session.isAllClinics &&
        session.activeClinicId.isNotEmpty &&
        session.roles.any(
          (r) => const {
            AppRole.platformOwner,
            AppRole.clinicAdmin,
            AppRole.branchManager,
            AppRole.accountant,
          }.contains(r),
        );
  }
}

/// Figma encounter-billing table: patient, date, totals and status.
class _InvoiceTable extends StatelessWidget {
  const _InvoiceTable({required this.invoices, required this.money});
  final List<ClinicInvoice> invoices;
  final String Function(BuildContext, double) money;

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(
      color: AppColors.inkMuted,
      fontSize: AppFontSize.micro,
      fontWeight: FontWeight.w500,
    );
    const cell = TextStyle(color: AppColors.ink, fontSize: AppFontSize.label);
    AppStatusPill pill(ClinicInvoice i) => AppStatusPill(
      switch (i.status) {
        InvoiceStatus.paid => context.tr('admin', 'paid'),
        InvoiceStatus.partiallyPaid => context.tr('admin', 'partiallyPaid'),
        InvoiceStatus.cancelled => context.tr('payments', 'billCancelled'),
        _ => context.tr('admin', 'unpaid'),
      },
      tone: switch (i.status) {
        InvoiceStatus.paid => AppStatusTone.positive,
        InvoiceStatus.partiallyPaid => AppStatusTone.warning,
        InvoiceStatus.cancelled => AppStatusTone.neutral,
        _ => AppStatusTone.danger,
      },
    );
    void openBill(ClinicInvoice invoice) => showBill(
      context,
      clinicId: context.read<SessionController>().activeClinicId,
      invoice: invoice,
    );
    Widget bill(ClinicInvoice invoice) => TextButton.icon(
      icon: const Icon(Icons.print_outlined, size: 16),
      label: Text(context.tr('payments', 'printBill')),
      onPressed: () => openBill(invoice),
    );
    void recordPayment(ClinicInvoice invoice, {String method = 'cash'}) =>
        showRecordPaymentDialog(
          context,
          invoice: invoice,
          recordedBy: context.read<SessionController>().professionalName,
          save: context.read<FirebaseFireStore>().saveInvoice,
          onPrint: openBill,
          method: method,
        );
    Widget? record(ClinicInvoice invoice) =>
        invoice.balance >= 1 && invoice.id.isNotEmpty
        ? TextButton.icon(
            icon: const Icon(Icons.payments_outlined, size: 16),
            label: Text(context.tr('payments', 'recordPayment')),
            onPressed: () => recordPayment(invoice),
          )
        : null;
    Widget? collect(ClinicInvoice invoice) =>
        invoice.balance >= 1 && invoice.id.isNotEmpty
        ? TextButton.icon(
            icon: const Icon(Icons.qr_code_2, size: 16),
            label: Text(context.tr('payments', 'collectOnline')),
            onPressed: () => showCollectSheet(
              context,
              clinicId: context.read<SessionController>().activeClinicId,
              invoice: invoice,
              onRecord: () => recordPayment(invoice, method: 'upi'),
            ),
          )
        : null;
    final session = context.watch<SessionController>();
    final mayCancel =
        !session.isAllClinics && session.roles.any(cancelBillRoles.contains);
    Widget? cancel(ClinicInvoice invoice) =>
        mayCancel &&
            !invoice.isCancelled &&
            invoice.amountPaid == 0 &&
            invoice.id.isNotEmpty
        ? TextButton.icon(
            icon: const Icon(Icons.block, size: 16),
            label: Text(context.tr('payments', 'cancelBill')),
            onPressed: () => showCancelBillDialog(
              context,
              invoice: invoice,
              repository: PaymentsRepository(session.activeClinicId),
            ),
          )
        : null;
    Widget? cancelReason(ClinicInvoice invoice) =>
        invoice.isCancelled && invoice.cancelReason.isNotEmpty
        ? Text(
            '${context.tr('payments', 'cancelBillReason')}: '
            '${invoice.cancelReason}',
            style: head,
          )
        : null;
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 700) {
          return Column(
            children: [
              for (final invoice in invoices)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: AppColors.line)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              invoice.patientName,
                              style: cell.copyWith(fontWeight: FontWeight.w500),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${DateFormat.yMMMd().format(invoice.issuedAt)} · ${money(context, invoice.total)}',
                              style: head,
                            ),
                            ?collect(invoice),
                            ?cancelReason(invoice),
                            ?record(invoice),
                            bill(invoice),
                            ?cancel(invoice),
                          ],
                        ),
                      ),
                      pill(invoice),
                    ],
                  ),
                ),
            ],
          );
        }
        Widget row(List<Widget> cells, {Color? color}) => Container(
          color: color,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Expanded(flex: 3, child: cells[0]),
              Expanded(flex: 2, child: cells[1]),
              Expanded(flex: 2, child: cells[2]),
              Expanded(flex: 2, child: cells[3]),
              Expanded(flex: 2, child: cells[4]),
              Expanded(flex: 3, child: cells[5]),
            ],
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row([
              Text(
                context.tr('admin', 'patientName').toUpperCase(),
                style: head,
              ),
              Text(context.tr('admin', 'date').toUpperCase(), style: head),
              Text(context.tr('admin', 'billed').toUpperCase(), style: head),
              Text(context.tr('admin', 'collected').toUpperCase(), style: head),
              Text(
                context.tr('admin', 'outstanding').toUpperCase(),
                style: head,
              ),
              const SizedBox.shrink(),
            ], color: AppColors.canvas),
            for (final invoice in invoices)
              DecoratedBox(
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: AppColors.line)),
                ),
                child: row([
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        invoice.patientName,
                        style: cell.copyWith(fontWeight: FontWeight.w500),
                      ),
                      ?cancelReason(invoice),
                    ],
                  ),
                  Text(
                    DateFormat.yMMMd().format(invoice.issuedAt),
                    style: cell,
                  ),
                  Text(money(context, invoice.total), style: cell),
                  Text(money(context, invoice.amountPaid), style: cell),
                  Text(money(context, invoice.balance), style: cell),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      pill(invoice),
                      ?collect(invoice),
                      ?record(invoice),
                      bill(invoice),
                      ?cancel(invoice),
                    ],
                  ),
                ]),
              ),
          ],
        );
      },
    );
  }
}

class VaccinationScreen extends StatelessWidget {
  const VaccinationScreen({super.key, this.patient});
  final PatientModel? patient;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<VaccinationRecord>>(
    stream: context.read<FirebaseFireStore>().streamVaccinations(),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return AppPage(
          child: AppSection(
            child: Text(RevampLabels.of(context).text('loadError')),
          ),
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: AppSpinner());
      }
      final records = snapshot.data!
          .where((record) => patient == null || record.patientId == patient!.id)
          .toList();
      return AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _heading(
              context,
              context.tr('admin', 'vaccination'),
              context.tr('admin', 'recordDosesBatchesVaccinatorsAnd'),
            ),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                FilledButton.icon(
                  onPressed: () => _schedule(context, snapshot.data!),
                  icon: const Icon(Icons.checklist_outlined),
                  label: Text(context.tr('vaccineSchedule', 'open')),
                ),
                OutlinedButton.icon(
                  onPressed: () => _dialog(context),
                  icon: const Icon(Icons.vaccines_outlined),
                  label: Text(context.tr('admin', 'recordDose')),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            if (records.isEmpty)
              AppSection(
                child: Text(context.tr('admin', 'noVaccinationRecordsFound')),
              )
            else
              ...records.map(
                (record) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.vaccines_outlined),
                      ),
                      title: Text('${record.patientName} — ${record.vaccine}'),
                      subtitle: _CorrectedText(
                        corrections: record.corrections,
                        labels: {
                          'vaccine': context.tr('admin', 'vaccine'),
                          'dose_number': context.tr('admin', 'doseNumber'),
                          'batch_number': context.tr('admin', 'batchNumber'),
                          'manufacturer': context.tr('admin', 'manufacturer'),
                          'vaccinator': context.tr('admin', 'vaccinator'),
                          'administered_at': context.tr('admin', 'givenOn'),
                          'next_dose_at': context.tr('admin', 'nextDose'),
                        },
                        '${context.tr('admin', 'doseNumber')} ${record.doseNumber} • ${context.tr('admin', 'batchNumber')} ${record.batchNumber.isEmpty ? '—' : record.batchNumber} • ${DateFormat.yMMMd().format(record.administeredAt)}'
                        '${record.vaccinator.isEmpty ? '' : ' • ${record.vaccinator}'}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (record.nextDoseAt != null)
                            Text(
                              '${context.tr('admin', 'nextDose')}\n${DateFormat.yMMMd().format(record.nextDoseAt!)}',
                              textAlign: TextAlign.end,
                            ),
                          IconButton(
                            tooltip: context.tr('correct', 'correct'),
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => _dialog(context, record),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );

  /// Chooses from India's schedule, then records the doses or writes a
  /// referral letter for them.
  Future<void> _schedule(
    BuildContext context,
    List<VaccinationRecord> records,
  ) async {
    final service = context.read<FirebaseFireStore>();
    final session = context.read<SessionController>();
    final clinic = service.activeClinicId;
    final choice = await showVaccineSchedule(
      context,
      patient: patient,
      patients: patient == null ? service.streamPatients() : null,
      records: records,
      canRefer: session.can(AppFeature.createPrescription),
      vaccinator:
          session.roles.contains(AppRole.vaccinator) ||
              session.roles.contains(AppRole.doctor)
          ? session.displayName
          : '',
    );
    if (choice == null || !context.mounted) return;
    if (service.activeClinicId != clinic) {
      _notice(context, RevampLabels.of(context).text('clinicChanged'));
      return;
    }
    if (choice.referred.isNotEmpty) {
      await writeReferralLetter(
        context,
        patient: choice.patient,
        reason: context
            .tr('vaccineSchedule', 'referReason')
            .replaceAll('{vaccines}', choice.referred.join(', ')),
      );
      return;
    }
    await _saveOrTell(
      context,
      (service) => Future.wait(choice.records.map(service.saveVaccination)),
    );
  }

  Future<void> _dialog(BuildContext context, [VaccinationRecord? old]) async {
    final patientName = TextEditingController(
      text: old?.patientName ?? patient?.fullName ?? '',
    );
    final clinic = context.read<FirebaseFireStore>().activeClinicId;
    final vaccine = TextEditingController(text: old?.vaccine);
    final dose = TextEditingController(text: '${old?.doseNumber ?? 1}');
    final batch = TextEditingController(text: old?.batchNumber);
    final manufacturer = TextEditingController(text: old?.manufacturer);
    final reason = TextEditingController();
    final session = context.read<SessionController>();
    // Whoever gives vaccines usually records their own.
    final vaccinator = TextEditingController(
      text:
          old?.vaccinator ??
          (session.roles.contains(AppRole.vaccinator)
              ? session.displayName
              : ''),
    );
    var linked = patient;
    var given = DateUtils.dateOnly(old?.administeredAt ?? DateTime.now());
    var nextDose = old?.nextDoseAt;
    final saved = await _formDialog(
      context,
      old == null
          ? context.tr('admin', 'recordVaccination')
          : context.tr('correct', 'correct'),
      [
        if (old != null)
          Text(old.patientName)
        else if (patient == null)
          _RegisteredOrNamed(name: patientName, onChanged: (p) => linked = p)
        else
          Text(patient!.fullName),
        _field(vaccine, context.tr('admin', 'vaccine')),
        _field(dose, context.tr('admin', 'doseNumber'), number: true),
        _field(batch, context.tr('admin', 'batchNumber')),
        _field(manufacturer, context.tr('admin', 'manufacturer')),
        _field(vaccinator, context.tr('admin', 'vaccinator')),
        StatefulBuilder(
          builder: (context, setState) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AppPickerField(
              label: context.tr('admin', 'givenOn'),
              value: DateFormat.yMMMd(
                Localizations.localeOf(context).toString(),
              ).format(given),
              icon: Icons.event_outlined,
              onTap: () async {
                final date = await showDatePicker(
                  context: context,
                  initialDate: given,
                  firstDate: DateTime(1900),
                  lastDate: DateUtils.dateOnly(DateTime.now()),
                );
                if (date != null) setState(() => given = date);
              },
            ),
          ),
        ),
        StatefulBuilder(
          builder: (context, setState) => AppPickerField(
            label: context.tr('admin', 'nextDose'),
            value: nextDose == null
                ? null
                : DateFormat.yMMMd(
                    Localizations.localeOf(context).toString(),
                  ).format(nextDose!),
            icon: Icons.event_outlined,
            suffix: nextDose == null
                ? null
                : IconButton(
                    tooltip: context.tr('correct', 'removeDate'),
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => nextDose = null),
                  ),
            onTap: () async {
              final today = DateUtils.dateOnly(DateTime.now());
              final date = await showDatePicker(
                context: context,
                initialDate: nextDose ?? today,
                firstDate: nextDose != null && nextDose!.isBefore(today)
                    ? nextDose!
                    : today,
                lastDate: DateTime(today.year + 20),
              );
              if (date != null) setState(() => nextDose = date);
            },
          ),
        ),
        if (old != null) ...[
          const SizedBox(height: 12),
          _field(reason, context.tr('correct', 'reason')),
        ],
      ],
      problem: () {
        if (patientName.text.trim().isEmpty || vaccine.text.trim().isEmpty) {
          return context.tr('admin', 'vaccinationMissing');
        }
        final number = int.tryParse(dose.text.trim()) ?? 0;
        if (number < 1 || number > 99) {
          return context.tr('admin', 'doseNumberWrong');
        }
        return old != null && reason.text.trim().isEmpty
            ? context.tr('correct', 'reasonNeeded')
            : '';
      },
      changes: Listenable.merge([patientName, vaccine, dose, reason]),
    );
    if (saved && context.mounted) {
      if (context.read<FirebaseFireStore>().activeClinicId != clinic) {
        _notice(context, RevampLabels.of(context).text('clinicChanged'));
        return;
      }
      final at = old?.administeredAt ?? DateTime.now();
      final record = VaccinationRecord(
        id: old?.id ?? '',
        patientName: patientName.text,
        patientId: old?.patientId ?? linked?.id ?? '',
        nextDoseAt: nextDose,
        vaccine: vaccine.text,
        doseNumber: int.parse(dose.text.trim()),
        batchNumber: batch.text,
        manufacturer: manufacturer.text,
        route: old?.route ?? '',
        site: old?.site ?? '',
        vaccinator: vaccinator.text,
        administeredAt: DateUtils.isSameDay(given, at) ? at : given,
        adverseReaction: old?.adverseReaction ?? '',
      );
      await _saveOrTell(
        context,
        (service) => old == null
            ? service.saveVaccination(record)
            : service.correctVaccination(
                old,
                record,
                reason: reason.text,
                by: session.professionalName,
              ),
      );
    }
  }
}

/// A record's details, with its corrections below when it has any.
class _CorrectedText extends StatelessWidget {
  const _CorrectedText(
    this.text, {
    required this.corrections,
    required this.labels,
  });
  final String text;
  final List<RecordCorrection> corrections;
  final Map<String, String> labels;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(text),
      if (corrections.isNotEmpty)
        CorrectionHistoryButton(corrections: corrections, labels: labels),
    ],
  );
}

/// Who a dose or a reminder is for. A registered patient is chosen from the
/// list; others are entered by name only.
class _RegisteredOrNamed extends StatefulWidget {
  const _RegisteredOrNamed({required this.name, required this.onChanged});
  final TextEditingController name;
  final ValueChanged<PatientModel?> onChanged;
  @override
  State<_RegisteredOrNamed> createState() => _RegisteredOrNamedState();
}

class _RegisteredOrNamedState extends State<_RegisteredOrNamed> {
  late final _patients = context.read<FirebaseFireStore>().streamPatients();
  bool _registered = true;
  String? _id;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<PatientModel>>(
    stream: _patients,
    builder: (context, snapshot) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppSpacing.sm),
        if (_registered && !snapshot.hasError)
          PatientPickerField(
            patients: snapshot.data ?? const [],
            selectedId: _id,
            enabled: snapshot.hasData,
            onSelected: (patient) {
              setState(() => _id = patient.id);
              widget.name.text = patient.fullName;
              widget.onChanged(patient);
            },
          )
        else
          _field(widget.name, context.tr('admin', 'patientName')),
        if (!snapshot.hasError)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () {
                setState(() {
                  _registered = !_registered;
                  _id = null;
                });
                widget.name.clear();
                widget.onChanged(null);
              },
              child: Text(
                context.tr(
                  'invoice',
                  _registered ? 'notRegistered' : 'pickRegistered',
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder<List<ClinicReminder>>(
    stream: context.read<FirebaseFireStore>().streamReminders(),
    builder: (context, snapshot) {
      final reminders = snapshot.data ?? const <ClinicReminder>[];
      return AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _heading(
                    context,
                    context.tr('admin', 'reminders'),
                    context.tr(
                      'admin',
                      'scheduleConsentAwareAppointmentFollow',
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _dialog(context),
                  icon: const Icon(Icons.add_alert_outlined),
                  label: Text(context.tr('admin', 'schedule')),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            if (reminders.isEmpty)
              AppSection(
                child: Text(context.tr('admin', 'noRemindersScheduled')),
              )
            else
              ...reminders.map(
                (item) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.notifications_outlined),
                      ),
                      title: Text(
                        '${item.patientName} — ${_reminderType(context, item.type)}',
                      ),
                      subtitle: Text(
                        '${DateFormat.yMMMd().add_jm().format(item.scheduledAt)} • ${item.channel} • ${_reminderStatus(context, item.status)}\n${item.message}'
                        '${item.failureReason.isEmpty ? '' : '\n${item.failureReason}'}',
                      ),
                      isThreeLine: true,
                      trailing: item.status == 'scheduled'
                          ? TextButton(
                              onPressed: () => _cancel(context, item),
                              child: Text(context.tr('admin', 'cancel')),
                            )
                          : null,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );

  Future<void> _cancel(BuildContext context, ClinicReminder item) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(context.tr('admin', 'reminderCancel')),
        content: Text(
          '${item.patientName}\n${DateFormat.yMMMd().add_jm().format(item.scheduledAt)}\n\n'
          '${context.tr('admin', 'reminderCancelAsk')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(context.tr('admin', 'reminderKeep')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(context.tr('admin', 'reminderCancel')),
          ),
        ],
      ),
    );
    if (yes != true || !context.mounted) return;
    try {
      await context.read<FirebaseFireStore>().cancelReminder(item);
      if (context.mounted) {
        _notice(context, context.tr('admin', 'reminderCancelled'));
      }
    } catch (_) {
      // Refused when the sender has already picked it up.
      if (context.mounted) {
        _notice(context, context.tr('admin', 'reminderCancelFailed'));
      }
    }
  }

  Future<void> _dialog(BuildContext context) async {
    final patient = TextEditingController();
    final message = TextEditingController();
    final recipient = TextEditingController();
    final days = TextEditingController(text: '1');
    var type = 'appointment', channel = 'sms';
    final consent = ValueNotifier(false);
    PatientModel? chosen;
    // The chosen patient's own number or address, so nobody retypes it.
    void address() {
      final p = chosen;
      if (p == null) return;
      recipient.text = channel == 'email' ? p.email ?? '' : p.phone;
    }

    final saved = await _formDialog(
      context,
      context.tr('admin', 'scheduleReminder'),
      [
        _RegisteredOrNamed(
          name: patient,
          onChanged: (value) {
            if (value == null) recipient.clear();
            chosen = value;
            address();
          },
        ),
        _choice(
          context.tr('admin', 'type'),
          {for (final t in _reminderTypes) t: _reminderType(context, t)},
          type,
          (value) => type = value,
        ),
        _field(message, context.tr('admin', 'message')),
        _choice(
          context.tr('admin', 'channel'),
          {
            for (final c in const ['sms', 'whatsapp', 'email'])
              c: context.tr('admin', 'channel_$c'),
          },
          channel,
          (value) {
            channel = value;
            address();
          },
        ),
        _field(recipient, context.tr('admin', 'recipientEmailOrPhoneWith')),
        _field(
          days,
          context.tr('admin', 'sendAfterNumberOfDays'),
          number: true,
        ),
        ValueListenableBuilder(
          valueListenable: consent,
          builder: (context, agreed, _) => CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(context.tr('admin', 'reminderConsent')),
            value: agreed,
            onChanged: (value) => consent.value = value == true,
          ),
        ),
      ],
      problem: () {
        if (patient.text.trim().isEmpty || message.text.trim().isEmpty) {
          return context.tr('admin', 'reminderMissing');
        }
        if (channel == 'email' && !isEmailAddress(recipient.text)) {
          return context.tr('portal', 'bookEmailInvalid');
        }
        if (channel != 'email' && !isPhoneNumber(recipient.text)) {
          return context.tr('revamp', 'invalidPhone');
        }
        final wait = int.tryParse(days.text.trim()) ?? -1;
        if (wait < 0 || wait > 365) {
          return context.tr('admin', 'reminderDaysWrong');
        }
        return consent.value
            ? ''
            : context.tr('admin', 'reminderConsentNeeded');
      },
      changes: Listenable.merge([patient, message, recipient, days, consent]),
    );
    if (saved && context.mounted) {
      await _saveOrTell(
        context,
        (service) => service.saveReminder(
          ClinicReminder(
            patientId: chosen?.id ?? '',
            patientName: patient.text,
            recipient: recipient.text,
            type: type,
            message: message.text,
            channel: channel,
            consent: consent.value,
            scheduledAt: DateTime.now().add(
              Duration(days: int.parse(days.text.trim())),
            ),
          ),
        ),
      );
    }
  }
}

/// The kinds of reminder the message templates know (functions/src/index.ts).
const _reminderTypes = ['appointment', 'follow_up', 'vaccination', 'general'];

String _reminderType(BuildContext context, String type) =>
    _reminderTypes.contains(type)
    ? context.tr('admin', 'reminder_$type')
    : type;

String _reminderStatus(BuildContext context, String status) =>
    const {'scheduled', 'sent', 'cancelled', 'failed'}.contains(status)
    ? context.tr('admin', 'reminderStatus_$status')
    : status;

/// Runs a save and says so when it did not work.
Future<void> _saveOrTell(
  BuildContext context,
  Future<void> Function(FirebaseFireStore service) save,
) async {
  try {
    await save(context.read<FirebaseFireStore>());
  } catch (_) {
    if (context.mounted) _notice(context, context.tr('revamp', 'saveError'));
  }
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  DateTimeRange _range = DateTimeRange(
    start: DateTime(DateTime.now().year, DateTime.now().month),
    end: DateUtils.dateOnly(DateTime.now()),
  );

  @override
  Widget build(BuildContext context) => StreamBuilder<List<ClinicInvoice>>(
    stream: context.read<FirebaseFireStore>().streamInvoices(),
    builder: (context, invoiceSnapshot) => StreamBuilder<List<FinanceEntry>>(
      stream: context.read<FirebaseFireStore>().streamFinanceEntries(),
      builder: (context, financeSnapshot) {
        bool inside(DateTime date) =>
            !date.isBefore(_range.start) &&
            date.isBefore(_range.end.add(const Duration(days: 1)));
        final invoices = (invoiceSnapshot.data ?? const <ClinicInvoice>[])
            .where((e) => inside(e.issuedAt));
        final entries = (financeSnapshot.data ?? const <FinanceEntry>[]).where(
          (e) => inside(e.occurredAt),
        );
        final sales = invoices.fold<double>(
          0,
          (total, item) => total + item.billed,
        );
        final collected = invoices.fold<double>(
          0,
          (total, item) => total + item.amountPaid,
        );
        double recorded(FinanceEntryType type) => entries
            .where((e) => e.type == type)
            .fold(0, (total, item) => total + item.amount);
        final expense = recorded(FinanceEntryType.expense);
        final otherIncome = recorded(FinanceEntryType.income);
        final seesPatients = context.read<SessionController>().can(
          AppFeature.patients,
        );
        return AppPage(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _heading(
                      context,
                      context.tr('admin', 'reportsAnalytics'),
                      context.tr('admin', 'monthlyYearlyOrCustomDate'),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final value = await showDateRangePicker(
                        context: context,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2100),
                        initialDateRange: _range,
                      );
                      if (value != null) setState(() => _range = value);
                    },
                    icon: const Icon(Icons.date_range),
                    label: Text(
                      '${DateFormat.yMMMd().format(_range.start)} – ${DateFormat.yMMMd().format(_range.end)}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              ResponsiveGrid(
                children: [
                  AppMetricCard(
                    label: context.tr('admin', 'salesBilled'),
                    value: _money(context, sales),
                    icon: Icons.trending_up,
                  ),
                  AppMetricCard(
                    label: context.tr('admin', 'paymentsCollected'),
                    value: _money(context, collected),
                    icon: Icons.payments_outlined,
                  ),
                  AppMetricCard(
                    label: context.tr('admin', 'otherIncome'),
                    value: _money(context, otherIncome),
                    icon: Icons.savings_outlined,
                  ),
                  AppMetricCard(
                    label: context.tr('admin', 'expenses'),
                    value: _money(context, expense),
                    icon: Icons.trending_down,
                  ),
                  AppMetricCard(
                    label: context.tr('admin', 'netCash'),
                    value: _money(context, collected + otherIncome - expense),
                    icon: Icons.account_balance_wallet_outlined,
                  ),
                  if (seesPatients)
                    StreamBuilder<List<PatientModel>>(
                      stream: context
                          .read<FirebaseFireStore>()
                          .streamPatients(),
                      builder: (context, snapshot) {
                        final newPatients =
                            (snapshot.data ?? const <PatientModel>[])
                                .where(
                                  (patient) =>
                                      patient.createdAt != null &&
                                      inside(patient.createdAt!),
                                )
                                .length;
                        return AppMetricCard(
                          label: context.tr('admin', 'newPatients'),
                          value: '$newPatients',
                          icon: Icons.person_add_alt_outlined,
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              AppSection(
                title: context.tr('admin', 'collectionPerformance'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${sales == 0 ? 0 : (collected / sales * 100).clamp(0, 100).round()}%',
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: AppFontSize.page,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.xs),
                      child: LinearProgressIndicator(
                        value: sales == 0 ? 0 : (collected / sales).clamp(0, 1),
                        minHeight: 8,
                        backgroundColor: AppColors.soft,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class DataExchangeScreen extends StatefulWidget {
  const DataExchangeScreen({super.key});
  @override
  State<DataExchangeScreen> createState() => _DataExchangeScreenState();
}

class _DataExchangeScreenState extends State<DataExchangeScreen> {
  final _csv = TextEditingController();
  bool _busy = false;
  ClinicModule _module = ClinicModule.patients;

  @override
  void dispose() {
    _csv.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final modules = <ClinicModule>[
      for (final module in ClinicModule.values)
        if (module != ClinicModule.reports &&
            module != ClinicModule.dataExchange &&
            (session.role == AppRole.platformOwner ||
                session.enabledModules.contains(module)) &&
            // Only records this person can open in the app itself.
            AppFeature.values.any(
              (f) => moduleForFeature(f) == module && session.can(f),
            ))
          module,
    ];
    if (modules.isEmpty) {
      return AppPage(
        child: AppSection(child: Text(context.tr('admin', 'nothingToExport'))),
      );
    }
    if (!modules.contains(_module)) _module = modules.first;
    final medicines = _module == ClinicModule.pharmacy;
    final generic = _module != ClinicModule.patients && !medicines;
    final columns = medicines ? _medicineColumns : _patientColumns;
    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _heading(
            context,
            context.tr('admin', 'importExport'),
            context.tr('admin', 'importExportHint'),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (canExportClinic(session)) ...[
            const ClinicExportCard(),
            const SizedBox(height: AppSpacing.lg),
          ],
          DropdownButtonFormField<ClinicModule>(
            initialValue: _module,
            decoration: InputDecoration(
              labelText: context.tr('admin', 'dataModule'),
            ),
            items: modules
                .map(
                  (module) => DropdownMenuItem(
                    value: module,
                    child: Text(
                      module == ClinicModule.pharmacy
                          ? context.tr('admin', 'pharmacyMedicinesStock')
                          : module.displayName,
                    ),
                  ),
                )
                .toList(),
            onChanged: (value) => setState(() {
              _module = value ?? _module;
              _csv.clear();
            }),
          ),
          const SizedBox(height: AppSpacing.lg),
          AppSection(
            title: generic
                ? '${_module.displayName} JSON'
                : medicines
                ? context.tr('admin', 'pharmacyMedicinesCsv')
                : context.tr('admin', 'patientsCsv'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  generic
                      ? context.tr('admin', 'structuredRecordsHint')
                      : 'Columns: $columns',
                ),
                const SizedBox(height: 12),
                LabelledField(
                  label: _module.displayName,
                  child: TextField(
                    controller: _csv,
                    minLines: 8,
                    maxLines: 16,
                    decoration: InputDecoration(
                      hintText: generic
                          ? 'Paste ${_module.displayName} JSON here…'
                          : 'Paste ${_module.displayName} CSV here…',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _copyTemplate,
                      icon: const Icon(Icons.content_copy),
                      label: Text(context.tr('admin', 'copyTemplate')),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _export,
                      icon: const Icon(Icons.download_outlined),
                      label: Text(context.tr('admin', 'exportToClipboard')),
                    ),
                    FilledButton.icon(
                      onPressed: _busy ? null : _import,
                      icon: const Icon(Icons.upload_file_outlined),
                      label: Text(context.tr('admin', 'validateImport')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _copyTemplate() async {
    if (_module != ClinicModule.patients && _module != ClinicModule.pharmacy) {
      _csv.text = '[]';
      await Clipboard.setData(const ClipboardData(text: '[]'));
      return;
    }
    final value =
        '${_module == ClinicModule.pharmacy ? _medicineColumns : _patientColumns}\n';
    await Clipboard.setData(ClipboardData(text: value));
    _csv.text = value;
  }

  static const _patientColumns =
      'first_name,middle_name,last_name,gender,phone,address,age';
  static const _medicineColumns =
      'name,invoice_number,batch_number,supplier,manufacturer,quantity,unit,purchase_rate,mrp,minimum_level,expiry_date';

  String _count(String key, int count) =>
      context.tr('admin', key).replaceAll('{n}', '$count');

  /// The chosen module as text, and how many records it holds.
  Future<(String, int)> _records(FirebaseFireStore service) async {
    if (_module == ClinicModule.patients) {
      final patients = await service.streamPatients().first;
      return (
        [
          _patientColumns,
          for (final p in patients)
            csvLine([
              p.firstName,
              p.middleName,
              p.lastName,
              p.gender,
              p.phone,
              p.address,
              p.age,
            ]),
        ].join('\n'),
        patients.length,
      );
    }
    if (_module == ClinicModule.pharmacy) {
      final items = await service.streamInventory().first;
      return (
        [
          _medicineColumns,
          for (final item in items)
            csvLine([
              item.name,
              item.invoiceNumber,
              item.batchNumber,
              item.supplier,
              item.manufacturer,
              item.remainingQuantity,
              item.unit,
              item.purchaseRate,
              item.mrp,
              item.minimumLevel,
              item.expiryDate == null
                  ? ''
                  : DateFormat('yyyy-MM-dd').format(item.expiryDate!),
            ]),
        ].join('\n'),
        items.length,
      );
    }
    final records = await service.exportModuleRecords(
      _collectionForModule(_module),
    );
    return (
      const JsonEncoder.withIndent(
        '  ',
      ).convert(records.map(_jsonSafe).toList()),
      records.length,
    );
  }

  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final (text, count) = await _records(context.read<FirebaseFireStore>());
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) _notice(context, _count('exportCopied', count));
    } catch (_) {
      if (mounted) _notice(context, context.tr('admin', 'exportFailed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    if (_busy) return;
    setState(() => _busy = true);
    final service = context.read<FirebaseFireStore>();
    var imported = 0, rejected = 0;
    String message;
    try {
      final csv =
          _module == ClinicModule.patients || _module == ClinicModule.pharmacy;
      if (csv) {
        // The first line holds the column names.
        for (final cells in parseCsv(_csv.text).skip(1)) {
          final saved = _module == ClinicModule.pharmacy
              ? await _importMedicine(service, cells)
              : await _importPatient(service, cells);
          saved ? imported++ : rejected++;
        }
      } else if (_csv.text.trim().isNotEmpty) {
        final decoded = jsonDecode(_csv.text);
        if (decoded is! List) throw const FormatException();
        for (final value in decoded.whereType<Map>()) {
          await service.importModuleRecord(
            _collectionForModule(_module),
            _restoreDates(Map<String, dynamic>.from(value)),
          );
          imported++;
        }
      }
      if (imported > 0) {
        await service.logAudit('${_module.storageValue}.imported', '$imported');
      }
      message = imported + rejected == 0
          ? 'importEmpty'
          : rejected == 0
          ? 'importDone'
          : 'importPartly';
    } on FormatException {
      message = 'importUnreadable';
    } catch (_) {
      message = 'importStopped';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    // A second press must not import the same lines again.
    if (message == 'importDone') _csv.clear();
    _notice(
      context,
      _count(message, imported).replaceAll('{rejected}', '$rejected'),
    );
  }

  /// False when the line has no name, misses columns or has a wrong phone.
  Future<bool> _importPatient(
    FirebaseFireStore service,
    List<String> cells,
  ) async {
    if (cells.length < 7 || cells[0].isEmpty) return false;
    var phone = cells[4].replaceAll(RegExp(r'[\s().-]'), '');
    if (phone.isNotEmpty && !isPhoneNumber(phone)) return false;
    // Same form as a number typed in the registration page.
    if (RegExp(r'^[6-9]\d{9}$').hasMatch(phone)) phone = '+91$phone';
    await service.importModuleRecord(
      FirebaseFireStore.pathPatients,
      PatientModel(
        firstName: cells[0],
        middleName: cells[1],
        lastName: cells[2],
        gender: cells[3],
        phone: phone,
        address: cells[5],
        age: int.tryParse(cells[6]),
      ).toMap(),
    );
    return true;
  }

  Future<bool> _importMedicine(
    FirebaseFireStore service,
    List<String> cells,
  ) async {
    if (cells.length < 11 || cells[0].isEmpty) return false;
    final numbers = [
      for (final i in const [5, 7, 8, 9])
        cells[i].isEmpty ? 0.0 : double.tryParse(cells[i]) ?? -1,
    ];
    if (numbers.any((n) => n < 0)) return false;
    final [quantity, rate, mrp, minimum] = numbers;
    await service.saveInventoryItem(
      InventoryItem(
        name: cells[0],
        invoiceNumber: cells[1],
        batchNumber: cells[2],
        supplier: cells[3],
        manufacturer: cells[4],
        quantityIn: quantity,
        remainingQuantity: quantity,
        unit: cells[6].isEmpty ? 'units' : cells[6],
        purchaseRate: rate,
        mrp: mrp,
        minimumLevel: minimum,
        expiryDate: DateTime.tryParse(cells[10]),
      ),
    );
    return true;
  }
}

String _collectionForModule(ClinicModule module) => switch (module) {
  ClinicModule.reception ||
  ClinicModule.appointments => FirebaseFireStore.pathAppointments,
  ClinicModule.clinical => FirebaseFireStore.pathPrescriptions,
  ClinicModule.vaccination => FirebaseFireStore.pathVaccinations,
  ClinicModule.reminders => FirebaseFireStore.pathReminders,
  ClinicModule.billing => FirebaseFireStore.pathInvoices,
  ClinicModule.expenses => FirebaseFireStore.pathFinance,
  ClinicModule.laboratory => 'laboratory',
  ClinicModule.patients => FirebaseFireStore.pathPatients,
  ClinicModule.pharmacy => FirebaseFireStore.pathStock,
  ClinicModule.reports ||
  ClinicModule.dataExchange => throw StateError('No record collection'),
};

dynamic _jsonSafe(dynamic value) {
  if (value is Timestamp) return value.toDate().toIso8601String();
  if (value is Map) {
    return value.map((key, item) => MapEntry('$key', _jsonSafe(item)));
  }
  if (value is Iterable) return value.map(_jsonSafe).toList();
  return value;
}

Map<String, dynamic> _restoreDates(Map<String, dynamic> data) => data.map((
  key,
  value,
) {
  if (value is Map) {
    return MapEntry(key, _restoreDates(Map<String, dynamic>.from(value)));
  }
  if (value is List) {
    return MapEntry(
      key,
      value
          .map(
            (item) => item is Map
                ? _restoreDates(Map<String, dynamic>.from(item))
                : item,
          )
          .toList(),
    );
  }
  final parsed =
      value is String && (key.endsWith('_at') || key.endsWith('_date'))
      ? DateTime.tryParse(value)
      : null;
  return MapEntry(key, parsed == null ? value : Timestamp.fromDate(parsed));
});

/// Figma page heading: 30/600 title with a muted introduction.
Widget _heading(BuildContext context, String title, String subtitle) =>
    AppPageHeading(title: title, introduction: subtitle);

Widget _field(
  TextEditingController controller,
  String label, {
  bool number = false,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: TextField(
    controller: controller,
    keyboardType: number
        ? const TextInputType.numberWithOptions(decimal: true)
        : null,
    decoration: InputDecoration(labelText: label),
  ),
);

/// Asks for [fields]. [problem] names what is still wrong, or '' to accept;
/// the dialog stays open with everything typed until the form is right.
/// Once shown, the message follows [changes], so it goes when it is put right.
Future<bool> _formDialog(
  BuildContext context,
  String title,
  List<Widget> fields, {
  required String Function() problem,
  required Listenable changes,
}) async {
  var tried = false;
  return await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: fields),
              ),
            ),
            actions: [
              if (tried)
                ListenableBuilder(
                  listenable: changes,
                  builder: (context, _) {
                    final wrong = problem();
                    return wrong.isEmpty
                        ? const SizedBox.shrink()
                        : _FormProblem(wrong);
                  },
                ),
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(context.tr('admin', 'cancel')),
              ),
              FilledButton(
                onPressed: () {
                  if (problem().isEmpty) {
                    Navigator.pop(context, true);
                  } else {
                    setState(() => tried = true);
                  }
                },
                child: Text(context.tr('admin', 'save')),
              ),
            ],
          ),
        ),
      ) ??
      false;
}

/// What to correct, next to the buttons of a dialog.
class _FormProblem extends StatelessWidget {
  const _FormProblem(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text(text, style: const TextStyle(color: AppColors.danger)),
    ),
  );
}

/// A choice from fixed values in a [_formDialog].
Widget _choice(
  String label,
  Map<String, String> values,
  String initial,
  ValueChanged<String> onChanged,
) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: DropdownButtonFormField<String>(
    initialValue: initial,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final entry in values.entries)
        DropdownMenuItem(value: entry.key, child: Text(entry.value)),
    ],
    onChanged: (value) => onChanged(value ?? initial),
  ),
);

/// Figma 28: "New clinic, setup not completed".
class _SetupBanner extends StatelessWidget {
  const _SetupBanner({required this.onContinue});
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: AppColors.warningSoft,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      border: Border.all(color: AppColors.line),
    ),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.sm,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr('onboard', 'bannerTitle'),
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(
                context.tr('onboard', 'bannerBody'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        FilledButton(
          onPressed: onContinue,
          child: Text(context.tr('onboard', 'continueSetup')),
        ),
      ],
    ),
  );
}
