import 'package:clinic_solution/core/platform/app_backend.dart';
import 'package:flutter/material.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import '../../../../features/clinical/presentation/clinical_record_overview.dart';
import '../../../../features/patients/presentation/administrative_patient_profile.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../../core/auth/app_role.dart';
import '../../../../core/design/app_theme.dart';
import '../../../../core/design/revamp_labels.dart';
import '../../../../l10n/ui_text.dart';
import '../../../../data/datasources/clinical_models.dart';
import '../../../../services/firestore_services.dart';
import '../../../../services/session_controller.dart';
import '../../../widgets/app_design.dart';
import '../enterprise/enterprise_screens.dart';
import '../new_prescription/tab_new_prescription.dart';
import 'clinical_workspaces.dart';
import 'prescription_preview.dart';
import '../../../../features/ai/ai_access.dart';
import '../../../../features/ai/decision_support_screen.dart';
import '../../../../features/referrals/presentation/referral_letters_panel.dart';

class PatientWorkspace extends StatefulWidget {
  const PatientWorkspace({
    super.key,
    required this.patient,
    this.embedded = false,
    this.onBack,
    this.onBook,
  });
  final PatientModel patient;
  final bool embedded;
  final VoidCallback? onBack;
  final VoidCallback? onBook;
  @override
  State<PatientWorkspace> createState() => _PatientWorkspaceState();
}

class _PatientWorkspaceState extends State<PatientWorkspace> {
  late final String? _userId = !AppBackend.isConfigured
      ? null
      : ClinicAuth.instance.currentUser?.uid;
  late final String _clinic = context.read<SessionController>().activeClinicId;
  late final Stream<List<PrescriptionModel>> _history = context
      .read<FirebaseFireStore>()
      .streamPrescriptions();

  PrescriptionModel? _latestVisit(List<PrescriptionModel>? visits) =>
      ((visits ?? const <PrescriptionModel>[])
              .where(
                (v) =>
                    widget.patient.id.isNotEmpty &&
                    v.patient.id == widget.patient.id,
              )
              .toList()
            ..sort(
              (a, b) => (b.visitDate ?? b.createdAt ?? DateTime(1970))
                  .compareTo(a.visitDate ?? a.createdAt ?? DateTime(1970)),
            ))
          .firstOrNull;

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final l = RevampLabels.of(context);
    if (session.activeClinicId != _clinic ||
        (_userId != null && ClinicAuth.instance.currentUser?.uid != _userId) ||
        !session.can(AppFeature.patients)) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(child: Text(l.text('clinicChanged'))),
      );
    }
    if (!session.can(AppFeature.prescriptionList) &&
        !session.can(AppFeature.createPrescription)) {
      return AdministrativePatientProfile(
        patient: widget.patient,
        onBack: widget.onBack,
        onBook: widget.onBook,
      );
    }
    return StreamBuilder<List<PrescriptionModel>>(
      stream: session.can(AppFeature.prescriptionList) ? _history : null,
      builder: (context, snapshot) => PatientWorkspaceView(
        embedded: widget.embedded,
        onBack: widget.onBack,
        onBook: widget.onBook,
        patient: widget.patient,
        visits: session.can(AppFeature.prescriptionList)
            ? (snapshot.hasError ? [] : snapshot.data ?? [])
            : [],
        historyLoading:
            session.can(AppFeature.prescriptionList) &&
            !snapshot.hasData &&
            !snapshot.hasError,
        historyError: snapshot.hasError,
        canReadHistory: session.can(AppFeature.prescriptionList),
        onPreview: (visit) => showPrescriptionPreview(context, visit),
        onDecisionSupport: _decisionSupport(session, snapshot.data),
        consultation: session.can(AppFeature.createPrescription)
            ? TabNewPrescription(
                initialPatient: widget.patient,
                sourceClinicId: _clinic,
                practitionerName: session.displayName,
                history:
                    (snapshot.data ?? const <PrescriptionModel>[])
                        .where(
                          (v) =>
                              widget.patient.id.isNotEmpty &&
                              v.patient.id == widget.patient.id,
                        )
                        .toList()
                      ..sort(
                        (a, b) => (b.visitDate ?? b.createdAt ?? DateTime(1970))
                            .compareTo(
                              a.visitDate ?? a.createdAt ?? DateTime(1970),
                            ),
                      ),
              )
            : null,
        treatment: session.can(AppFeature.treatmentPlans)
            ? TreatmentPlansScreen(patient: widget.patient)
            : null,
        vaccinations: session.can(AppFeature.vaccination)
            ? VaccinationScreen(patient: widget.patient)
            : null,
        referrals: session.can(AppFeature.createPrescription)
            ? ReferralLettersPanel(
                patient: widget.patient,
                latestVisit: _latestVisit(snapshot.data),
              )
            : null,
      ),
    );
  }
}

