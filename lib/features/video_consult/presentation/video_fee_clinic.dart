import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/platform/scoped_clinic_callable.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/video_fee_repository.dart';

/// Clinic settings: the clinic's video consult fee, whether payouts reach
/// its bank, and the paid consults with a refund action. Shown only once the
/// product owner has switched paid video consults on.
class ClinicVideoFeeSection extends StatefulWidget {
  const ClinicVideoFeeSection({
    super.key,
    required this.clinicId,
    this.repository,
    this.settings,
  });

  final String clinicId;
  final VideoFeeRepository? repository;
  final Stream<VideoFeeSettings>? settings;

  @override
  State<ClinicVideoFeeSection> createState() => _ClinicVideoFeeSectionState();
}

class _ClinicVideoFeeSectionState extends State<ClinicVideoFeeSection> {
  late final VideoFeeRepository _repo =
      widget.repository ?? VideoFeeRepository(widget.clinicId);
  late final Stream<VideoFeeSettings> _settings =
      widget.settings ?? _repo.settings();
  late final Stream<ClinicVideoFee> _fee = _guard(_repo.clinicFee);
  late final Stream<List<VideoFeePayment>> _payments = _guard(_repo.payments);
  final _amount = TextEditingController();
  bool _busy = false, _filled = false;

  static Stream<T> _guard<T>(Stream<T> Function() open) {
    try {
      return open();
    } catch (error) {
      return Stream.error(error);
    }
  }

  String t(String key) => context.tr('videoFee', key);

  void _snack(String key) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(t(key))));

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _saveFee() async {
    final v = int.tryParse(_amount.text.trim());
    if (v == null ||
        (v != 0 && (v < minVideoFeeRupees || v > maxVideoFeeRupees))) {
      _snack('badFee');
      return;
    }
    setState(() => _busy = true);
    try {
      await _repo.setFee(v);
      if (mounted) _snack('saved');
    } catch (_) {
      if (mounted) _snack('saveFailed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refund(VideoFeePayment p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t('refundTitle')),
        content: Text(
          '${p.patientName.isEmpty ? '' : '${p.patientName} · '}${rupees(p.amountPaise)}\n\n${t('refundBody')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            key: const ValueKey('video-fee-refund-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(t('refund')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repo.refund(p.appointmentId);
      if (mounted) _snack('refunded');
    } catch (e) {
      if (mounted) {
        _snack(
          e is ClinicCallableFailure && e.code == 'permission-denied'
              ? 'notAllowed'
              : 'refundFailed',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<VideoFeeSettings>(
    stream: _settings,
    builder: (context, settings) {
      final s = settings.data;
      if (s == null || !s.routeEnabled) return const SizedBox.shrink();
      return AppSection(
        key: const Key('clinic-video-fee'),
        title: t('clinicTitle'),
        child: StreamBuilder<ClinicVideoFee>(
          stream: _fee,
          builder: (context, feeSnap) {
            final fee = feeSnap.data ?? const ClinicVideoFee();
            if (!_filled && feeSnap.hasData) {
              _filled = true;
              _amount.text = fee.feePaise > 0
                  ? '${fee.feePaise ~/ 100}'
                  : '$defaultVideoFeeRupees';
            }
            final entered = int.tryParse(_amount.text.trim()) ?? 0;
            final commission = entered * s.commissionPercent / 100;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t('clinicBody')),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 160,
                      child: TextField(
                        key: const ValueKey('clinic-video-fee-amount'),
                        controller: _amount,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: t('fee'),
                          prefixText: '₹ ',
                        ),
                      ),
                    ),
                    FilledButton(
                      key: const ValueKey('clinic-video-fee-save'),
                      onPressed: _busy ? null : _saveFee,
                      child: Text(t('save')),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  '${t('range')} · ${t('commission')} ${_pct(s.commissionPercent)}%'
                  '${entered > 0 ? ' · ${t('youReceive')} ${rupees(((entered - commission) * 100).round())}' : ''}',
                  style: const TextStyle(
                    color: AppColors.inkMuted,
                    fontSize: AppFontSize.label,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                AppStatusPill(
                  t(fee.payoutReady ? 'payoutReady' : 'payoutPending'),
                  tone: fee.payoutReady
                      ? AppStatusTone.positive
                      : AppStatusTone.warning,
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  t('ledger'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                StreamBuilder<List<VideoFeePayment>>(
                  stream: _payments,
                  builder: (context, snap) {
                    final rows = snap.data ?? const [];
                    if (rows.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.sm),
                        child: Text(t('ledgerEmpty')),
                      );
                    }
                    final date = DateFormat.yMMMd(
                      Localizations.localeOf(context).toString(),
                    );
                    return Column(
                      children: [
                        for (final p in rows.take(50))
                          ListTile(
                            key: ValueKey('video-fee-${p.appointmentId}'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              [
                                if (p.patientName.isNotEmpty) p.patientName,
                                if ((p.scheduledAt ?? p.paidAt) != null)
                                  date.format((p.scheduledAt ?? p.paidAt)!),
                              ].join(' · '),
                            ),
                            subtitle: Text(
                              '${rupees(p.amountPaise)} · ${t('commission')} ${rupees(p.commissionPaise)} · ${t('youReceive')} ${rupees(p.payoutPaise)} · ${t('status_${p.status}')}',
                            ),
                            trailing: p.status == 'paid'
                                ? TextButton(
                                    onPressed: _busy ? null : () => _refund(p),
                                    child: Text(t('refund')),
                                  )
                                : null,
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
    },
  );
}

String _pct(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();
