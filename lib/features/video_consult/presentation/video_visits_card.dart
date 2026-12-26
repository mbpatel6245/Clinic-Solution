import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../payments/data/payments_repository.dart';
import '../data/video_consult_repository.dart';
import '../data/video_credits_repository.dart';

String _rupees(int paise) => NumberFormat.simpleCurrency(
  name: 'INR',
  decimalDigits: paise % 100 == 0 ? 0 : 2,
).format(paise / 100);

/// Plan & usage: the video visits the plan includes this month, pack visits,
/// and packs to buy (web and desktop only: store builds never sell in the
/// app). Hidden when video consults are off in this build.
class VideoVisitsCard extends StatefulWidget {
  const VideoVisitsCard({
    super.key,
    required this.clinicId,
    required this.planCode,
    required this.canBuy,
    required this.payments,
    required this.openPage,
    this.repository,
    this.force = false,
  });

  final String clinicId;

  /// The plan in effect (`free` without a paid plan).
  final String planCode;
  final bool canBuy;
  final PaymentsRepository payments;
  final Future<bool> Function(String url) openPage;
  final VideoCreditsRepository? repository;

  /// Tests show the card without the build's video switch.
  final bool force;

  @override
  State<VideoVisitsCard> createState() => _VideoVisitsCardState();
}

class _VideoVisitsCardState extends State<VideoVisitsCard> {
  late final VideoCreditsRepository _repo =
      widget.repository ?? VideoCreditsRepository();
  final _subs = <StreamSubscription<Object?>>[];
  VideoCreditSettings? _settings;
  Map<String, dynamic>? _month, _wallet;
  bool _busy = false;
  String _message = '';

  String t(String key) => context.tr('videoVisits', key);

  @override
  void initState() {
    super.initState();
    if (!(clinicVideoEnabled || widget.force)) return;
    // A role that cannot read the counts shows nothing.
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

  Future<void> _buy(VideoPack pack) async {
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      final link = await widget.payments.videoCreditsLink(pack.id);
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
    final b = videoVisitBalance(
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
      key: const Key('video-visits-card'),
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
                const Icon(Icons.videocam_outlined),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    t('title'),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Text(
                  t('leftTotal').replaceAll('{n}', number.format(b.totalLeft)),
                  key: const Key('video-visits-left'),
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
              t('packLine').replaceAll(
                '{n}',
                number.format(b.packVisits < 0 ? 0 : b.packVisits),
              ),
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
                      key: ValueKey('video-pack-${p.id}'),
                      onPressed: _busy ? null : () => _buy(p),
                      child: Text(
                        t('packLabel')
                            .replaceAll('{n}', number.format(p.visits))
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
              Text(_message, key: const Key('video-visits-message')),
            ],
          ],
        ),
      ),
    );
  }
}
