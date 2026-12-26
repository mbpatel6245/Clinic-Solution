import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../../owner/data/owner_dashboard_repository.dart';
import '../data/video_credits_repository.dart';

/// Paid services page: video visits included in each plan, the packs clinics
/// can buy, and each clinic's video visits this month with a way to give
/// free ones. The server enforces it (functions/src/video_credits.ts).
class OwnerVideoVisitsSection extends StatefulWidget {
  const OwnerVideoVisitsSection({
    super.key,
    required this.stats,
    required this.owner,
    this.repository,
    this.onChanged,
  });

  final Future<OwnerStats> stats;
  final OwnerDashboardRepository owner;
  final VideoCreditsRepository? repository;
  final VoidCallback? onChanged;

  @override
  State<OwnerVideoVisitsSection> createState() =>
      _OwnerVideoVisitsSectionState();
}

class _OwnerVideoVisitsSectionState extends State<OwnerVideoVisitsSection> {
  late final VideoCreditsRepository _repo =
      widget.repository ?? VideoCreditsRepository();
  StreamSubscription<VideoCreditSettings>? _sub;
  VideoCreditSettings? _settings;
  bool _failed = false, _busy = false;
  final _number = NumberFormat.decimalPattern();

  String t(String key) => context.tr('videoVisits', key);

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

  Future<void> _save(VideoCreditSettings s) =>
      _run(() => _repo.saveSettings(s));

  Future<List<int>?> _ask(
    String title,
    List<String> labels,
    List<String> initial, {
    String hint = '',
    bool signed = false,
  }) => showDialog<List<int>>(
    context: context,
    builder: (_) => _NumbersDialog(
      title: title,
      labels: labels,
      initial: initial,
      hint: hint,
      signed: signed,
    ),
  );

  Future<void> _editAllowance(String family) async {
    final s = _settings!;
    final v = await _ask(
      '${t('allowanceTitle')} · ${_planName(family)}',
      [t('visitsLabel')],
      ['${s.allowances[family] ?? 0}'],
    );
    if (v == null || !mounted) return;
    if (v[0] < 0 || v[0] > maxVideoVisits) return _snack('badNumber');
    await _save(s.copyWith(allowances: Map.of(s.allowances)..[family] = v[0]));
  }

  Future<void> _editPack([VideoPack? pack]) async {
    final s = _settings!;
    final v = await _ask(
      t(pack == null ? 'addPack' : 'editPack'),
      [t('visitsLabel'), t('priceLabel')],
      pack == null
          ? ['', '']
          : ['${pack.visits}', '${pack.amountPaise ~/ 100}'],
    );
    if (v == null || !mounted) return;
    final visits = v[0], paise = v[1] * 100;
    if (visits < 1 ||
        visits > maxVideoVisits ||
        paise < 100 ||
        paise > maxVideoPackPaise) {
      return _snack('badNumber');
    }
    final packs = [...s.packs];
    final i = pack == null ? -1 : packs.indexWhere((p) => p.id == pack.id);
    if (i >= 0) {
      packs[i] = VideoPack(id: pack!.id, visits: visits, amountPaise: paise);
    } else {
      var n = packs.length + 1;
      while (packs.any((p) => p.id == 'video_pack_$n')) {
        n++;
      }
      packs.add(
        VideoPack(id: 'video_pack_$n', visits: visits, amountPaise: paise),
      );
    }
    await _save(s.copyWith(packs: packs));
  }

  Future<void> _removePack(VideoPack pack) => _save(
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
      [t('visitsLabel')],
      [''],
      hint: t('grantHint'),
      signed: true,
    );
    if (v == null || v[0] == 0 || !mounted) return;
    if (v[0].abs() > maxVideoVisits) return _snack('badNumber');
    await _run(() => widget.owner.grantVideoVisits(clinic.id, v[0]));
    widget.onChanged?.call();
  }

  String _planName(String family) {
    final key = 'plan_$family';
    final label = context.tr('aiCredits', key);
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
      key: const Key('owner-video-visits'),
      title: t('ownerTitle'),
      child: _failed
          ? Text(t('loadFailed'))
          : s == null
          ? const Padding(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Center(child: AppSpinner()),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  key: const Key('video-visits-switch'),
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
                    key: ValueKey('video-allowance-$family'),
                    onEdit: () => _editAllowance(family),
                  ),
                const SizedBox(height: AppSpacing.sm),
                Text(t('packsTitle'), style: heading),
                for (final p in s.packs)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          t('packLabel')
                              .replaceAll('{n}', _number.format(p.visits))
                              .replaceAll('{price}', _rupees(p.amountPaise)),
                        ),
                      ),
                      IconButton(
                        key: ValueKey('video-pack-edit-${p.id}'),
                        tooltip: t('editPack'),
                        onPressed: _busy ? null : () => _editPack(p),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        key: ValueKey('video-pack-remove-${p.id}'),
                        tooltip: t('removePack'),
                        onPressed: _busy ? null : () => _removePack(p),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('video-pack-add'),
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
                    if (clinics.isEmpty) return const SizedBox.shrink();
                    return Column(
                      children: [
                        for (final c in clinics)
                          ListTile(
                            key: ValueKey('video-visits-clinic-${c.id}'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(c.name),
                            subtitle: Text(
                              t('usedThisMonth').replaceAll(
                                '{n}',
                                _number.format(c.paidUsage['video'] ?? 0),
                              ),
                            ),
                            trailing: TextButton(
                              key: ValueKey('video-grant-${c.id}'),
                              onPressed: _busy ? null : () => _grant(c),
                              child: Text(t('grant')),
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

/// Owns its text controllers, so closing the dialog never touches a
/// disposed one. Returns whole numbers, one per field.
class _NumbersDialog extends StatefulWidget {
  const _NumbersDialog({
    required this.title,
    required this.labels,
    required this.initial,
    this.hint = '',
    this.signed = false,
  });
  final String title, hint;
  final List<String> labels, initial;
  final bool signed;

  @override
  State<_NumbersDialog> createState() => _NumbersDialogState();
}

class _NumbersDialogState extends State<_NumbersDialog> {
  late final _controllers = [
    for (final v in widget.initial) TextEditingController(text: v),
  ];
  bool _bad = false;

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('videoVisits', key);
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
            for (var i = 0; i < _controllers.length; i++)
              TextField(
                key: ValueKey('video-number-$i'),
                controller: _controllers[i],
                autofocus: i == 0,
                keyboardType: TextInputType.numberWithOptions(
                  signed: widget.signed,
                ),
                decoration: InputDecoration(
                  labelText: widget.labels[i],
                  errorText: _bad && i == _controllers.length - 1
                      ? t('badNumber')
                      : null,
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
          key: const ValueKey('video-number-save'),
          onPressed: () {
            final values = [
              for (final c in _controllers) int.tryParse(c.text.trim()),
            ];
            if (values.any((v) => v == null)) {
              setState(() => _bad = true);
              return;
            }
            Navigator.pop(context, values.cast<int>());
          },
          child: Text(t('save')),
        ),
      ],
    );
  }
}
