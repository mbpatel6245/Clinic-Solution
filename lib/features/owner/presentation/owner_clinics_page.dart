import 'package:flutter/material.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/owner_dashboard_repository.dart';
import 'owner_console.dart';
import 'owner_overview_page.dart' show OwnerEndDateField, ownerSeconds;
import 'owner_plans_page.dart';

/// Every clinic, and what the owner can do to one: open it, suspend it, give
/// it a plan or its own limits, keep a private note, or delete it.
class OwnerClinicsPage extends StatefulWidget {
  const OwnerClinicsPage({
    super.key,
    required this.console,
    required this.onEnter,
    required this.onCreate,
    required this.onApprove,
    this.features,
    this.billing,
  });
  final OwnerConsole console;

  /// Opens the clinic's own workspace.
  final ValueChanged<String> onEnter;

  /// Adds a new clinic.
  final VoidCallback onCreate;

  /// Approves a clinic that registered itself; [clinics] maps ids to names.
  /// True when it was approved.
  final Future<bool> Function(
    ClinicRequest request,
    Map<String, String> clinics,
  )
  onApprove;

  /// The feature switches shown on one clinic's page.
  final Widget Function(String clinicId)? features;

  /// Test seam for the stored plans.
  final Stream<Map<String, dynamic>>? billing;
  @override
  State<OwnerClinicsPage> createState() => _OwnerClinicsPageState();
}

class _OwnerClinicsPageState extends State<OwnerClinicsPage> {
  String _query = '';
  String get _filter => widget.console.clinicFilter;
  String t(String key) => ownerText(context, key);

  late Future<List<ClinicRequest>> _requests = _loadRequests();
  Future<OwnerStats>? _requestsFor;

  Future<List<ClinicRequest>> _loadRequests() {
    _requestsFor = widget.console.stats;
    return widget.console.repository.clinicRequests();
  }

