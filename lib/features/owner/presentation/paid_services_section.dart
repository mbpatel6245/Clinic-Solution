import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/owner_dashboard_repository.dart';
import '../data/paid_services_repository.dart';

const _icons = <String, IconData>{
  'whatsapp': Icons.chat_outlined,
  'sms': Icons.sms_outlined,
  'email': Icons.email_outlined,
  'ai': Icons.auto_awesome_outlined,
  'video': Icons.videocam_outlined,
  'invoice_payments': Icons.payments_outlined,
};

/// Paid services page: one place to switch every paid service on or off for all
/// clinics, cap what one clinic may use each month, and stop a service for
/// chosen clinics. The server enforces all of it (paid_services.ts).
class OwnerPaidServicesSection extends StatefulWidget {
  const OwnerPaidServicesSection({
    super.key,
    required this.stats,
    this.repository,
  });

  final Future<OwnerStats> stats;
  final PaidServicesRepository? repository;

  @override
  State<OwnerPaidServicesSection> createState() =>
      _OwnerPaidServicesSectionState();
}

class _OwnerPaidServicesSectionState extends State<OwnerPaidServicesSection> {
  late final PaidServicesRepository _repo =
      widget.repository ?? PaidServicesRepository();
  StreamSubscription<Map<String, dynamic>?>? _paidSub, _notifySub;
  Map<String, dynamic>? _paid, _notify;
  bool _paidLoaded = false, _notifyLoaded = false, _failed = false;
  bool _busy = false;

  String t(String key) => context.tr('paidServices', key);

  @override
  void initState() {
    super.initState();
    _paidSub = _repo.paidSettings().listen(
      (v) => setState(() {
        _paid = v;
        _paidLoaded = true;
      }),
      onError: (_) => setState(() => _failed = true),
    );
    _notifySub = _repo.notificationSettings().listen(
      (v) => setState(() {
        _notify = v;
        _notifyLoaded = true;
      }),
      onError: (_) => setState(() => _failed = true),
    );
  }

  @override
  void dispose() {
    _paidSub?.cancel();
    _notifySub?.cancel();
    super.dispose();
  }

  PaidServiceSettings get _settings =>
      PaidServiceSettings.fromMaps(_paid, _notify);

  Future<void> _run(Future<void> Function() save) async {
    setState(() => _busy = true);
    try {
      await save();
      if (mounted) _snack('saved');
    } catch (_) {
      if (mounted) _snack('saveFailed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String key) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(t(key))));

  Future<void> _saveRule(String key, PaidServiceRule rule) {
    final rules = Map<String, PaidServiceRule>.of(_settings.rules)
      ..[key] = rule;
    return _run(() => _repo.saveRules(rules));
  }

  Future<void> _toggle(String key, bool on) {
    final s = _settings;
    if (paidMessageServices.contains(key)) {
      return _run(
        () => _repo.saveChannels(Map<String, bool>.of(s.channels)..[key] = on),
      );
    }
    return _saveRule(key, s.rule(key).copyWith(enabled: on));
  }

  Future<void> _editLimit(String key) async {
    final rule = _settings.rule(key);
    final value = await showDialog<int>(
      context: context,
      builder: (_) => _LimitDialog(
        title: '${t('limitTitle')} · ${t('name_$key')}',
        initial: rule.monthlyLimit,
      ),
    );
    if (value == null || !mounted) return;
    await _saveRule(key, rule.copyWith(monthlyLimit: value));
  }

  Future<void> _chooseClinics(
    String key,
    List<OwnerClinicStats> clinics,
  ) async {
    final rule = _settings.rule(key);
    final blocked = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _ClinicsDialog(
        title: '${t('clinicsTitle')} · ${t('name_$key')}',
        service: key,
        clinics: clinics,
        blocked: rule.blocked,
      ),
    );
    if (blocked == null || !mounted) return;
    await _saveRule(key, rule.copyWith(blocked: blocked));
  }

  @override
  Widget build(BuildContext context) => AppSection(
    key: const Key('owner-paid-services'),
    title: t('title'),
    child: _failed
        ? Text(t('loadFailed'))
        : !(_paidLoaded && _notifyLoaded)
        ? const Padding(
            padding: EdgeInsets.all(AppSpacing.lg),
            child: Center(child: CircularProgressIndicator()),
          )
        : FutureBuilder<OwnerStats>(
            future: widget.stats,
            builder: (context, snap) {
              final stats = snap.data;
              final settings = _settings;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(t('intro')),
                  const SizedBox(height: AppSpacing.md),
                  for (final key in paidServiceKeys) ...[
                    _tile(context, key, settings, stats),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  Text(
                    t('footnote'),
                    style: const TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: AppFontSize.label,
                    ),
                  ),
                ],
              );
            },
          ),
  );

