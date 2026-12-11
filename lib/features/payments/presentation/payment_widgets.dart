import 'package:barcode/barcode.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/design/app_theme.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/payments_repository.dart';

String paymentText(BuildContext context, String key) =>
    context.tr('payments', key);

String formatPaise(int paise) =>
    NumberFormat.simpleCurrency(name: 'INR').format(rupees(paise));

typedef UrlOpener = Future<bool> Function(Uri url);

Future<bool> _openExternal(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

/// Opens a Razorpay page in the browser. Only https addresses are opened.
Future<bool> openPaymentPage(String url, {UrlOpener? opener}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return false;
  return (opener ?? _openExternal)(uri);
}

/// Staff: a payment link and QR for an invoice's unpaid balance. The sheet
/// turns to "Paid" by itself once Razorpay confirms the payment.
Future<void> showInvoicePaymentSheet(
  BuildContext context, {
  required PaymentsRepository repository,
  required String invoiceId,
  UrlOpener? opener,
}) => showDialog<void>(
  context: context,
  builder: (_) => _InvoicePaymentDialog(
    repository: repository,
    invoiceId: invoiceId,
    opener: opener,
  ),
);

class _InvoicePaymentDialog extends StatefulWidget {
  const _InvoicePaymentDialog({
    required this.repository,
    required this.invoiceId,
    this.opener,
  });
  final PaymentsRepository repository;
  final String invoiceId;
  final UrlOpener? opener;
  @override
  State<_InvoicePaymentDialog> createState() => _InvoicePaymentDialogState();
}

class _InvoicePaymentDialogState extends State<_InvoicePaymentDialog> {
  late Future<PaymentLink> _link = widget.repository.invoiceLink(
    widget.invoiceId,
  );

  @override
  Widget build(BuildContext context) {
    String t(String key) => paymentText(context, key);
    return AlertDialog(
      title: Text(t('collectOnline')),
      scrollable: true,
      content: SizedBox(
        width: 360,
        child: FutureBuilder<PaymentLink>(
          future: _link,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              final error = snapshot.error;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(t(error is PaymentFailure ? error.key : 'tryAgain')),
                  TextButton(
                    onPressed: () => setState(
                      () => _link = widget.repository.invoiceLink(
                        widget.invoiceId,
                      ),
                    ),
                    child: Text(t('retry')),
                  ),
                ],
              );
            }
            final link = snapshot.data;
            if (link == null) {
              return const SizedBox(
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return StreamBuilder<PaymentLink?>(
              stream: widget.repository.link(link.id),
              builder: (context, live) {
                final paid = live.data?.paid ?? false;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      formatPaise(link.amountPaise),
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (paid)
                      ListTile(
                        leading: const Icon(Icons.check_circle_outline),
                        title: Text(t('paidConfirmed')),
                      )
                    else ...[
                      Semantics(
                        label: t('scanToPay'),
                        child: SvgPicture.string(
                          Barcode.qrCode().toSvg(
                            link.url,
                            width: 200,
                            height: 200,
                          ),
                          width: 200,
                          height: 200,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(t('scanToPay'), textAlign: TextAlign.center),
                      Text(t('waitingForPayment')),
                      const SizedBox(height: AppSpacing.sm),
                      Wrap(
                        spacing: AppSpacing.sm,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: link.url),
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(t('linkCopied'))),
                                );
                              }
                            },
                            icon: const Icon(Icons.copy),
                            label: Text(t('copyLink')),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => openPaymentPage(
                              link.url,
                              opener: widget.opener,
                            ),
                            icon: const Icon(Icons.open_in_new),
                            label: Text(t('openPaymentPage')),
                          ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('close')),
        ),
      ],
    );
  }
}

/// Clinic admins: the current plan, the plans on offer, and cancel.
class ClinicPlanSection extends StatefulWidget {
  const ClinicPlanSection({
    super.key,
    required this.clinicId,
    this.repository,
    this.opener,
  });
  final String clinicId;
  final PaymentsRepository? repository;
  final UrlOpener? opener;
  @override
  State<ClinicPlanSection> createState() => _ClinicPlanSectionState();
}

