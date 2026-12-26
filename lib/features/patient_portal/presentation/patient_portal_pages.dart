import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/clinic_auth.dart';
import '../../../core/design/app_theme.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../services/firestore_services.dart';
import '../../../services/session_controller.dart';
import '../../../ui/widgets/app_design.dart';
import '../../clinical/presentation/patient_clinical_copies.dart';
import '../../payments/presentation/payment_widgets.dart';
import '../data/patient_portal_repository.dart';
import '../../video_consult/presentation/video_buttons.dart';
import 'patient_portal_sections.dart';
import 'patient_request_dialogs.dart';
import 'portal_chat.dart';
import 'request_review_pages.dart' show reviewText;

/// Figma patient portal pages (17 records, 18 billing, 23 messages and
/// 49 profile). Each one works on the clinic the patient has chosen.

String _clinic(BuildContext context, String template, String clinic) =>
    portalText(context, template).replaceAll('{clinic}', clinic);

BoxDecoration _panel({Color color = AppColors.surface}) => BoxDecoration(
  color: color,
  borderRadius: BorderRadius.circular(AppRadius.lg),
  border: Border.all(color: AppColors.line),
);

/// A white Figma card with a title row.
class PortalCard extends StatelessWidget {
  const PortalCard({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.color = AppColors.surface,
  });
  final String title;
  final Widget child;
  final Widget? trailing;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: _panel(color: color),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: AppHeading(
                level: 2,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            ?trailing,
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        child,
      ],
    ),
  );
}

/// Main column with an optional side column at desktop widths.
class _Columns extends StatelessWidget {
  const _Columns({required this.main, required this.side});
  final List<Widget> main, side;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      Widget column(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) const SizedBox(height: AppSpacing.md),
            child,
          ],
        ],
      );
      if (constraints.maxWidth < 900) return column([...main, ...side]);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: column(main)),
          const SizedBox(width: AppSpacing.md),
          SizedBox(width: 320, child: column(side)),
        ],
      );
    },
  );
}

class _PortalScope {
  const _PortalScope(this.clinicId, this.clinicName, this.patientId);
  final String clinicId, clinicName, patientId;
}

_PortalScope _scope(BuildContext context) {
  final session = context.watch<SessionController>();
  final clinicName = session.clinicName.isEmpty
      ? portalText(context, 'yourClinic')
      : session.clinicName;
  return _PortalScope(
    session.activeClinicId,
    clinicName,
    ClinicAuth.instance.currentUser?.uid ?? '',
  );
}

/// One repository per clinic, so a clinic switch never reuses old streams.
mixin _ClinicRepository<T extends StatefulWidget> on State<T> {
  PatientPortalRepository? _repository;
  String _repositoryClinic = '';
  PatientPortalRepository repositoryFor(String clinicId) {
    if (_repository == null || _repositoryClinic != clinicId) {
      _repositoryClinic = clinicId;
      _repository = PatientPortalRepository(clinicId);
    }
    return _repository!;
  }
}

// ---------------------------------------------------------------- records

/// Figma 17 "Medical records".
class PatientRecordsPage extends StatefulWidget {
  const PatientRecordsPage({super.key, this.onRequestCorrection});

  /// Opens the profile page, where corrections are requested.
  final VoidCallback? onRequestCorrection;

  @override
  State<PatientRecordsPage> createState() => _PatientRecordsPageState();
}

class _PatientRecordsPageState extends State<PatientRecordsPage> {
  String _userId = '';
  Stream<List<PrescriptionModel>>? _visits;
  String? _selectedId;

