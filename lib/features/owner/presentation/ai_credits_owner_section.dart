import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../../ai_credits/data/ai_credits_repository.dart';
import '../data/owner_dashboard_repository.dart';

/// Paid services page: AI credits. Monthly credits per plan, what each AI task
/// costs, the top-up packs clinics can buy, and each clinic's credits this
/// month with a way to give free credits. The server enforces it all
/// (functions/src/ai_credits.ts).
class OwnerAiCreditsSection extends StatefulWidget {
  const OwnerAiCreditsSection({
    super.key,
    required this.stats,
    required this.owner,
    this.repository,
    this.onChanged,
  });

  final Future<OwnerStats> stats;
  final OwnerDashboardRepository owner;
  final AiCreditsRepository? repository;

  /// Reloads the dashboard numbers after a grant.
  final VoidCallback? onChanged;

  @override
  State<OwnerAiCreditsSection> createState() => _OwnerAiCreditsSectionState();
}

class _OwnerAiCreditsSectionState extends State<OwnerAiCreditsSection> {
  late final AiCreditsRepository _repo =
      widget.repository ?? AiCreditsRepository();
  StreamSubscription<AiCreditSettings>? _sub;
  AiCreditSettings? _settings;
  bool _failed = false, _busy = false;

  String t(String key) => context.tr('aiCredits', key);
  final _number = NumberFormat.decimalPattern();