class _ClinicPlanSectionState extends State<ClinicPlanSection> {
  late final PaymentsRepository _repo =
      widget.repository ?? PaymentsRepository(widget.clinicId);
  late final Stream<ClinicSubscription?> _subscription = _repo.subscription();
  late final Stream<List<BillingPlan>> _plans = _repo.plans();
  bool _busy = false;
  String _message = '';

  String _t(String key) => paymentText(context, key);

  Future<void> _act(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      await action();
    } on PaymentFailure catch (e) {
      if (mounted) setState(() => _message = _t(e.key));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choose(BillingPlan plan) => _act(() async {
    final url = await _repo.startPlan(plan.code);
    await openPaymentPage(url, opener: widget.opener);
    if (mounted) setState(() => _message = _t('finishCheckout'));
  });

  Future<void> _cancel() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t('cancelPlan')),
        content: Text(_t('cancelPlanBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t('keepPlan')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_t('cancelPlan')),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await _act(() async {
      await _repo.cancelPlan();
      if (mounted) setState(() => _message = _t('cancelRequested'));
    });
  }

  List<String> _limits(BillingPlan p) => [
    for (final (key, label) in const [
      ('clinical_records_per_month', 'recordsPerMonth'),
      ('doctors', 'doctorSeats'),
      ('staff', 'staffSeats'),
    ])
      if (p.limits[key] != null)
        _t(label).replaceAll('{count}', '${p.limits[key]}'),
  ];

  String _price(BillingPlan p) =>
      '${formatPaise(p.amountPaise)} / ${_t(p.interval == 'yearly' ? 'perYear' : 'perMonth')}';

  @override
  Widget build(BuildContext context) => StreamBuilder<List<BillingPlan>>(
    stream: _plans,
    builder: (context, plansSnap) => StreamBuilder<ClinicSubscription?>(
      stream: _subscription,
      builder: (context, subSnap) {
        final sub = subSnap.data;
        final until = sub?.currentEnd == null
            ? ''
            : DateFormat.yMMMd().format(sub!.currentEnd!);
        final String state;
        if (sub == null || (!sub.active && !sub.awaitingCheckout)) {
          final onFree = (plansSnap.data ?? const <BillingPlan>[]).any(
            (p) => p.isFree,
          );
          state = onFree
              ? _t('onFreePlan')
              : sub == null || sub.status.isEmpty
              ? _t('noPlan')
              : '${sub.planName}: ${_t('planEnded')}';
        } else if (sub.awaitingCheckout) {
          state = '${sub.planName}: ${_t('checkoutPending')}';
        } else if (sub.cancelAtCycleEnd) {
          state = '${sub.planName}: ${_t('endsOn')} $until';
        } else if (sub.status == 'pending') {
          state = '${sub.planName}: ${_t('renewalFailed')}';
        } else {
          state = until.isEmpty
              ? '${sub.planName}: ${_t('planActive')}'
              : '${sub.planName}: ${_t('renewsOn')} $until';
        }
        final canChoose = sub == null || !sub.active || sub.cancelAtCycleEnd;
        return AppSection(
          title: _t('planTitle'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(state, style: Theme.of(context).textTheme.titleMedium),
              if (sub != null &&
                  sub.awaitingCheckout &&
                  sub.checkoutUrl.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () =>
                        openPaymentPage(sub.checkoutUrl, opener: widget.opener),
                    child: Text(_t('openCheckout')),
                  ),
                ),
              const SizedBox(height: AppSpacing.sm),
              Builder(
                builder: (context) {
                  final plans = plansSnap.data ?? const <BillingPlan>[];
                  if (plans.isEmpty) return Text(_t('noPlansYet'));
                  return Column(
                    children: [
                      for (final plan in plans)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(plan.name),
                          subtitle: Text(
                            [
                              plan.isFree ? _t('freePrice') : _price(plan),
                              ..._limits(plan),
                              if (plan.features['ai_drafts'] == true)
                                _t('includesAiDrafts'),
                            ].join(' · '),
                          ),
                          trailing: plan.isFree
                              ? (sub?.active == true
                                    ? null
                                    : Text(_t('currentPlan')))
                              : sub?.active == true &&
                                    sub!.planCode == plan.code &&
                                    !sub.cancelAtCycleEnd
                              ? Text(_t('currentPlan'))
                              : FilledButton(
                                  onPressed: _busy || !canChoose
                                      ? null
                                      : () => _choose(plan),
                                  child: Text(_t('choosePlan')),
                                ),
                        ),
                    ],
                  );
                },
              ),
              if (sub != null && sub.active && !sub.cancelAtCycleEnd)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _busy ? null : _cancel,
                    child: Text(_t('cancelPlan')),
                  ),
                ),
              if (_message.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Text(_message),
                ),
            ],
          ),
        );
      },
    ),
  );
}