  @override
  Widget build(BuildContext context) {
    final scope = _scope(context);
    if (_visits == null || _userId != scope.patientId) {
      _userId = scope.patientId;
      _visits = context.read<FirebaseFireStore>().streamPatientPrescriptions(
        _userId,
      );
    }
    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeading(
            title: portalText(context, 'recordsTitle'),
            introduction: portalText(context, 'recordsIntro'),
          ),
          const SizedBox(height: AppSpacing.lg),
          StreamBuilder<List<PrescriptionModel>>(
            stream: _visits,
            builder: (context, snapshot) {
              final visits = [
                ...?snapshot.data?.where(
                  (v) =>
                      scope.clinicId.isEmpty ||
                      v.clinicId.isEmpty ||
                      v.clinicId == scope.clinicId,
                ),
              ]..sort((a, b) => b.visitTimestamp.compareTo(a.visitTimestamp));
              PrescriptionModel? selected;
              for (final v in visits) {
                if (v.id == _selectedId) selected = v;
              }
              selected ??= visits.firstOrNull;
              return _Columns(
                main: [
                  _VisitTable(
                    visits: visits,
                    loading: !snapshot.hasData && !snapshot.hasError,
                    selectedId: selected?.id,
                    onSelect: (v) => setState(() => _selectedId = v.id),
                  ),
                  _Medications(latest: visits.firstOrNull),
                  PatientClinicalCopies(
                    key: ValueKey(scope.patientId),
                    userId: scope.patientId,
                  ),
                ],
                side: [
                  if (selected != null) _SelectedVisit(visit: selected),
                  PortalCard(
                    title: portalText(context, 'securelySharedTitle'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          portalText(context, 'securelySharedBody'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (widget.onRequestCorrection != null)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: widget.onRequestCorrection,
                            icon: const Icon(Icons.north_east, size: 14),
                            label: Text(
                              portalText(context, 'requestCorrectionLink'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

String _visitTitle(BuildContext context, PrescriptionModel v) {
  final diagnoses = v.diagnoses.where((d) => d.trim().isNotEmpty);
  return diagnoses.isEmpty
      ? portalText(context, 'visitSummary')
      : diagnoses.join(', ');
}

class _VisitTable extends StatelessWidget {
  const _VisitTable({
    required this.visits,
    required this.loading,
    required this.selectedId,
    required this.onSelect,
  });
  final List<PrescriptionModel> visits;
  final bool loading;
  final String? selectedId;
  final ValueChanged<PrescriptionModel> onSelect;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = text.labelSmall?.copyWith(color: AppColors.inkMuted);
    final locale = Localizations.localeOf(context).toString();
    return PortalCard(
      title: portalText(context, 'visitHistory'),
      child: loading
          ? const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Center(child: AppSpinner()),
            )
          : visits.isEmpty
          ? Text(portalText(context, 'noSharedVisits'), style: text.bodySmall)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 4,
                        child: Text(
                          portalText(context, 'colDocument').toUpperCase(),
                          style: muted,
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          portalText(context, 'colDate').toUpperCase(),
                          style: muted,
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          portalText(context, 'colMedicines').toUpperCase(),
                          style: muted,
                        ),
                      ),
                    ],
                  ),
                ),
                for (final v in visits.take(30))
                  InkWell(
                    onTap: () => onSelect(v),
                    child: Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: v.id == selectedId ? AppColors.soft : null,
                        border: const Border(
                          top: BorderSide(color: AppColors.line),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 4,
                            child: Text(
                              _visitTitle(context, v),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              DateFormat(
                                'd MMM y',
                                locale,
                              ).format(v.visitDate ?? v.visitTimestamp),
                              style: text.bodySmall,
                            ),
                          ),
                          Expanded(
                            flex: 2,
                            child: Text(
                              '${v.medicines.where((m) => !m.isEmpty).length}',
                              style: text.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Medications extends StatelessWidget {
  const _Medications({required this.latest});
  final PrescriptionModel? latest;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    final medicines =
        latest?.medicines.where((m) => !m.isEmpty).toList() ?? const [];
    return PortalCard(
      title: portalText(context, 'currentMedications'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (latest != null && medicines.isNotEmpty)
            Text(
              portalText(context, 'fromVisitOn').replaceAll(
                '{date}',
                DateFormat(
                  'd MMM y',
                  locale,
                ).format(latest!.visitDate ?? latest!.visitTimestamp),
              ),
              style: text.bodySmall?.copyWith(color: AppColors.inkMuted),
            ),
          if (medicines.isEmpty)
            Text(portalText(context, 'noMedications'), style: text.bodySmall),
          for (final m in medicines)
            Container(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.line)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(
                      [m.name, if (m.dosage.isNotEmpty) m.dosage].join(' · '),
                      style: text.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(m.frequency, style: text.bodySmall),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      [
                        if (m.duration.isNotEmpty) m.duration,
                        if (m.instructions.isNotEmpty) m.instructions,
                      ].join(' · '),
                      style: text.bodySmall?.copyWith(
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SelectedVisit extends StatelessWidget {
  const _SelectedVisit({required this.visit});
  final PrescriptionModel visit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    final v = visit;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: _panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            portalText(context, 'selectedRecord'),
            style: text.labelSmall?.copyWith(color: AppColors.inkMuted),
          ),
          const SizedBox(height: AppSpacing.xs),
          AppHeading(
            level: 2,
            child: Text(
              _visitTitle(context, v),
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            DateFormat(
              'd MMM y',
              locale,
            ).format(v.visitDate ?? v.visitTimestamp),
            style: text.bodySmall?.copyWith(color: AppColors.inkMuted),
          ),
          const Divider(height: AppSpacing.lg, color: AppColors.line),
          if (v.complaints.trim().isNotEmpty) ...[
            AppDetail(
              label: portalText(context, 'complaints'),
              value: v.complaints.trim(),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (v.advice.trim().isNotEmpty) ...[
            AppDetail(
              label: portalText(context, 'advice'),
              value: v.advice.trim(),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (v.followUpDate != null)
            AppDetail(
              label: portalText(context, 'followUp'),
              value: DateFormat('d MMM y', locale).format(v.followUpDate!),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- billing

/// Figma 18 "Billing and payments".
class PatientBillingPage extends StatelessWidget {
  const PatientBillingPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = _scope(context);
    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeading(
            title: portalText(context, 'billingTitle'),
            introduction: _clinic(context, 'billingIntro', scope.clinicName),
          ),
          const SizedBox(height: AppSpacing.lg),
          PortalInvoicesSection(
            key: ValueKey('${scope.clinicId}/${scope.patientId}'),
            clinicId: scope.clinicId,
            patientId: scope.patientId,
            onAskAboutBill: (invoice) async {
              final sent = await showBillingReviewRequestDialog(
                context,
                repository: PatientPortalRepository(scope.clinicId),
                invoiceId: invoice.id,
              );
              if (sent && context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(reviewText(context, 'requestSent'))),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------------------------- messages

/// Figma 23 "Messages".
class PatientMessagesPage extends StatefulWidget {
  const PatientMessagesPage({super.key, this.repository, this.upcoming});

  /// For tests.
  final PatientPortalRepository? repository;
  final Stream<List<AppointmentModel>>? upcoming;

  @override
  State<PatientMessagesPage> createState() => _PatientMessagesPageState();
}

class _PatientMessagesPageState extends State<PatientMessagesPage>
    with _ClinicRepository {
  Stream<List<AppointmentModel>>? _visits;
  String _visitsUser = '';

  @override
  Widget build(BuildContext context) {
    final scope = _scope(context);
    final repository = widget.repository ?? repositoryFor(scope.clinicId);
    if (_visits == null || _visitsUser != scope.patientId) {
      _visitsUser = scope.patientId;
      _visits =
          widget.upcoming ??
          context.read<FirebaseFireStore>().streamAppointmentsForUser(
            scope.patientId,
          );
    }
    final text = Theme.of(context).textTheme;
    // Phones: fit the conversation to the screen so the composer stays in
    // view under the app bar and bottom navigation.
    final chat = Container(
      height: AdaptiveTheme.isCompact(context)
          ? (MediaQuery.sizeOf(context).height - 240).clamp(360.0, 620.0)
          : 620,
      decoration: _panel(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: AppColors.soft,
                  foregroundColor: AppColors.primary,
                  child: const Icon(Icons.local_hospital_outlined, size: 18),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: AppHeading(
                    level: 2,
                    child: Text(
                      scope.clinicName,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                AppStatusPill(
                  portalText(context, 'nonEmergency'),
                  tone: AppStatusTone.positive,
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.line),
          Expanded(
            child: PortalChatView(
              key: ValueKey('${scope.clinicId}/${scope.patientId}'),
              repository: repository,
              patientId: scope.patientId,
            ),
          ),
        ],
      ),
    );
    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeading(
            title: portalText(context, 'messagesTitle'),
            introduction: _clinic(context, 'messagesIntro', scope.clinicName),
          ),
          // The conversation itself shows the not-for-emergencies notice.
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(
            builder: (context, constraints) {
              final side = [
                _ConversationSummary(
                  repository: repository,
                  patientId: scope.patientId,
                  clinicName: scope.clinicName,
                ),
                _UpcomingVisit(stream: _visits!, clinicId: scope.clinicId),
                const _WhoReceives(),
              ];
              if (constraints.maxWidth < 900) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    chat,
                    for (final w in side) ...[
                      const SizedBox(height: AppSpacing.md),
                      w,
                    ],
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 300,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, w) in side.indexed) ...[
                          if (i > 0) const SizedBox(height: AppSpacing.md),
                          w,
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: chat),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ConversationSummary extends StatelessWidget {
  const _ConversationSummary({
    required this.repository,
    required this.patientId,
    required this.clinicName,
  });
  final PatientPortalRepository repository;
  final String patientId, clinicName;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    return PortalCard(
      title: portalText(context, 'yourConversations'),
      child: StreamBuilder<PortalConversation?>(
        stream: repository.conversation(patientId),
        builder: (context, snapshot) {
          final c = snapshot.data;
          final unread = c?.unreadForPatient ?? 0;
          return Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.soft,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: AppColors.softLine),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        clinicName,
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (c?.lastMessageAt != null)
                      Text(
                        DateFormat.MMMd(
                          locale,
                        ).add_jm().format(c!.lastMessageAt!),
                        style: text.labelSmall?.copyWith(
                          color: AppColors.inkMuted,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                AppStatusPill(
                  portalText(
                    context,
                    unread > 0 ? 'newRepliesWaiting' : 'askYourClinic',
                  ),
                  tone: unread > 0
                      ? AppStatusTone.positive
                      : AppStatusTone.neutral,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _UpcomingVisit extends StatelessWidget {
  const _UpcomingVisit({required this.stream, required this.clinicId});
  final Stream<List<AppointmentModel>> stream;
  final String clinicId;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    final strings = AppLocalizations.of(context)!;
    return StreamBuilder<List<AppointmentModel>>(
      stream: stream,
      builder: (context, snapshot) {
        final now = DateTime.now();
        final upcoming =
            (snapshot.data ?? const <AppointmentModel>[])
                .where(
                  (v) =>
                      (v.clinicId.isEmpty || v.clinicId == clinicId) &&
                      v.scheduledAt.isAfter(now) &&
                      !{'cancelled', 'no_show', 'completed'}.contains(v.status),
                )
                .toList()
              ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
        final next = upcoming.firstOrNull;
        return PortalCard(
          title: portalText(context, 'upcomingVisit'),
          child: next == null
              ? Text(
                  portalText(context, 'noUpcomingVisit'),
                  style: text.bodySmall,
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppDetail(
                      label: portalText(context, 'colDate'),
                      value: DateFormat(
                        'd MMM y · h:mm a',
                        locale,
                      ).format(next.scheduledAt),
                    ),
                    if (next.reason.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      AppDetail(
                        label: portalText(context, 'visitReason'),
                        value: next.reason,
                      ),
                    ],
                    if (next.practitionerName.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      AppDetail(
                        label: portalText(context, 'doctor'),
                        value: next.practitionerName,
                      ),
                    ],
                    const SizedBox(height: AppSpacing.sm),
                    AppStatusPill(
                      next.status == 'confirmed'
                          ? strings.confirmed
                          : strings.booked,
                      tone: next.status == 'confirmed'
                          ? AppStatusTone.positive
                          : AppStatusTone.info,
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _WhoReceives extends StatelessWidget {
  const _WhoReceives();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget item(String title, String body) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          portalText(context, title),
          style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(
          portalText(context, body),
          style: text.bodySmall?.copyWith(color: AppColors.inkMuted),
        ),
      ],
    );
    return PortalCard(
      title: portalText(context, 'whoReceivesTitle'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          item('whoClinicalTitle', 'whoClinicalBody'),
          const Divider(height: AppSpacing.lg, color: AppColors.line),
          item('whoLogisticsTitle', 'whoLogisticsBody'),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- profile

/// Figma 49 "Profile, consent and correction requests".
class PatientProfilePage extends StatefulWidget {
  const PatientProfilePage({super.key});

  @override
  State<PatientProfilePage> createState() => _PatientProfilePageState();
}

class _PatientProfilePageState extends State<PatientProfilePage>
    with _ClinicRepository {
  @override
  Widget build(BuildContext context) {
    final scope = _scope(context);
    final repository = repositoryFor(scope.clinicId);
    final key = ValueKey('${scope.clinicId}/${scope.patientId}');
    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeading(
            title: portalText(context, 'profileTitle'),
            introduction: _clinic(context, 'profileIntro', scope.clinicName),
          ),
          const SizedBox(height: AppSpacing.lg),
          _Columns(
            main: [
              PortalProfileSection(
                key: key,
                repository: repository,
                patientId: scope.patientId,
              ),
            ],
            side: [
              PortalRequestsSection(
                key: key,
                repository: repository,
                patientId: scope.patientId,
              ),
              PortalCard(
                title: portalText(context, 'privacySupportTitle'),
                color: AppColors.soft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _clinic(context, 'privacySupportBody', scope.clinicName),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    OutlinedButton.icon(
                      key: const ValueKey('request-records-copy'),
                      onPressed: () async {
                        final sent = await showDataCopyRequestDialog(
                          context,
                          repository: repository,
                        );
                        if (sent && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(reviewText(context, 'requestSent')),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.folder_copy_outlined, size: 18),
                      label: Text(reviewText(context, 'requestRecordsCopy')),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ appointments

/// Figma 21 "My appointments", with change requests (45, 46) tracked
/// beside it. A request never changes the booking until the clinic
/// accepts it.
class PatientAppointmentsPage extends StatefulWidget {
  const PatientAppointmentsPage({
    super.key,
    this.onBook,
    this.onOpenMessages,
    this.visits,
    this.repository,
  });
  final VoidCallback? onBook;
  final VoidCallback? onOpenMessages;

  /// For tests.
  final Stream<List<AppointmentModel>>? visits;
  final PatientPortalRepository? repository;

  @override
  State<PatientAppointmentsPage> createState() =>
      _PatientAppointmentsPageState();
}

class _PatientAppointmentsPageState extends State<PatientAppointmentsPage>
    with _ClinicRepository {
  Stream<List<AppointmentModel>>? _visits;
  String _visitsUser = '';

  static const _closed = {'cancelled', 'no_show', 'completed'};

  @override
  Widget build(BuildContext context) {
    final scope = _scope(context);
    if (_visits == null || _visitsUser != scope.patientId) {
      _visitsUser = scope.patientId;
      _visits =
          widget.visits ??
          context.read<FirebaseFireStore>().streamAppointmentsForUser(
            scope.patientId,
          );
    }
    final repository = widget.repository ?? repositoryFor(scope.clinicId);
    final strings = AppLocalizations.of(context)!;
    return AppPage(
      child: StreamBuilder<List<AppointmentModel>>(
        stream: _visits,
        builder: (context, snapshot) {
          final now = DateTime.now();
          final all = snapshot.data ?? const <AppointmentModel>[];
          final upcoming =
              all
                  .where(
                    (v) =>
                        v.scheduledAt.isAfter(now) &&
                        !_closed.contains(v.status),
                  )
                  .toList()
                ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
          final past = all.where((v) => !upcoming.contains(v)).toList()
            ..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppPageHeading(
                title: portalText(context, 'myAppointmentsTitle'),
                introduction: portalText(context, 'myAppointmentsIntro'),
                actions: [
                  if (widget.onBook != null)
                    FilledButton.icon(
                      onPressed: widget.onBook,
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(strings.bookAppointment),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              if (snapshot.hasError)
                Text(portalText(context, 'loadError'))
              else if (!snapshot.hasData)
                const Center(child: AppSpinner())
              else
                _Columns(
                  main: [
                    if (upcoming.isEmpty)
                      PortalCard(
                        title: portalText(context, 'upcomingVisit'),
                        child: Text(
                          portalText(context, 'noUpcomingVisit'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      )
                    else ...[
                      _NextVisitCard(
                        visit: upcoming.first,
                        clinicId: scope.clinicId,
                      ),
                      if (upcoming.length > 1)
                        _VisitList(
                          title: portalText(context, 'laterVisits'),
                          visits: upcoming.skip(1).toList(),
                          changeable: true,
                          clinicId: scope.clinicId,
                        ),
                    ],
                    _VisitList(
                      title: portalText(context, 'pastVisits'),
                      visits: past.take(20).toList(),
                      onBookAgain: widget.onBook,
                      empty: portalText(context, 'noPastVisits'),
                    ),
                  ],
                  side: [
                    if (scope.clinicId.isNotEmpty)
                      PortalRequestsSection(
                        key: ValueKey('${scope.clinicId}/${scope.patientId}'),
                        repository: repository,
                        patientId: scope.patientId,
                      ),
                    PortalCard(
                      title: portalText(context, 'needHelpTitle'),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _clinic(context, 'needHelpBody', scope.clinicName),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (widget.onOpenMessages != null) ...[
                            const SizedBox(height: AppSpacing.sm),
                            OutlinedButton.icon(
                              onPressed: widget.onOpenMessages,
                              icon: const Icon(
                                Icons.chat_bubble_outline,
                                size: 16,
                              ),
                              label: Text(portalText(context, 'messageClinic')),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

/// What a patient sees for a visit. Staff may never close one, so once its
/// day is over an open visit reads as missed, or as not seen when the
/// patient had checked in. The stored status does not change.
@visibleForTesting
String patientVisitStatus(AppointmentModel visit, DateTime now) {
  if (const {'cancelled', 'no_show', 'completed'}.contains(visit.status)) {
    return visit.status;
  }
  final day = visit.scheduledAt.toLocal();
  if (now.isBefore(DateTime(day.year, day.month, day.day + 1))) {
    return visit.status;
  }
  return visit.arrivalAt == null ? 'no_show' : 'not_seen';
}

String _visitStatus(BuildContext context, String status) {
  final strings = AppLocalizations.of(context)!;
  return switch (status) {
    'confirmed' => strings.confirmed,
    'completed' => strings.completed,
    'cancelled' => strings.cancelled,
    'no_show' => portalText(context, 'statusNoShow'),
    'not_seen' => portalText(context, 'statusNotSeen'),
    _ => strings.booked,
  };
}

AppStatusTone _visitTone(String status) => switch (status) {
  'confirmed' || 'completed' => AppStatusTone.positive,
  'cancelled' || 'no_show' || 'not_seen' => AppStatusTone.neutral,
  _ => AppStatusTone.info,
};

class _DateBlock extends StatelessWidget {
  const _DateBlock({required this.date, this.large = false});
  final DateTime date;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final text = Theme.of(context).textTheme;
    return Container(
      width: large ? 64 : 48,
      padding: EdgeInsets.symmetric(vertical: large ? 10 : 6),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        children: [
          Text(
            DateFormat.MMM(locale).format(date).toUpperCase(),
            style: text.labelSmall?.copyWith(color: AppColors.primary),
          ),
          Text(
            '${date.day}',
            style: (large ? text.headlineSmall : text.titleMedium)?.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _NextVisitCard extends StatelessWidget {
  const _NextVisitCard({required this.visit, this.clinicId = ''});
  final AppointmentModel visit;
  final String clinicId;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    final v = visit;
    final end = v.scheduledAt.add(Duration(minutes: v.durationMinutes));
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: _panel(color: AppColors.soft),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppHeading(
            level: 2,
            child: Text(
              portalText(context, 'upcomingVisit'),
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DateBlock(date: v.scheduledAt, large: true),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DateFormat.yMMMMEEEEd(locale).format(v.scheduledAt),
                      style: text.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${DateFormat.jm(locale).format(v.scheduledAt)} – '
                      '${DateFormat.jm(locale).format(end)}',
                      style: text.bodyMedium?.copyWith(
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
              AppStatusPill(
                _visitStatus(context, v.status),
                tone: _visitTone(v.status),
              ),
            ],
          ),
          const Divider(height: AppSpacing.xl, color: AppColors.softLine),
          if (v.reason.isNotEmpty) ...[
            Text(
              v.reason,
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (v.practitionerName.isNotEmpty)
            AppDetail(
              label: portalText(context, 'doctor'),
              value: v.practitionerName,
            ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              if (VideoJoinButton.shows(v))
                VideoJoinButton(
                  visit: v,
                  clinicId: v.clinicId.isEmpty ? clinicId : v.clinicId,
                  patient: true,
                ),
              PortalVisitChangeButton(visit: v),
            ],
          ),
          Text(
            portalText(context, 'changeRequestNote'),
            style: text.bodySmall?.copyWith(color: AppColors.inkMuted),
          ),
        ],
      ),
    );
  }
}

class _VisitList extends StatelessWidget {
  const _VisitList({
    required this.title,
    required this.visits,
    this.empty,
    this.changeable = false,
    this.clinicId = '',
    this.onBookAgain,
  });

  /// Offered beside a missed or not seen visit.
  final VoidCallback? onBookAgain;
  final String title;
  final List<AppointmentModel> visits;
  final String? empty;
  final bool changeable;
  final String clinicId;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    final now = DateTime.now();
    return PortalCard(
      title: title,
      child: visits.isEmpty
          ? Text(empty ?? '', style: text.bodySmall)
          : Column(
              children: [
                for (final (i, v) in visits.indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      border: i == 0
                          ? null
                          : const Border(
                              top: BorderSide(color: AppColors.line),
                            ),
                    ),
                    child: Row(
                      children: [
                        _DateBlock(date: v.scheduledAt),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                v.reason.isEmpty
                                    ? portalText(context, 'visitSummary')
                                    : v.reason,
                                style: text.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                [
                                  DateFormat.yMMMd(
                                    locale,
                                  ).add_jm().format(v.scheduledAt),
                                  if (v.practitionerName.isNotEmpty)
                                    v.practitionerName,
                                ].join(' · '),
                                style: text.bodySmall?.copyWith(
                                  color: AppColors.inkMuted,
                                ),
                              ),
                              if (v.isVideo) const VideoBadge(),
                              if (onBookAgain != null &&
                                  const {
                                    'no_show',
                                    'not_seen',
                                  }.contains(patientVisitStatus(v, now)))
                                TextButton(
                                  onPressed: onBookAgain,
                                  child: Text(portalText(context, 'bookAgain')),
                                ),
                            ],
                          ),
                        ),
                        AppStatusPill(
                          _visitStatus(context, patientVisitStatus(v, now)),
                          tone: _visitTone(patientVisitStatus(v, now)),
                        ),
                        if (changeable && VideoJoinButton.shows(v))
                          VideoJoinButton(
                            visit: v,
                            clinicId: v.clinicId.isEmpty
                                ? clinicId
                                : v.clinicId,
                            patient: true,
                          ),
                        if (changeable) PortalVisitChangeButton(visit: v),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