  @override
  void initState() {
    super.initState();
    _sub = _repo.settings().listen(
      (v) => setState(() => _settings = v),
      onError: (_) => setState(() => _failed = true),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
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

  Future<void> _save(AiCreditSettings s) => _run(() => _repo.saveSettings(s));

  Future<int?> _ask(
    String title,
    int initial, {
    int min = 0,
    int max = maxAiCredits,
    String hint = '',
  }) => showDialog<int>(
    context: context,
    builder: (_) => _NumberDialog(
      title: title,
      initial: initial,
      min: min,
      max: max,
      hint: hint,
    ),
  );

  Future<void> _editAllowance(String family) async {
    final s = _settings!;
    final v = await _ask(
      '${t('allowanceTitle')} · ${_planName(family)}',
      s.allowances[family] ?? 0,
    );
    if (v == null || !mounted) return;
    await _save(s.copyWith(allowances: Map.of(s.allowances)..[family] = v));
  }

  Future<void> _editCost(String task) async {
    final s = _settings!;
    final v = await _ask(
      '${t('costTitle')} · ${t('task_$task')}',
      s.costs[task] ?? 1,
      min: 1,
      max: maxAiCreditCost,
    );
    if (v == null || !mounted) return;
    await _save(s.copyWith(costs: Map.of(s.costs)..[task] = v));
  }

  Future<void> _editPack([AiCreditPack? pack]) async {
    final s = _settings!;
    final result = await showDialog<AiCreditPack>(
      context: context,
      builder: (_) => _PackDialog(pack: pack),
    );
    if (result == null || !mounted) return;
    final packs = [...s.packs];
    final i = pack == null ? -1 : packs.indexWhere((p) => p.id == pack.id);
    if (i >= 0) {
      packs[i] = AiCreditPack(
        id: pack!.id,
        credits: result.credits,
        amountPaise: result.amountPaise,
      );
    } else {
      var n = packs.length + 1;
      while (packs.any((p) => p.id == 'pack_$n')) {
        n++;
      }
      packs.add(
        AiCreditPack(
          id: 'pack_$n',
          credits: result.credits,
          amountPaise: result.amountPaise,
        ),
      );
    }
    await _save(s.copyWith(packs: packs));
  }

  Future<void> _removePack(AiCreditPack pack) => _save(
    _settings!.copyWith(
      packs: [
        for (final p in _settings!.packs)
          if (p.id != pack.id) p,
      ],
    ),
  );

  Future<void> _grant(OwnerClinicStats clinic) async {
    final v = await _ask(
      '${t('grantTitle')} · ${clinic.name}',
      0,
      min: -maxAiCredits,
      hint: t('grantHint'),
    );
    if (v == null || v == 0 || !mounted) return;
    await _run(() => widget.owner.grantAiCredits(clinic.id, v));
    widget.onChanged?.call();
  }

  String _planName(String family) {
    final key = 'plan_$family';
    final label = t(key);
    return label == key || label.isEmpty
        ? family[0].toUpperCase() + family.substring(1)
        : label;
  }

  String _rupees(int paise) => NumberFormat.simpleCurrency(
    name: 'INR',
    decimalDigits: paise % 100 == 0 ? 0 : 2,
  ).format(paise / 100);

  Widget _row(String label, String value, {Key? key, VoidCallback? onEdit}) =>
      Row(
        children: [
          Expanded(child: Text(label)),
          TextButton(
            key: key,
            onPressed: _busy ? null : onEdit,
            child: Text(value),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final s = _settings;
    final heading = Theme.of(context).textTheme.titleSmall;
    return AppSection(
      key: const Key('owner-ai-credits'),
      title: t('ownerTitle'),
      child: _failed
          ? Text(t('loadFailed'))
          : s == null
          ? const Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Center(child: CircularProgressIndicator()),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  key: const Key('ai-credits-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('enforce')),
                  subtitle: Text(t(s.enabled ? 'enforceOn' : 'enforceOff')),
                  value: s.enabled,
                  onChanged: _busy
                      ? null
                      : (v) => _save(s.copyWith(enabled: v)),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(t('allowancesTitle'), style: heading),
                for (final family in s.allowances.keys)
                  _row(
                    _planName(family),
                    t(
                      'perMonth',
                    ).replaceAll('{n}', _number.format(s.allowances[family])),
                    key: ValueKey('ai-allowance-$family'),
                    onEdit: () => _editAllowance(family),
                  ),
                const SizedBox(height: AppSpacing.sm),
                Text(t('costsTitle'), style: heading),
                for (final task in aiCreditTasks)
                  _row(
                    t('task_$task'),
                    t('credits').replaceAll('{n}', '${s.costs[task]}'),
                    key: ValueKey('ai-cost-$task'),
                    onEdit: () => _editCost(task),
                  ),
                const SizedBox(height: AppSpacing.sm),
                Text(t('packsTitle'), style: heading),
                for (final p in s.packs)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          t('packLabel')
                              .replaceAll('{n}', _number.format(p.credits))
                              .replaceAll('{price}', _rupees(p.amountPaise)),
                        ),
                      ),
                      IconButton(
                        key: ValueKey('ai-pack-edit-${p.id}'),
                        tooltip: t('edit'),
                        onPressed: _busy ? null : () => _editPack(p),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        key: ValueKey('ai-pack-remove-${p.id}'),
                        tooltip: t('remove'),
                        onPressed: _busy ? null : () => _removePack(p),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('ai-pack-add'),
                    onPressed: _busy ? null : () => _editPack(),
                    icon: const Icon(Icons.add),
                    label: Text(t('addPack')),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(t('clinicsTitle'), style: heading),
                FutureBuilder<OwnerStats>(
                  future: widget.stats,
                  builder: (context, snap) {
                    final clinics = snap.data?.clinics ?? const [];
                    if (clinics.isEmpty) return Text(t('noClinics'));
                    return Column(
                      children: [
                        for (final c in clinics)
                          ListTile(
                            key: ValueKey('ai-clinic-${c.id}'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(c.name),
                            subtitle: Text(
                              '${t('usedOf').replaceAll('{used}', _number.format(c.aiCreditsUsed)).replaceAll('{allowance}', c.aiCreditsAllowance == null ? '–' : _number.format(c.aiCreditsAllowance))}'
                              ' · ${t('topupLine').replaceAll('{n}', _number.format(c.aiTopupBalance))}',
                            ),
                            trailing: TextButton(
                              key: ValueKey('ai-grant-${c.id}'),
                              onPressed: _busy ? null : () => _grant(c),
                              child: Text(t('grant')),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                Text(
                  t('ownerFootnote'),
                  style: const TextStyle(
                    color: AppColors.inkMuted,
                    fontSize: AppFontSize.label,
                  ),
                ),
              ],
            ),
    );
  }
}

/// Owns its text controller, so closing the dialog never touches a
/// disposed one.
class _NumberDialog extends StatefulWidget {
  const _NumberDialog({
    required this.title,
    required this.initial,
    required this.min,
    required this.max,
    this.hint = '',
  });
  final String title, hint;
  final int initial, min, max;

  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final _controller = TextEditingController(
    text: widget.initial == 0 && widget.min < 0 ? '' : '${widget.initial}',
  );
  bool _bad = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('aiCredits', key);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.hint.isNotEmpty) ...[
              Text(widget.hint),
              const SizedBox(height: AppSpacing.md),
            ],
            TextField(
              key: const ValueKey('ai-number-field'),
              controller: _controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              decoration: InputDecoration(
                labelText: t('creditsLabel'),
                errorText: _bad ? t('badNumber') : null,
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
          key: const ValueKey('ai-number-save'),
          onPressed: () {
            final value = int.tryParse(_controller.text.trim());
            if (value == null || value < widget.min || value > widget.max) {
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

class _PackDialog extends StatefulWidget {
  const _PackDialog({this.pack});
  final AiCreditPack? pack;

  @override
  State<_PackDialog> createState() => _PackDialogState();
}

class _PackDialogState extends State<_PackDialog> {
  late final _credits = TextEditingController(
    text: widget.pack == null ? '' : '${widget.pack!.credits}',
  );
  late final _price = TextEditingController(
    text: widget.pack == null
        ? ''
        : (widget.pack!.amountPaise % 100 == 0
              ? '${widget.pack!.amountPaise ~/ 100}'
              : (widget.pack!.amountPaise / 100).toStringAsFixed(2)),
  );
  bool _bad = false;

  @override
  void dispose() {
    _credits.dispose();
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('aiCredits', key);
    return AlertDialog(
      title: Text(t(widget.pack == null ? 'addPack' : 'editPack')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('ai-pack-credits'),
              controller: _credits,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: t('creditsLabel')),
            ),
            TextField(
              key: const ValueKey('ai-pack-price'),
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: t('priceLabel'),
                errorText: _bad ? t('badPack') : null,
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
          key: const ValueKey('ai-pack-save'),
          onPressed: () {
            final credits = int.tryParse(_credits.text.trim());
            final rupees = double.tryParse(_price.text.trim());
            final paise = rupees == null ? null : (rupees * 100).round();
            if (credits == null ||
                credits < 1 ||
                credits > maxAiCredits ||
                paise == null ||
                paise < 100 ||
                paise > maxAiPackPaise) {
              setState(() => _bad = true);
              return;
            }
            Navigator.pop(
              context,
              AiCreditPack(id: '', credits: credits, amountPaise: paise),
            );
          },
          child: Text(t('save')),
        ),
      ],
    );
  }
}
