import 'package:flutter/material.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../../owner/data/owner_dashboard_repository.dart';
import '../data/video_fee_repository.dart';

/// Paid services page: the switches for paid video consults across all
/// clinics (Razorpay Route split, and fees paid to a clinic's own UPI ID),
/// Uvilo's commission, and each clinic's Route payout account.
class OwnerVideoFeesSection extends StatefulWidget {
  const OwnerVideoFeesSection({
    super.key,
    required this.stats,
    required this.repository,
    required this.onChanged,
    this.settings,
    this.saveSettings,
  });

  final Future<OwnerStats> stats;
  final OwnerDashboardRepository repository;
  final VoidCallback onChanged;

  /// Test seams; default to platform_settings/video_fees.
  final Stream<VideoFeeSettings>? settings;
  final Future<void> Function(VideoFeeSettings)? saveSettings;

  @override
  State<OwnerVideoFeesSection> createState() => _OwnerVideoFeesSectionState();
}

class _OwnerVideoFeesSectionState extends State<OwnerVideoFeesSection> {
  late final Stream<VideoFeeSettings> _settings =
      widget.settings ?? VideoFeeRepository.platformSettings();
  final _commission = TextEditingController();
  bool _busy = false;

  String t(String key) => context.tr('videoFee', key);

  @override
  void dispose() {
    _commission.dispose();
    super.dispose();
  }

  Future<void> _save(VideoFeeSettings value) async {
    setState(() => _busy = true);
    try {
      await (widget.saveSettings ?? VideoFeeRepository.saveSettings)(value);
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

  Future<void> _editAccount(OwnerClinicStats c) async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _AccountDialog(
        title: '${t('payoutAccount')} · ${c.name}',
        initial: c.routeAccountId,
      ),
    );
    if (value == null || !mounted) return;
    if (value.isNotEmpty &&
        !RegExp(r'^acc_[A-Za-z0-9]{6,32}$').hasMatch(value)) {
      _snack('badAccount');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.repository.setPayoutAccount(c.id, value);
      if (mounted) {
        _snack('saved');
        widget.onChanged();
      }
    } catch (_) {
      if (mounted) _snack('saveFailed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppSection(
    key: const Key('owner-video-fees'),
    title: t('ownerTitle'),
    child: StreamBuilder<VideoFeeSettings>(
      stream: _settings,
      builder: (context, snap) {
        final s = snap.data ?? const VideoFeeSettings();
        if (_commission.text.isEmpty && snap.hasData) {
          _commission.text = _trim(s.commissionPercent);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t('ownerBody')),
            SwitchListTile(
              key: const ValueKey('owner-video-fees-switch'),
              contentPadding: EdgeInsets.zero,
              value: s.routeEnabled,
              onChanged: _busy || !snap.hasData
                  ? null
                  : (v) => _save(s.copyWith(routeEnabled: v)),
              title: Text(t('switch')),
              subtitle: Text(t(s.routeEnabled ? 'switchOn' : 'switchOff')),
            ),
            SwitchListTile(
              key: const ValueKey('owner-video-upi-switch'),
              contentPadding: EdgeInsets.zero,
              value: s.upiEnabled,
              onChanged: _busy || !snap.hasData
                  ? null
                  : (v) => _save(s.copyWith(upiEnabled: v)),
              title: Text(t('upiSwitch')),
              subtitle: Text(t(s.upiEnabled ? 'upiSwitchOn' : 'upiSwitchOff')),
            ),
            Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 160,
                  child: TextField(
                    key: const ValueKey('owner-commission'),
                    controller: _commission,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: t('commission'),
                      suffixText: '%',
                    ),
                  ),
                ),
                OutlinedButton(
                  key: const ValueKey('owner-commission-save'),
                  onPressed: _busy || !snap.hasData
                      ? null
                      : () {
                          final v = double.tryParse(_commission.text.trim());
                          if (v == null || v < 0 || v > 30) {
                            _snack('badCommission');
                            return;
                          }
                          _save(s.copyWith(commissionPercent: v));
                        },
                  child: Text(t('save')),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              t('commissionHint'),
              style: const TextStyle(
                color: AppColors.inkMuted,
                fontSize: AppFontSize.label,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            if (snap.hasData)
              FutureBuilder<OwnerStats>(
                future: widget.stats,
                builder: (context, stats) {
                  final clinics = stats.data?.clinics ?? const [];
                  if (clinics.isEmpty) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${t('commission30d')}: ${rupees((stats.data!.total('video_commission_30d')).toInt())}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      for (final c in clinics)
                        ListTile(
                          key: ValueKey('owner-video-${c.id}'),
                          contentPadding: EdgeInsets.zero,
                          title: Text(c.name),
                          subtitle: Text(
                            [
                              c.videoFeePaise > 0
                                  ? '${t('fee')} ${rupees(c.videoFeePaise)}'
                                  : t('noFee'),
                              c.routeAccountId.isEmpty
                                  ? t('noAccount')
                                  : c.routeAccountId,
                            ].join(' · '),
                          ),
                          trailing: TextButton(
                            onPressed: _busy ? null : () => _editAccount(c),
                            child: Text(
                              t(
                                c.routeAccountId.isEmpty
                                    ? 'addAccount'
                                    : 'changeAccount',
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
          ],
        );
      },
    ),
  );
}

String _trim(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

/// Owns its text controller, so closing the dialog never touches a
/// disposed one.
class _AccountDialog extends StatefulWidget {
  const _AccountDialog({required this.title, required this.initial});
  final String title, initial;

  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('videoFee', key);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('payoutAccountHint')),
            const SizedBox(height: AppSpacing.md),
            LabelledField(
              label: widget.title,
              child: TextField(
                key: const ValueKey('owner-route-account'),
                controller: _controller,
                decoration: const InputDecoration(
                  hintText: 'acc_XXXXXXXXXXXXXX',
                ),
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
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text(t('save')),
        ),
      ],
    );
  }
}
