import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../payments/data/payments_repository.dart';
import '../data/ai_credits_repository.dart';

/// Opens a payment page; returns whether it opened.
typedef AiCreditsPageOpener = Future<bool> Function(String url);

String _rupees(int paise) => NumberFormat.simpleCurrency(
  name: 'INR',
  decimalDigits: paise % 100 == 0 ? 0 : 2,
).format(paise / 100);

/// Plan & usage: the clinic's AI credits this month, its top-up credits,
/// what each AI task costs, and top-up packs to buy (web and desktop only:
/// store builds never sell in the app).
class AiCreditsCard extends StatefulWidget {
  const AiCreditsCard({
    super.key,
    required this.clinicId,
    required this.planCode,
    required this.canBuy,
    required this.payments,
    required this.openPage,
    this.repository,
  });

  final String clinicId;

  /// The plan in effect (`free` without a paid plan).
  final String planCode;
  final bool canBuy;
  final PaymentsRepository payments;
  final AiCreditsPageOpener openPage;
  final AiCreditsRepository? repository;

  @override
  State<AiCreditsCard> createState() => _AiCreditsCardState();
}

class _AiCreditsCardState extends State<AiCreditsCard> {
  late final AiCreditsRepository _repo =
      widget.repository ?? AiCreditsRepository();
  final _subs = <StreamSubscription<Object?>>[];
  AiCreditSettings? _settings;
  Map<String, dynamic>? _month, _wallet;
  bool _busy = false;
  String _message = '';

  String t(String key) => context.tr('aiCredits', key);

  @override
  void initState() {
    super.initState();
    // A clinic that cannot read credits (a role without access) shows nothing.
    _subs
      ..add(
        _repo.settings().listen(
          (v) => setState(() => _settings = v),
          onError: (_) {},
        ),
      )
      ..add(
        _repo
            .month(widget.clinicId)
            .listen((v) => setState(() => _month = v), onError: (_) {}),
      )
      ..add(
        _repo
            .wallet(widget.clinicId)
            .listen((v) => setState(() => _wallet = v), onError: (_) {}),
      );
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _buy(AiCreditPack pack) async {
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      final link = await widget.payments.aiCreditsLink(pack.id);
      final opened = await widget.openPage(link.url);
      if (mounted) {
        setState(() => _message = t(opened ? 'finishPayment' : 'openFailed'));
      }
    } on PaymentFailure catch (e) {
      if (mounted) {
        setState(() => _message = context.tr('payments', e.key));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = _settings;
    if (settings == null || !settings.enabled) return const SizedBox.shrink();
    final b = aiCreditBalance(
      settings: settings,
      planCode: widget.planCode,
      month: _month,
      wallet: _wallet,
    );
    final number = NumberFormat.decimalPattern();
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.inkMuted,
    );
    return DecoratedBox(
      key: const Key('ai-credits-card'),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_awesome_outlined),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    t('title'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  t('leftTotal').replaceAll('{n}', number.format(b.totalLeft)),
                  key: const Key('ai-credits-left'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            LinearProgressIndicator(value: b.usedShare),
            const SizedBox(height: AppSpacing.xs),
            Text(
              t('monthLine')
                  .replaceAll('{left}', number.format(b.allowanceLeft))
                  .replaceAll('{allowance}', number.format(b.allowance)),
            ),
            Text(
              t(
                'topupLine',
              ).replaceAll('{n}', number.format(b.topup < 0 ? 0 : b.topup)),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              [
                for (final task in aiCreditTasks)
                  '${t('task_$task')} ${settings.costs[task]}',
              ].join(' · '),
              style: muted,
            ),
            if (b.totalLeft == 0) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                t(widget.canBuy ? 'usedUpBuy' : 'usedUp'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            if (widget.canBuy && settings.packs.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(t('buyTitle'), style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final p in settings.packs)
                    OutlinedButton(
                      key: ValueKey('ai-pack-${p.id}'),
                      onPressed: _busy ? null : () => _buy(p),
                      child: Text(
                        t('packLabel')
                            .replaceAll('{n}', number.format(p.credits))
                            .replaceAll('{price}', _rupees(p.amountPaise)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(t('packNote'), style: muted),
            ],
            if (_message.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(_message, key: const Key('ai-credits-message')),
            ],
          ],
        ),
      ),
    );
  }
}