/// Patients: their own invoices at this clinic, with "Pay" for any balance.
class PortalInvoicesSection extends StatefulWidget {
  const PortalInvoicesSection({
    super.key,
    required this.clinicId,
    required this.patientId,
    this.repository,
    this.invoices,
    this.opener,
  });
  final String clinicId, patientId;
  final PaymentsRepository? repository;

  /// For tests; defaults to the patient's invoices in the store.
  final Stream<List<ClinicInvoice>>? invoices;
  final UrlOpener? opener;
  @override
  State<PortalInvoicesSection> createState() => _PortalInvoicesSectionState();
}

class _PortalInvoicesSectionState extends State<PortalInvoicesSection> {
  late final PaymentsRepository _repo =
      widget.repository ?? PaymentsRepository(widget.clinicId);
  late final Stream<List<ClinicInvoice>> _invoices =
      widget.invoices ??
      ClinicStore.instance
          .collection('clinics')
          .doc(widget.clinicId)
          .collection('invoices')
          .where('patient_id', isEqualTo: widget.patientId)
          .snapshots()
          .map((s) {
            final items = [
              for (final d in s.docs) ClinicInvoice.fromMap(d.data(), d.id),
            ];
            items.sort((a, b) => b.issuedAt.compareTo(a.issuedAt));
            return items;
          });
  String? _busyId;
  String _message = '';

  Future<void> _pay(ClinicInvoice invoice) async {
    setState(() {
      _busyId = invoice.id;
      _message = '';
    });
    try {
      final link = await _repo.invoiceLink(invoice.id);
      await openPaymentPage(link.url, opener: widget.opener);
      if (mounted) {
        setState(() => _message = paymentText(context, 'payInBrowser'));
      }
    } on PaymentFailure catch (e) {
      if (mounted) setState(() => _message = paymentText(context, e.key));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => paymentText(context, key);
    return StreamBuilder<List<ClinicInvoice>>(
      stream: _invoices,
      builder: (context, snapshot) {
        final invoices = snapshot.data ?? const <ClinicInvoice>[];
        return AppSection(
          title: t('myBills'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (invoices.isEmpty) Text(t('noBills')),
              for (final invoice in invoices)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${DateFormat.yMMMd().format(invoice.issuedAt)} · '
                    '${formatPaise((invoice.total * 100).round())}',
                  ),
                  subtitle: Text(
                    invoice.balance <= 0
                        ? t('billPaid')
                        : '${t('balanceDue')}: ${formatPaise((invoice.balance * 100).round())}',
                  ),
                  trailing: invoice.balance >= 1
                      ? FilledButton(
                          onPressed: _busyId == null
                              ? () => _pay(invoice)
                              : null,
                          child: Text(t('payNow')),
                        )
                      : const Icon(Icons.check_circle_outline),
                ),
              if (_message.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Text(_message),
                ),
            ],
          ),
        );
      },
    );
  }
}
