import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/platform/scoped_clinic_callable.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../../video_consult/data/video_fee_repository.dart';
import '../../video_consult/presentation/video_fee_owner.dart';
import '../data/owner_dashboard_repository.dart';
import '../data/paid_services_repository.dart';
import '../../ai_credits/data/ai_credits_repository.dart';
import 'ai_credits_owner_section.dart';
import 'paid_services_section.dart';

/// Platform-wide numbers for the product owner: totals, a row per clinic
/// with plan and usage, and open account deletion requests.
class OwnerDashboard extends StatefulWidget {
  const OwnerDashboard({
    super.key,
    this.repository,
    this.videoFeeSettings,
    this.paidServices,
    this.aiCredits,
  });

  final OwnerDashboardRepository? repository;

  /// Test seam for the paid video consult settings.
  final Stream<VideoFeeSettings>? videoFeeSettings;

  /// Test seam for the paid-service settings.
  final PaidServicesRepository? paidServices;

  /// Test seam for the AI credit settings.
  final AiCreditsRepository? aiCredits;

  @override
  State<OwnerDashboard> createState() => _OwnerDashboardState();
}

class _OwnerDashboardState extends State<OwnerDashboard> {
  late final OwnerDashboardRepository _repo =
      widget.repository ?? OwnerDashboardRepository();
  late Future<OwnerStats> _stats = _repo.stats();

  void _refresh() => setState(() => _stats = _repo.stats());

  String _money(num v) =>
      NumberFormat.simpleCurrency(name: 'INR', decimalDigits: 0).format(v);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSection(
          title: context.tr('owner', 'title'),
          trailing: IconButton(
            key: const Key('owner-refresh'),
            tooltip: context.tr('owner', 'refresh'),
            icon: const Icon(Icons.refresh),
            onPressed: _refresh,
          ),
          child: FutureBuilder<OwnerStats>(
            future: _stats,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.all(AppSpacing.lg),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snap.hasError || !snap.hasData) {
                final denied =
                    snap.error is ClinicCallableFailure &&
                    (snap.error as ClinicCallableFailure).code ==
                        'permission-denied';
                return Text(
                  context.tr('owner', denied ? 'notOwner' : 'loadFailed'),
                );
              }
              return _body(context, snap.data!);
            },
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        OwnerPaidServicesSection(
          stats: _stats,
          repository: widget.paidServices,
        ),
        const SizedBox(height: AppSpacing.lg),
        OwnerAiCreditsSection(
          stats: _stats,
          owner: _repo,
          repository: widget.aiCredits,
          onChanged: _refresh,
        ),
        const SizedBox(height: AppSpacing.lg),
        OwnerVideoFeesSection(
          stats: _stats,
          repository: _repo,
          onChanged: _refresh,
          settings: widget.videoFeeSettings,
        ),
        const SizedBox(height: AppSpacing.lg),
        _DeletionRequests(repository: _repo, onChanged: _refresh),
      ],
    );
  }

  Widget _body(BuildContext context, OwnerStats s) {
    String n(String k) => NumberFormat.decimalPattern().format(s.total(k));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppMetricGrid(
          minimumItemWidth: 190,
          children: [
            AppMetricCard(
              label: context.tr('owner', 'patients'),
              value: n('patients'),
              icon: Icons.people_outline,
            ),
            AppMetricCard(
              label: context.tr('owner', 'staff'),
              value: n('staff'),
              icon: Icons.badge_outlined,
            ),
            AppMetricCard(
              label: context.tr('owner', 'appointments30d'),
              value: n('appointments_30d'),
              icon: Icons.event_available_outlined,
            ),
            AppMetricCard(
              label: context.tr('owner', 'webRequests'),
              value: n('web_requests_open'),
              icon: Icons.public,
            ),
            AppMetricCard(
              label: context.tr('owner', 'invoiced30d'),
              value: _money(s.total('invoiced_30d')),
              icon: Icons.receipt_long_outlined,
            ),
            AppMetricCard(
              label: context.tr('owner', 'collected30d'),
              value: _money(s.total('collected_30d')),
              icon: Icons.payments_outlined,
            ),
            AppMetricCard(
              label: context.tr('owner', 'recordsThisMonth'),
              value: n('records_this_month'),
              icon: Icons.description_outlined,
            ),
            AppMetricCard(
              label: context.tr('owner', 'pendingSignups'),
              value: n('pending_signups'),
              icon: Icons.how_to_reg_outlined,
              caption: context.tr('owner', 'pendingSignupsHint'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        if (s.clinics.isEmpty)
          Text(context.tr('owner', 'noClinics'))
        else if (AdaptiveTheme.isCompact(context))
          // Phones: one card per clinic instead of an 11-column table.
          Column(
            key: const Key('owner-clinic-cards'),
            children: [
              for (final c in s.clinics)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: _card(context, c),
                ),
            ],
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              key: const Key('owner-clinic-table'),
              columnSpacing: AppSpacing.lg,
              columns: [
                for (final k in const [
                  'clinic',
                  'plan',
                  'usage',
                  'patients',
                  'staff',
                  'appointments30d',
                  'upcoming',
                  'webRequests',
                  'invoiced30d',
                  'collected30d',
                  'published',
                ])
                  DataColumn(
                    label: Text(context.tr('owner', k)),
                    numeric: !const {
                      'clinic',
                      'plan',
                      'usage',
                      'published',
                    }.contains(k),
                  ),
              ],
              rows: [for (final c in s.clinics) _row(context, c)],
            ),
          ),
      ],
    );
  }

  Widget _card(BuildContext context, OwnerClinicStats c) {
    final text = Theme.of(context).textTheme;
    final usage = c.recordLimit == null
        ? '${c.recordsThisMonth}'
        : '${c.recordsThisMonth} / ${c.recordLimit}';
    Widget stat(String key, String value) => SizedBox(
      width: 96,
      child: AppDetail(label: context.tr('owner', key), value: value),
    );
    return AppSection(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  c.name.isEmpty ? c.id : c.name,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Icon(
                c.published ? Icons.public : Icons.public_off_outlined,
                size: 18,
                color: c.published ? AppColors.primary : AppColors.inkMuted,
                semanticLabel: context.tr('owner', 'published'),
              ),
            ],
          ),
          Text(
            [
              if (c.code.isNotEmpty) c.code,
              c.planStatus == 'none' || c.planStatus.isEmpty
                  ? c.plan
                  : '${c.plan} (${c.planStatus})',
              if (!c.active) context.tr('owner', 'inactive'),
            ].join(' · '),
            style: text.bodySmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              stat('usage', usage),
              stat('patients', '${c.patients}'),
              stat('staff', '${c.staff}'),
              stat('appointments30d', '${c.appointments30d}'),
              stat('upcoming', '${c.upcoming}'),
              stat('webRequests', '${c.webRequestsOpen}'),
              stat('invoiced30d', _money(c.invoiced30d)),
              stat('collected30d', _money(c.collected30d)),
            ],
          ),
        ],
      ),
    );
  }

  DataRow _row(BuildContext context, OwnerClinicStats c) {
    final usage = c.recordLimit == null
        ? '${c.recordsThisMonth}'
        : '${c.recordsThisMonth} / ${c.recordLimit}';
    return DataRow(
      cells: [
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(c.name.isEmpty ? c.id : c.name),
              Text(
                [
                  if (c.code.isNotEmpty) c.code,
                  if (!c.active) context.tr('owner', 'inactive'),
                ].join(' · '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        DataCell(
          Text(
            c.planStatus == 'none' || c.planStatus.isEmpty
                ? c.plan
                : '${c.plan} (${c.planStatus})',
          ),
        ),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(usage),
              if (c.usage != null) ...[
                const SizedBox(width: AppSpacing.sm),
                SizedBox(
                  width: 48,
                  child: LinearProgressIndicator(value: c.usage),
                ),
              ],
            ],
          ),
        ),
        DataCell(Text('${c.patients}')),
        DataCell(Text('${c.staff}')),
        DataCell(Text('${c.appointments30d}')),
        DataCell(Text('${c.upcoming}')),
        DataCell(Text('${c.webRequestsOpen}')),
        DataCell(Text(_money(c.invoiced30d))),
        DataCell(Text(_money(c.collected30d))),
        DataCell(
          Icon(
            c.published ? Icons.check_circle_outline : Icons.remove,
            size: 18,
            semanticLabel: context.tr('owner', c.published ? 'yes' : 'no'),
          ),
        ),
      ],
    );
  }
}