extension on _PatientWorkspaceState {
  /// Figma 26, for doctors in clinics that opted in to AI.
  VoidCallback? _decisionSupport(
    SessionController session,
    List<PrescriptionModel>? history,
  ) {
    final prepare = defaultDecisionSupport(session);
    if (prepare == null ||
        history == null ||
        !session.roles.contains(AppRole.doctor) ||
        !session.can(AppFeature.prescriptionList)) {
      return null;
    }
    return () => Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => DecisionSupportScreen(
          patient: widget.patient,
          visits: history
              .where(
                (v) =>
                    widget.patient.id.isNotEmpty &&
                    v.patient.id == widget.patient.id,
              )
              .toList(),
          labs: context.read<FirebaseFireStore>().streamLabObservations(),
          prepare: prepare,
          clinician: session.displayName,
        ),
      ),
    );
  }
}

/// Shared live and visual-review presentation. Records are matched by patient
/// identity only; a shared family phone/name must never merge clinical history.
class PatientWorkspaceView extends StatefulWidget {
  const PatientWorkspaceView({
    super.key,
    required this.patient,
    this.visits = const [],
    this.canReadHistory = true,
    this.historyLoading = false,
    this.historyError = false,
    this.consultation,
    this.treatment,
    this.vaccinations,
    this.referrals,
    this.onPreview,
    this.embedded = false,
    this.onBack,
    this.onBook,
    this.onDecisionSupport,
  });
  final PatientModel patient;

  /// Opens AI decision support (Figma 26); null hides the entry.
  final VoidCallback? onDecisionSupport;
  final List<PrescriptionModel> visits;
  final bool canReadHistory, historyLoading, historyError;
  final Widget? consultation, treatment, vaccinations, referrals;
  final ValueChanged<PrescriptionModel>? onPreview;
  final bool embedded;
  final VoidCallback? onBack;
  final VoidCallback? onBook;
  @override
  State<PatientWorkspaceView> createState() => _PatientWorkspaceViewState();
}

