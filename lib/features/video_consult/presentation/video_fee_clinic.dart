import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/platform/scoped_clinic_callable.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/video_fee_repository.dart';

/// Clinic settings: the clinic's video consult fee, how it is paid (a
/// Razorpay split to the clinic's bank, or straight to its UPI ID with staff
/// confirming), and the paid consults with a refund action. Hidden when the
/// product owner allows neither.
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
  late final Stream<String> _upiId = _guard(_repo.clinicUpiId);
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
          '${p.patientName.isEmpty ? '' : '${p.patientName} · '}${rupees(p.amountPaise)}\n\n${t(p.byClinicUpi ? 'refundUpiBody' : 'refundBody')}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t('cancel')),
          ),
          FilledButton(
            key: const ValueKey('video-fee-refund-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(t(p.byClinicUpi ? 'markRefunded' : 'refund')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repo.refund(p.appointmentId);
      if (mounted) _snack(p.byClinicUpi ? 'refundRecorded' : 'refunded');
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
      if (s == null || !s.feesPossible) return const SizedBox.shrink();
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
            // The server uses Route only with a payout account; otherwise
            // the clinic's UPI ID (when the owner allows it).
            final route = s.routeEnabled && fee.payoutReady;
            final commission = route ? entered * s.commissionPercent / 100 : 0;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t(route ? 'clinicBody' : 'upiBody')),
                if (!route)
                  StreamBuilder<String>(
                    stream: _upiId,
                    builder: (context, upi) => upi.hasData
                        ? Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.sm),
                            child: AppStatusPill(
                              upi.data!.isEmpty
                                  ? t('upiMissing')
                                  : '${t('upiReady')} ${upi.data}',
                              key: const ValueKey('clinic-video-fee-upi'),
                              tone: upi.data!.isEmpty
                                  ? AppStatusTone.warning
                                  : AppStatusTone.positive,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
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
                  route
                      ? '${t('range')} · ${t('commission')} ${_pct(s.commissionPercent)}%'
                            '${entered > 0 ? ' · ${t('youReceive')} ${rupees(((entered - commission) * 100).round())}' : ''}'
                      : t('range'),
                  style: const TextStyle(
                    color: AppColors.inkMuted,
                    fontSize: AppFontSize.label,
                  ),
                ),
                if (s.routeEnabled) ...[
                  const SizedBox(height: AppSpacing.sm),
                  AppStatusPill(
                    t(fee.payoutReady ? 'payoutReady' : 'payoutPending'),
                    tone: fee.payoutReady
                        ? AppStatusTone.positive
                        : AppStatusTone.warning,
                  ),
                ],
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
                              p.byClinicUpi
                                  ? '${rupees(p.amountPaise)} · ${t('paidToUpi')} · ${t('status_${p.status}')}'
                                  : '${rupees(p.amountPaise)} · ${t('commission')} ${rupees(p.commissionPaise)} · ${t('youReceive')} ${rupees(p.payoutPaise)} · ${t('status_${p.status}')}',
                            ),
                            trailing: p.status == 'paid'
                                ? TextButton(
                                    onPressed: _busy ? null : () => _refund(p),
                                    child: Text(
                                      t(
                                        p.byClinicUpi
                                            ? 'markRefunded'
                                            : 'refund',
                                      ),
                                    ),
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