class _DeletionRequests extends StatelessWidget {
  const _DeletionRequests({required this.repository, required this.onChanged});

  final OwnerDashboardRepository repository;
  final VoidCallback onChanged;

  Future<void> _close(BuildContext context, DeletionRequest r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('owner', 'markDoneTitle')),
        content: Text(context.tr('owner', 'markDoneBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('owner', 'cancel')),
          ),
          FilledButton(
            key: const Key('owner-confirm-done'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('owner', 'markDone')),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final failed = context.tr('owner', 'markDoneFailed');
    try {
      await repository.closeDeletion(r.uid);
      onChanged();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppSection(
      title: context.tr('owner', 'deletionRequests'),
      child: StreamBuilder<List<DeletionRequest>>(
        stream: repository.deletionRequests(),
        builder: (context, snap) {
          if (snap.hasError) return Text(context.tr('owner', 'loadFailed'));
          if (!snap.hasData) return const LinearProgressIndicator();
          final items = snap.data!;
          if (items.isEmpty) return Text(context.tr('owner', 'noDeletions'));
          final date = DateFormat.yMMMd();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tr('owner', 'deletionHint'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              for (final r in items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person_remove_outlined),
                  title: Text(r.email.isEmpty ? r.uid : r.email),
                  subtitle: Text(
                    [
                      if (r.role.isNotEmpty) r.role,
                      if (r.requestedAt != null) date.format(r.requestedAt!),
                      if (r.reason.isNotEmpty) r.reason,
                    ].join(' · '),
                  ),
                  trailing: OutlinedButton(
                    key: Key('owner-done-${r.uid}'),
                    onPressed: () => _close(context, r),
                    child: Text(context.tr('owner', 'markDone')),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