class _PatientWorkspaceViewState extends State<PatientWorkspaceView> {
  String _tab = 'analytics';
  final _visited = <String>{};
  @override
  Widget build(BuildContext context) {
    final l = RevampLabels.of(context);
    final patient = widget.patient;
    final locale = Localizations.localeOf(context).toString();
    final visits =
        widget.visits
            .where((v) => patient.id.isNotEmpty && v.patient.id == patient.id)
            .toList()
          ..sort(
            (a, b) => (b.visitDate ?? b.createdAt ?? DateTime(1970)).compareTo(
              a.visitDate ?? a.createdAt ?? DateTime(1970),
            ),
          );
    final tabs = <String>[
      if (widget.canReadHistory) ...['analytics', 'timeline'],
      if (widget.consultation != null) 'consultationTab',
      if (widget.treatment != null) 'plans',
      if (widget.vaccinations != null) 'vaccines',
      if (widget.referrals != null) 'referrals',
      if (!widget.canReadHistory &&
          widget.consultation == null &&
          widget.treatment == null &&
          widget.vaccinations == null &&
          widget.referrals == null)
        'details',
    ];
    final selected = tabs.contains(_tab) ? _tab : tabs.first;
    _visited.add(selected);
    Widget history({required bool analytics}) => AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.historyLoading)
            const LinearProgressIndicator()
          else if (widget.historyError)
            AppSection(child: Text(l.text('loadError')))
          else if (analytics) ...[
            if (widget.onDecisionSupport != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: AppSection(
                  title: context.tr('aiSupport', 'entryTitle'),
                  trailing: FilledButton.icon(
                    key: const ValueKey('open-decision-support'),
                    onPressed: widget.onDecisionSupport,
                    icon: const Icon(Icons.auto_awesome_outlined),
                    label: Text(context.tr('aiSupport', 'entryOpen')),
                  ),
                  child: Text(context.tr('aiSupport', 'entryText')),
                ),
              ),
            ClinicalRecordOverview(
              patient: patient,
              visits: visits,
              onPreview: widget.onPreview,
              onViewVisits: () => setState(() => _tab = 'timeline'),
              onNewPrescription: widget.consultation == null
                  ? null
                  : () => setState(() => _tab = 'consultationTab'),
            ),
          ] else if (visits.isEmpty)
            AppSection(child: Text(l.text('noHistory')))
          else
            for (final visit in visits)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: AppSection(
                  title: DateFormat.yMMMd(locale).format(
                    visit.visitDate ?? visit.createdAt ?? DateTime(1970),
                  ),
                  trailing: widget.onPreview == null
                      ? null
                      : IconButton(
                          tooltip: l.text('printPreview'),
                          icon: const Icon(Icons.print_outlined),
                          onPressed: () => widget.onPreview!(visit),
                        ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (visit.diagnoses.isNotEmpty)
                        Text(
                          visit.diagnoses.join(', '),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      if (visit.complaints.isNotEmpty) Text(visit.complaints),
                      if (visit.advice.isNotEmpty) Text(visit.advice),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
    return Theme(
      data: Theme.of(context),
      child: Scaffold(
        appBar: widget.embedded
            ? null
            : AppBar(title: Text(l.text('patientWorkspace'))),
        body: Column(
          children: [
            if (widget.embedded)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: widget.onBack,
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: Text(l.text('patients')),
                ),
              ),
            // Large text or short screens scroll the header instead of
            // squeezing the record below it.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.4,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                child: _PatientHeader(
                  patient: patient,
                  visitCount: visits.length,
                  onStart: widget.consultation == null
                      ? null
                      : () => setState(() => _tab = 'consultationTab'),
                  onBook: widget.onBook,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: SizedBox(
                width: double.infinity,
                child: WorkspaceTabs(
                  labels: tabs.map(l.text).toList(),
                  selected: tabs.indexOf(selected),
                  onSelected: (index) => setState(() => _tab = tabs[index]),
                ),
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: tabs.indexOf(selected),
                children: [
                  for (final tab in tabs)
                    KeyedSubtree(
                      key: ValueKey(tab),
                      child: !_visited.contains(tab)
                          ? const SizedBox.shrink()
                          : switch (tab) {
                              'analytics' => history(analytics: true),
                              'timeline' => history(analytics: false),
                              'consultationTab' => widget.consultation!,
                              'plans' => widget.treatment!,
                              'vaccines' => widget.vaccinations!,
                              'referrals' => widget.referrals!,
                              _ => AppPage(child: Text(patient.address)),
                            },
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Figma "Patient overview" header: initials, name with status, identity
/// line, primary actions and the patient's key details.
class _PatientHeader extends StatelessWidget {
  const _PatientHeader({
    required this.patient,
    required this.visitCount,
    this.onStart,
    this.onBook,
  });
  final PatientModel patient;
  final int visitCount;
  final VoidCallback? onStart, onBook;

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('record', key);
    final l = RevampLabels.of(context);
    final locale = Localizations.localeOf(context).toString();
    final initials = patient.fullName
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p.characters.first.toUpperCase())
        .join();
    final compact = MediaQuery.sizeOf(context).width < 700;
    final identity = [
      if (patient.age != null) '${patient.age} ${l.text(patient.ageUnit)}',
      if (patient.gender.isNotEmpty) l.text(patient.gender),
      if (patient.id.isNotEmpty)
        '${t('patientId')} ${patient.id.length > 8 ? patient.id.substring(0, 8).toUpperCase() : patient.id.toUpperCase()}',
    ].join(' · ');
    final details = <(String, String)>[
      if (patient.dateOfBirth != null)
        (
          t('dateOfBirth'),
          DateFormat('d MMM y', locale).format(patient.dateOfBirth!),
        ),
      if (patient.phone.isNotEmpty) (t('contact'), patient.phone),
      if (patient.abhaId.isNotEmpty) (t('abha'), patient.abhaId),
      if (patient.address.isNotEmpty) (t('location'), patient.address),
      if (patient.createdAt != null)
        (
          t('registeredOn'),
          DateFormat('d MMM y', locale).format(patient.createdAt!),
        ),
      (
        t('reminders'),
        l.text(
          patient.notificationConsent == true
              ? 'consentGranted'
              : 'consentNotGranted',
        ),
      ),
    ];
    final actions = Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        if (onBook != null)
          OutlinedButton.icon(
            onPressed: onBook,
            icon: const Icon(Icons.event_outlined, size: 16),
            label: Text(l.text('bookNav')),
          ),
        if (onStart != null)
          FilledButton.icon(
            key: const Key('record-start-consultation'),
            onPressed: onStart,
            icon: const Icon(Icons.play_circle_outline, size: 16),
            label: Text(t('startConsultation')),
          ),
      ],
    );
    final title = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: compact ? 52 : 68,
          height: compact ? 52 : 68,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: AppColors.soft,
            shape: BoxShape.circle,
          ),
          child: Text(
            initials.isEmpty ? '?' : initials,
            style: TextStyle(
              color: AppColors.primary,
              fontSize: compact
                  ? AppFontSize.titleLarge
                  : AppFontSize.pageCompact,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    patient.fullName,
                    style: TextStyle(
                      color: AppColors.ink,
                      fontSize: compact
                          ? AppFontSize.pageCompact
                          : AppFontSize.page,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  AppStatusPill(
                    visitCount == 0 ? t('newPatient') : t('activePatient'),
                    tone: visitCount == 0
                        ? AppStatusTone.info
                        : AppStatusTone.positive,
                  ),
                ],
              ),
              if (identity.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  identity,
                  style: const TextStyle(
                    color: AppColors.inkMuted,
                    fontSize: AppFontSize.body,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compact) ...[
          title,
          const SizedBox(height: 14),
          actions,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: title),
              const SizedBox(width: 16),
              actions,
            ],
          ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 40,
          runSpacing: 14,
          children: [
            for (final (label, value) in details)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label.toUpperCase(),
                      style: const TextStyle(
                        color: AppColors.inkMuted,
                        fontSize: AppFontSize.micro,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      value,
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: AppFontSize.body,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