  Widget _tile(
    BuildContext context,
    String key,
    PaidServiceSettings settings,
    OwnerStats? stats,
  ) {
    final rule = settings.rule(key);
    final on = settings.isOn(key);
    final configured = stats?.paidConfigured[key] ?? true;
    final used = stats?.paidUsage[key] ?? 0;
    final number = NumberFormat.decimalPattern();
    final clinics = stats?.clinics ?? const <OwnerClinicStats>[];
    return DecoratedBox(
      key: ValueKey('paid-$key'),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(_icons[key]),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t('name_$key'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        t('cost_$key'),
                        style: const TextStyle(
                          color: AppColors.inkMuted,
                          fontSize: AppFontSize.label,
                        ),
                      ),
                    ],
                  ),
                ),
                Semantics(
                  label: t('name_$key'),
                  child: Switch(
                    key: ValueKey('paid-$key-switch'),
                    value: on,
                    onChanged: _busy ? null : (v) => _toggle(key, v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(t(on ? 'on' : 'off')),
                if (!configured)
                  Chip(
                    avatar: const Icon(Icons.info_outline, size: 16),
                    label: Text(t('notConfigured')),
                  ),
                Text('${t('thisMonth')}: ${number.format(used)}'),
                TextButton(
                  key: ValueKey('paid-$key-limit'),
                  onPressed: _busy ? null : () => _editLimit(key),
                  child: Text(
                    rule.monthlyLimit == 0
                        ? t('noLimit')
                        : t(
                            'limitPerClinic',
                          ).replaceAll('{n}', number.format(rule.monthlyLimit)),
                  ),
                ),
                TextButton(
                  key: ValueKey('paid-$key-clinics'),
                  onPressed: _busy || clinics.isEmpty
                      ? null
                      : () => _chooseClinics(key, clinics),
                  child: Text(
                    rule.blocked.isEmpty
                        ? t('allClinics')
                        : t(
                            'stoppedFor',
                          ).replaceAll('{n}', '${rule.blocked.length}'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Owns its text controller, so closing the dialog never touches a
/// disposed one.
class _LimitDialog extends StatefulWidget {
  const _LimitDialog({required this.title, required this.initial});
  final String title;
  final int initial;

  @override
  State<_LimitDialog> createState() => _LimitDialogState();
}

class _LimitDialogState extends State<_LimitDialog> {
  late final _controller = TextEditingController(
    text: widget.initial == 0 ? '' : '${widget.initial}',
  );
  bool _bad = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('paidServices', key);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('limitHint')),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const ValueKey('paid-limit-field'),
              controller: _controller,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: t('limitLabel'),
                errorText: _bad ? t('badLimit') : null,
              ),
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
          key: const ValueKey('paid-limit-save'),
          onPressed: () {
            final text = _controller.text.trim();
            final value = text.isEmpty ? 0 : int.tryParse(text);
            if (value == null || value < 0 || value > 1000000) {
              setState(() => _bad = true);
              return;
            }
            Navigator.pop(context, value);
          },
          child: Text(t('save')),
        ),
      ],
    );
  }
}

class _ClinicsDialog extends StatefulWidget {
  const _ClinicsDialog({
    required this.title,
    required this.service,
    required this.clinics,
    required this.blocked,
  });
  final String title, service;
  final List<OwnerClinicStats> clinics;
  final Set<String> blocked;

  @override
  State<_ClinicsDialog> createState() => _ClinicsDialogState();
}

class _ClinicsDialogState extends State<_ClinicsDialog> {
  late final Set<String> _blocked = {...widget.blocked};

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('paidServices', key);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 460,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('clinicsHint')),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: ListView(
                children: [
                  for (final c in widget.clinics)
                    CheckboxListTile(
                      key: ValueKey('paid-clinic-${c.id}'),
                      contentPadding: EdgeInsets.zero,
                      value: !_blocked.contains(c.id),
                      onChanged: (allowed) => setState(
                        () => allowed == true
                            ? _blocked.remove(c.id)
                            : _blocked.add(c.id),
                      ),
                      title: Text(c.name),
                      subtitle: Text(
                        '${t('thisMonth')}: ${c.paidUsage[widget.service] ?? 0}',
                      ),
                    ),
                ],
              ),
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
          key: const ValueKey('paid-clinics-save'),
          onPressed: () => Navigator.pop(context, _blocked),
          child: Text(t('save')),
        ),
      ],
    );
  }
}
