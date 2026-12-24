import 'package:flutter/material.dart';

import '../../../core/design/app_theme.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/branches_repository.dart';

String branchText(BuildContext context, String key) =>
    context.tr('branches', key);

/// Clinic settings: the clinic's locations against its plan.
///
/// On a main clinic, administrators see their branches, open a new one while
/// the plan has room, and archive or restore one. On a branch, it says which
/// clinic's plan it shares. The server decides every limit.
class ClinicBranchesSection extends StatefulWidget {
  const ClinicBranchesSection({
    super.key,
    required this.clinic,
    required this.memberClinicIds,
    required this.onSwitch,
    this.repository,
  });

  final ClinicProfile clinic;

  /// Clinics the signed-in person works at, so only those offer "Switch".
  final List<String> memberClinicIds;
  final Future<void> Function(String clinicId) onSwitch;
  final BranchesRepository? repository;

  @override
  State<ClinicBranchesSection> createState() => _ClinicBranchesSectionState();
}

class _ClinicBranchesSectionState extends State<ClinicBranchesSection> {
  late final BranchesRepository _repo =
      widget.repository ?? BranchesRepository(widget.clinic.id);
  late final Stream<List<ClinicProfile>> _branches = _repo.branches();
  LocationStatus? _status;
  bool _busy = false;
  String _message = '';

  String _t(String key) => branchText(context, key);

  @override
  void initState() {
    super.initState();
    if (!widget.clinic.isBranch) _refresh();
  }

  Future<void> _refresh() async {
    try {
      final status = await _repo.status();
      if (mounted) setState(() => _status = status);
    } on BranchFailure catch (e) {
      if (mounted) setState(() => _message = _t(e.key));
    }
  }

  Future<void> _act(Future<void> Function() action, String done) async {
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      await action();
      if (mounted) setState(() => _message = done);
    } on BranchFailure catch (e) {
      if (mounted) setState(() => _message = _t(e.key));
    } finally {
      await _refresh();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final operationId = _repo.newOperationId();
    final input = await showDialog<(String, String, String)>(
      context: context,
      builder: (_) => _AddBranchDialog(t: _t),
    );
    if (input == null || !mounted) return;
    await _act(
      () => _repo.create(
        operationId: operationId,
        name: input.$1,
        address: input.$2,
        phone: input.$3,
      ),
      _t('added'),
    );
  }

  Future<void> _archive(ClinicProfile branch) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t('archiveTitle').replaceAll('{name}', branch.name)),
        content: Text(_t('archiveBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_t('archive')),
          ),
        ],
      ),
    );
    if (sure == true) {
      await _act(() => _repo.archive(branch.id), _t('archived'));
    }
  }

  String _usageLine(LocationStatus s) => s.limit == null
      ? _t('usedNoLimit').replaceAll('{used}', '${s.used}')
      : _t(
          'usedOfLimit',
        ).replaceAll('{used}', '${s.used}').replaceAll('{limit}', '${s.limit}');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clinic = widget.clinic;
    if (clinic.isBranch) {
      return AppSection(
        title: _t('title'),
        child: Text(
          _t('branchOf').replaceAll(
            '{main}',
            clinic.parentClinicName.isEmpty
                ? _t('mainClinic')
                : clinic.parentClinicName,
          ),
        ),
      );
    }
    final status = _status;
    return AppSection(
      title: _t('title'),
      trailing: FilledButton.icon(
        onPressed: _busy || status == null || !status.canAdd ? null : _add,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: Text(_t('add')),
      ),
      child: StreamBuilder<List<ClinicProfile>>(
        stream: _branches,
        builder: (context, snap) {
          final branches = snap.data ?? const <ClinicProfile>[];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_t('intro'), style: theme.textTheme.bodyMedium),
              const SizedBox(height: AppSpacing.sm),
              if (status != null) ...[
                Text(_usageLine(status), style: theme.textTheme.titleSmall),
                if (status.overLimit)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      _t('overLimit'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  )
                else if (!status.canAdd)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      _t('upgradeHint'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
              const SizedBox(height: AppSpacing.md),
              _LocationTile(
                name: clinic.name,
                detail: clinic.address,
                badge: _t('main'),
              ),
              for (final b in branches)
                _LocationTile(
                  name: b.name,
                  detail: b.address,
                  badge: b.active ? _t('branch') : _t('archivedBadge'),
                  muted: !b.active,
                  actions: [
                    if (b.active && widget.memberClinicIds.contains(b.id))
                      OutlinedButton(
                        onPressed: _busy ? null : () => widget.onSwitch(b.id),
                        child: Text(_t('switchTo')),
                      ),
                    if (b.active)
                      TextButton(
                        onPressed: _busy ? null : () => _archive(b),
                        child: Text(_t('archive')),
                      )
                    else
                      TextButton(
                        onPressed: _busy || status?.canAdd != true
                            ? null
                            : () => _act(
                                () => _repo.restore(b.id),
                                _t('restored'),
                              ),
                        child: Text(_t('restore')),
                      ),
                  ],
                ),
              if (branches.isEmpty)
                Text(_t('none'), style: theme.textTheme.bodySmall),
              const SizedBox(height: AppSpacing.sm),
              Text(_t('shared'), style: theme.textTheme.bodySmall),
              if (_message.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Text(_message),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _LocationTile extends StatelessWidget {
  const _LocationTile({
    required this.name,
    required this.detail,
    required this.badge,
    this.muted = false,
    this.actions = const [],
  });
  final String name, detail, badge;
  final bool muted;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: muted ? AppColors.canvas : AppColors.surface,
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
            constraints: const BoxConstraints(minWidth: 180, maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    AppHeading(
                      level: 2,
                      child: Text(
                        name,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: muted ? AppColors.inkMuted : null,
                        ),
                      ),
                    ),
                    Text(
                      badge,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: muted ? AppColors.inkMuted : AppColors.primary,
                      ),
                    ),
                  ],
                ),
                if (detail.isNotEmpty)
                  Text(detail, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          if (actions.isNotEmpty)
            Wrap(spacing: AppSpacing.sm, children: actions),
        ],
      ),
    );
  }
}

class _AddBranchDialog extends StatefulWidget {
  const _AddBranchDialog({required this.t});
  final String Function(String) t;
  @override
  State<_AddBranchDialog> createState() => _AddBranchDialogState();
}

class _AddBranchDialogState extends State<_AddBranchDialog> {
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _phone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    final ok = _name.text.trim().length >= 2;
    return AlertDialog(
      title: Text(t('addTitle')),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              maxLength: 80,
              decoration: InputDecoration(
                labelText: t('name'),
                helperText: t('nameHelp'),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _address,
              maxLength: 240,
              decoration: InputDecoration(labelText: t('address')),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: _phone,
              maxLength: 20,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: t('phone')),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('cancel')),
        ),
        FilledButton(
          onPressed: ok
              ? () => Navigator.pop(context, (
                  _name.text.trim(),
                  _address.text.trim(),
                  _phone.text.trim(),
                ))
              : null,
          child: Text(t('addConfirm')),
        ),
      ],
    );
  }
}