  /// Asks again whenever the statistics were asked again.
  void _onConsole() {
    if (!identical(_requestsFor, widget.console.stats)) {
      setState(() {
        _requests = _loadRequests();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    widget.console.addListener(_onConsole);
  }

  @override
  void dispose() {
    widget.console.removeListener(_onConsole);
    super.dispose();
  }

  Future<void> _approve(ClinicRequest r) async {
    final stats = await widget.console.stats.then<OwnerStats?>(
      (s) => s,
      onError: (_) => null,
    );
    if (!mounted) return;
    final ok = await widget.onApprove(r, {
      for (final c in stats?.clinics ?? const <OwnerClinicStats>[])
        c.id: c.name,
    });
    if (ok && mounted) widget.console.refresh();
  }

  Future<void> _reject(ClinicRequest r) async {
    final sure = await confirmOwnerAction(
      context,
      title: r.clinicName,
      body: context.tr('team', 'rejectAsk'),
      action: context.tr('team', 'rejectRequest'),
      danger: true,
    );
    if (sure == null || !mounted) return;
    final ok = await runOwnerAction(
      context,
      () => widget.console.repository.run('deleteAccount', {'uid': r.uid}),
      done: 'accountDeleted',
    );
    if (ok && mounted) widget.console.refresh();
  }

  Widget _waiting(BuildContext context) => FutureBuilder<List<ClinicRequest>>(
    future: _requests,
    builder: (context, snap) {
      final items = snap.data ?? const <ClinicRequest>[];
      final failed =
          snap.hasError && snap.connectionState == ConnectionState.done;
      if (items.isEmpty && !failed) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        child: AppSection(
          title: failed
              ? t('requestsTitle')
              : '${t('requestsTitle')} (${items.length})',
          tone: AppPanelTone.highlight,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(failed ? t('err_generic') : t('requestsIntro')),
              if (failed)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: widget.console.refresh,
                    child: Text(t('retry')),
                  ),
                ),
              if (!failed)
                for (final r in items) _request(context, r),
            ],
          ),
        ),
      );
    },
  );

  Widget _request(BuildContext context, ClinicRequest r) {
    final text = Theme.of(context).textTheme;
    return Padding(
      key: ValueKey('request-${r.uid}'),
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.sm,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(r.clinicName, style: text.titleSmall),
              Text(
                [
                  if (r.name.isNotEmpty) r.name,
                  AppRole.fromValue(r.role).displayName,
                  if (r.requestedAt != null) ownerDate(r.requestedAt),
                ].join(' · '),
                style: text.bodySmall,
              ),
              Text(
                [r.email, r.phone].where((v) => v.isNotEmpty).join(' · '),
                style: text.bodySmall,
              ),
            ],
          ),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              FilledButton(
                key: ValueKey('request-approve-${r.uid}'),
                onPressed: () => _approve(r),
                child: Text(context.tr('team', 'approve')),
              ),
              TextButton(
                key: ValueKey('request-reject-${r.uid}'),
                onPressed: () => _reject(r),
                child: Text(context.tr('team', 'rejectRequest')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  bool _matches(OwnerClinicStats c) {
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty &&
        !'${c.name} ${c.code} ${c.id}'.toLowerCase().contains(q)) {
      return false;
    }
    return switch (_filter) {
      'active' => c.active,
      'suspended' => !c.active,
      'paying' => c.mrrPaise > 0,
      'free' => c.mrrPaise == 0,
      _ => true,
    };
  }

  Future<void> _trash(String action, DeletedClinic c) async {
    final purge = action != 'restoreClinic';
    final sure = !purge
        ? const OwnerConfirmation('')
        : await confirmOwnerAction(
            context,
            title: t('purgeTitle').replaceAll('{name}', c.name),
            body: t(action == 'eraseLeftovers' ? 'eraseBody' : 'purgeBody'),
            action: t('purge'),
            field: t('typeName').replaceAll('{name}', c.name),
            mustMatch: c.name,
            danger: true,
          );
    if (sure == null || !mounted) return;
    final ok = await runOwnerAction(
      context,
      () => widget.console.repository.run(action, {
        'clinicId': c.id,
        if (purge) 'confirmName': sure.text,
      }),
      done: purge ? 'purged' : 'restored',
    );
    if (ok && mounted) widget.console.refresh();
  }

  Future<void> _keep(DeletedClinic c) async {
    final ok = await runOwnerAction(
      context,
      () => widget.console.repository.run('keepDeletedClinic', {
        'clinicId': c.id,
        'keep': !c.kept,
      }),
      done: c.kept ? 'recordsReleased' : 'recordsKept',
    );
    if (ok && mounted) widget.console.refresh();
  }

  Future<void> _delete(OwnerClinicStats c) async {
    final done = await deleteClinicFlow(
      context,
      widget.console.repository,
      c.id,
      c.name,
    );
    if (done && mounted) widget.console.refresh();
  }

  /// What the clinic pays, after its plan name.
  String _price(OwnerClinicStats c) => c.mrrPaise > 0
      ? ' (${ownerRupees(c.mrrPaise)} ${t('perMonth')})'
      : c.grantUntil != null
      ? ' (${t('freeGrant')})'
      : '';

  Widget _rowActions(OwnerClinicStats c) {
    if (MediaQuery.sizeOf(context).width < AppBreakpoints.medium) {
      return PopupMenuButton<VoidCallback>(
        key: ValueKey('clinic-menu-${c.id}'),
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: () => widget.console.openClinic(c.id),
            child: Text(context.tr('admin', 'manage')),
          ),
          PopupMenuItem(value: () => _delete(c), child: Text(t('delete'))),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton(
          onPressed: () => widget.console.openClinic(c.id),
          child: Text(context.tr('admin', 'manage')),
        ),
        const SizedBox(width: AppSpacing.xs),
        TextButton(
          key: ValueKey('clinic-delete-${c.id}'),
          style: TextButton.styleFrom(foregroundColor: AppColors.danger),
          onPressed: () => _delete(c),
          child: Text(t('delete')),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.console,
    builder: (context, _) => widget.console.clinicId.isEmpty
        ? OwnerPage(
            console: widget.console,
            title: t('clinicsTitle'),
            intro: t('clinicsIntro'),
            actions: [
              FilledButton.icon(
                key: const Key('owner-new-clinic'),
                onPressed: widget.onCreate,
                icon: const Icon(Icons.add_business_outlined),
                label: Text(context.tr('admin', 'newClinic')),
              ),
            ],
            builder: (context) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _waiting(context),
                OwnerLoader<OwnerStats>(
                  future: widget.console.stats,
                  onRetry: widget.console.refresh,
                  builder: _list,
                ),
              ],
            ),
          )
        : _ClinicDetail(
            key: ValueKey(widget.console.clinicId),
            console: widget.console,
            clinicId: widget.console.clinicId,
            onEnter: widget.onEnter,
            features: widget.features,
            billing: widget.billing,
          ),
  );

  Widget _list(BuildContext context, OwnerStats s) {
    final shown = s.clinics.where(_matches).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    final trash = s.trash.where((c) => !c.withMain).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSection(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('owner-clinic-search'),
                decoration: InputDecoration(
                  labelText: t('searchClinics'),
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final f in const [
                    'all',
                    'active',
                    'suspended',
                    'paying',
                    'free',
                  ])
                    ChoiceChip(
                      label: Text(t('filter_$f')),
                      selected: _filter == f,
                      onSelected: (_) =>
                          setState(() => widget.console.clinicFilter = f),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (shown.isEmpty)
                Text(t(s.clinics.isEmpty ? 'noClinicsYet' : 'noClinics')),
              for (final c in shown)
                ListTile(
                  key: ValueKey('clinic-${c.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(c.name.isEmpty ? c.id : c.name),
                      if (!c.active)
                        AppStatusPill(
                          t('status_suspended'),
                          tone: AppStatusTone.danger,
                        ),
                      if (c.paymentDue)
                        AppStatusPill(
                          t('paymentDue'),
                          tone: AppStatusTone.warning,
                        ),
                      if (c.parentClinicId.isNotEmpty)
                        AppStatusPill(t('branch'), tone: AppStatusTone.neutral),
                    ],
                  ),
                  subtitle: Text(
                    t('clinicLine')
                        .replaceAll('{plan}', c.plan)
                        .replaceAll('{patients}', '${c.patients}')
                        .replaceAll('{staff}', '${c.staff}')
                        .replaceAll('{visits}', '${c.appointments30d}')
                        .replaceAll('{price}', _price(c)),
                  ),
                  trailing: _rowActions(c),
                  onTap: () => widget.console.openClinic(c.id),
                ),
            ],
          ),
        ),
        if (trash.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          AppSection(
            title: t('trashTitle'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t('trashIntro')),
                for (final c in trash)
                  Padding(
                    key: ValueKey('trash-${c.id}'),
                    padding: const EdgeInsets.only(top: AppSpacing.md),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpacing.md,
                      runSpacing: AppSpacing.sm,
                      children: [
                        Text(
                          [
                            '${c.name} · ${ownerDate(c.deletedAt)}',
                            if (c.kept)
                              t('keptNote')
                            else if (c.eraseAt != null)
                              t(
                                'erasedOn',
                              ).replaceAll('{date}', ownerDate(c.eraseAt)),
                          ].join('\n'),
                        ),
                        Wrap(
                          spacing: AppSpacing.sm,
                          children: [
                            OutlinedButton(
                              onPressed: () => _trash('restoreClinic', c),
                              child: Text(t('restore')),
                            ),
                            if (c.kept || c.eraseAt != null)
                              TextButton(
                                key: ValueKey('keep-${c.id}'),
                                onPressed: () => _keep(c),
                                child: Text(
                                  t(c.kept ? 'releaseRecords' : 'keepRecords'),
                                ),
                              ),
                            TextButton(
                              key: ValueKey('purge-${c.id}'),
                              style: TextButton.styleFrom(
                                foregroundColor: AppColors.danger,
                              ),
                              onPressed: () => _trash('purgeClinic', c),
                              child: Text(t('purge')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (s.leftovers.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          AppSection(
            title: t('leftoverTitle'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t('leftoverIntro')),
                for (final c in s.leftovers)
                  Padding(
                    key: ValueKey('leftover-${c.id}'),
                    padding: const EdgeInsets.only(top: AppSpacing.md),
                    child: Row(
                      children: [
                        Expanded(child: Text(c.name)),
                        const SizedBox(width: AppSpacing.sm),
                        TextButton(
                          key: ValueKey('erase-${c.id}'),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.danger,
                          ),
                          onPressed: () => _trash('eraseLeftovers', c),
                          child: Text(t('erase')),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ClinicDetail extends StatefulWidget {
  const _ClinicDetail({
    super.key,
    required this.console,
    required this.clinicId,
    required this.onEnter,
    this.features,
    this.billing,
  });
  final OwnerConsole console;
  final String clinicId;
  final ValueChanged<String> onEnter;
  final Widget Function(String clinicId)? features;
  final Stream<Map<String, dynamic>>? billing;
  @override
  State<_ClinicDetail> createState() => _ClinicDetailState();
}

class _ClinicDetailState extends State<_ClinicDetail> {
  late Future<Map<String, dynamic>> _detail = _load();
  final _note = TextEditingController();
  String _savedNote = '';
  String t(String key) => ownerText(context, key);
  OwnerDashboardRepository get _repo => widget.console.repository;

  Future<Map<String, dynamic>> _load() async {
    final d = await _repo.run('clinicDetail', {'clinicId': widget.clinicId});
    final stored = '${d['note'] ?? ''}';
    // A reload must not wipe a note that is still being typed.
    if (mounted && _note.text == _savedNote) _note.text = stored;
    _savedNote = stored;
    return d;
  }

  void _reload() {
    // Leaving this clinic also notifies; there is nothing left to load then.
    if (widget.console.clinicId != widget.clinicId) return;
    setState(() {
      _detail = _load();
    });
  }

  @override
  void initState() {
    super.initState();
    widget.console.addListener(_reload);
  }

  @override
  void dispose() {
    widget.console.removeListener(_reload);
    _note.dispose();
    super.dispose();
  }

  Future<void> _run(String action, [Map<String, Object?>? input]) async {
    final ok = await runOwnerAction(
      context,
      () => _repo.run(action, {'clinicId': widget.clinicId, ...?input}),
    );
    if (ok && mounted) widget.console.refresh();
  }

  Future<void> _setActive(String name, bool active) async {
    final sure = await confirmOwnerAction(
      context,
      title: t(
        active ? 'reactivateTitle' : 'suspendTitle',
      ).replaceAll('{name}', name),
      body: t(active ? 'reactivateBody' : 'suspendBody'),
      action: t(active ? 'reactivate' : 'suspend'),
      field: active ? null : t('reason'),
    );
    if (sure == null || !mounted) return;
    await _run('setClinicActive', {'active': active, 'reason': sure.text});
  }

  Future<void> _delete(String name) async {
    if (await deleteClinicFlow(context, _repo, widget.clinicId, name)) {
      widget.console.openClinic('');
      widget.console.refresh();
    }
  }

  Future<void> _grant(Map d) async {
    final input = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _GrantDialog(
        current: d['override'] as Map?,
        billing: widget.billing ?? watchBillingSettings(),
      ),
    );
    if (input != null && mounted) await _run('setPlanOverride', input);
  }

  @override
  Widget build(BuildContext context) => AppPage(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => widget.console.openClinic(''),
            icon: const Icon(Icons.arrow_back, size: 18),
            label: Text(t('clinicsTitle')),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        OwnerLoader<Map<String, dynamic>>(
          future: _detail,
          onRetry: _reload,
          builder: _body,
        ),
      ],
    ),
  );

  Widget _body(BuildContext context, Map<String, dynamic> d) {
    final name = '${d['name']}', active = d['active'] == true;
    final reason = '${d['suspend_reason'] ?? ''}';
    final team = (d['team'] as List? ?? const []).cast<Map>();
    final payments = (d['payments'] as List? ?? const []).cast<Map>();
    final branches = (d['branches'] as List? ?? const []).cast<Map>();
    final muted = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPageHeading(
          title: name,
          introduction: [
            for (final key in const ['code', 'phone', 'address'])
              if ('${d[key] ?? ''}'.isNotEmpty) '${d[key]}',
            '${t('since')} ${ownerDate(DateTime.tryParse('${d['created_at']}'))}',
          ].join(' · '),
          actions: [
            FilledButton(
              key: const Key('owner-enter-clinic'),
              onPressed: () => widget.onEnter(widget.clinicId),
              child: Text(t('enter')),
            ),
            OutlinedButton(
              key: const Key('owner-suspend-clinic'),
              onPressed: () => _setActive(name, !active),
              child: Text(t(active ? 'suspend' : 'reactivate')),
            ),
            TextButton(
              key: const Key('owner-delete-clinic'),
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () => _delete(name),
              child: Text(t('delete')),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Text(t('enterNote'), style: muted),
        if (!active) ...[
          const SizedBox(height: AppSpacing.md),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppStatusPill(
              reason.isEmpty
                  ? t('status_suspended')
                  : '${t('status_suspended')}: $reason',
              tone: AppStatusTone.danger,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        ResponsiveGrid(
          minimumItemWidth: 420,
          compactMinimumItemWidth: 280,
          children: [
            _plan(d),
            AppSection(
              title: t('privateNote'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LabelledField(
                    label: t('privateNote'),
                    child: TextField(
                      key: const Key('owner-note'),
                      controller: _note,
                      maxLines: 5,
                      minLines: 3,
                      maxLength: 4000,
                      decoration: InputDecoration(hintText: t('noteHint')),
                    ),
                  ),
                  OutlinedButton(
                    key: const Key('owner-note-save'),
                    onPressed: () =>
                        _run('saveClinicNote', {'note': _note.text}),
                    child: Text(t('save')),
                  ),
                ],
              ),
            ),
            AppSection(
              title: '${t('team')} (${team.length})',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (team.isEmpty) Text(t('noTeam')),
                  for (final m in team)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${m['name']}'.isEmpty
                            ? '${m['email']}'
                            : '${m['name']}',
                      ),
                      subtitle: Text(
                        [
                          (m['roles'] as List? ?? const [])
                              .map((r) => AppRole.fromValue('$r').displayName)
                              .toSet()
                              .join(', '),
                          if ('${m['email']}'.isNotEmpty) '${m['email']}',
                          if ('${m['phone']}'.isNotEmpty) '${m['phone']}',
                        ].join(' · '),
                      ),
                    ),
                ],
              ),
            ),
            AppSection(
              title: t('payments'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (payments.isEmpty) Text(t('noPayments')),
                  for (final p in payments)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(ownerRupees(p['amount_paise'] as num? ?? 0)),
                      subtitle: Text('${p['plan_name'] ?? ''}'),
                      trailing: Text(
                        ownerDate(DateTime.tryParse('${p['received_at']}')),
                      ),
                    ),
                ],
              ),
            ),
            if (branches.isNotEmpty)
              AppSection(
                title: t('branches'),
                child: Column(
                  children: [
                    for (final b in branches)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${b['name']}'),
                        trailing: b['active'] == true
                            ? null
                            : AppStatusPill(
                                t('status_suspended'),
                                tone: AppStatusTone.neutral,
                              ),
                        onTap: () => widget.console.openClinic('${b['id']}'),
                      ),
                  ],
                ),
              ),
          ],
        ),
        if (widget.features case final features?) ...[
          const SizedBox(height: AppSpacing.md),
          features(widget.clinicId),
        ],
      ],
    );
  }

  Widget _plan(Map<String, dynamic> d) {
    final plan = d['plan'] as Map? ?? const {};
    final sub = d['subscription'] as Map?;
    final grant = d['override'] as Map?;
    final limits = plan['limits'] as Map? ?? const {};
    final branch = '${d['parent_clinic_id'] ?? ''}'.isNotEmpty;
    DateTime? seconds(Object? v) => v is num && v > 0
        ? DateTime.fromMillisecondsSinceEpoch(v.toInt() * 1000)
        : null;
    final end = seconds(grant?['until']);
    return AppSection(
      title: t('plan'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppHeading(
            level: 2,
            child: Text(
              '${plan['name'] ?? ''}'.isEmpty ? t('noPlan') : '${plan['name']}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          if (sub != null)
            Text(
              [
                ownerRupees(sub['amount_paise'] as num? ?? 0),
                t(sub['interval'] == 'yearly' ? 'yearly' : 'monthly'),
                '${sub['status']}',
                if (seconds(sub['current_end']) case final next?)
                  '${t(sub['cancel_at_cycle_end'] == true ? 'ends' : 'renews')} ${ownerDate(next)}',
              ].join(' · '),
            ),
          if (grant != null)
            Text(
              [
                t('givenByYou'),
                end == null ? t('noEndDate') : '${t('ends')} ${ownerDate(end)}',
                if ('${grant['note'] ?? ''}'.isNotEmpty) '${grant['note']}',
              ].join(' · '),
            ),
          const SizedBox(height: AppSpacing.sm),
          for (final key in planLimitKeys)
            Text('${t('limit_$key')}: ${limits[key] ?? t('unlimited')}'),
          const SizedBox(height: AppSpacing.md),
          if (branch)
            Text(t('err_branch-uses-main-plan'))
          else
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                FilledButton.tonal(
                  key: const Key('owner-grant'),
                  onPressed: () => _grant(d),
                  child: Text(t(grant == null ? 'givePlan' : 'changeGrant')),
                ),
                if (grant != null)
                  TextButton(
                    onPressed: () => _run('setPlanOverride'),
                    child: Text(t('removeGrant')),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _GrantDialog extends StatefulWidget {
  const _GrantDialog({required this.billing, this.current});
  final Stream<Map<String, dynamic>> billing;
  final Map? current;
  @override
  State<_GrantDialog> createState() => _GrantDialogState();
}

class _GrantDialogState extends State<_GrantDialog> {
  late String _plan = '${widget.current?['plan_code'] ?? ''}';
  late DateTime? _until = switch (widget.current?['until']) {
    final num v when v > 0 => DateTime.fromMillisecondsSinceEpoch(
      v.toInt() * 1000,
    ),
    _ => null,
  };
  late final _note = TextEditingController(
    text: '${widget.current?['note'] ?? ''}',
  );
  late final _limits = {
    for (final key in planLimitKeys)
      key: TextEditingController(
        text: '${(widget.current?['limits'] as Map?)?[key] ?? ''}',
      ),
  };

  @override
  void dispose() {
    _note.dispose();
    for (final c in _limits.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => ownerText(context, key);
    return AlertDialog(
      title: Text(t('givePlan')),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t('grantBody')),
              const SizedBox(height: AppSpacing.md),
              StreamBuilder<Map<String, dynamic>>(
                stream: widget.billing,
                builder: (context, snap) {
                  final plans = ownerPlans(snap.data);
                  return DropdownButtonFormField<String>(
                    key: ValueKey('grant-plan-${plans.length}'),
                    initialValue: plans.any((p) => p.$1 == _plan) ? _plan : '',
                    decoration: InputDecoration(labelText: t('plan')),
                    items: [
                      DropdownMenuItem(value: '', child: Text(t('keepPlan'))),
                      for (final (code, plan) in plans)
                        if (code != 'free')
                          DropdownMenuItem(
                            value: code,
                            child: Text(planTitle(context, code, plan)),
                          ),
                    ],
                    onChanged: (v) => setState(() => _plan = v ?? ''),
                  );
                },
              ),
              OwnerEndDateField(
                value: _until,
                onChanged: (v) => setState(() => _until = v),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(t('ownLimits')),
              const SizedBox(height: AppSpacing.sm),
              PlanLimitFields(controllers: _limits, emptyHint: t('planLimit')),
              TextField(
                controller: _note,
                maxLength: 300,
                decoration: InputDecoration(labelText: t('grantNote')),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('cancel')),
        ),
        ListenableBuilder(
          listenable: Listenable.merge(_limits.values.toList()),
          builder: (context, _) {
            final typed = {
              for (final e in _limits.entries)
                e.key: ?int.tryParse(e.value.text),
            };
            return FilledButton(
              key: const Key('grant-save'),
              onPressed: _plan.isEmpty && typed.isEmpty
                  ? null
                  : () => Navigator.pop(context, <String, Object?>{
                      'planCode': _plan,
                      'limits': typed,
                      'until': ownerSeconds(_until),
                      'note': _note.text.trim(),
                    }),
              child: Text(t('save')),
            );
          },
        ),
      ],
    );
  }
}
