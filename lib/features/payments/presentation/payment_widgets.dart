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

  Future<void> _choose(BillingPlan plan) async {
    final sub = _lastSub;
    final current = _lastPlans.where((p) => _isCurrent(p, sub)).firstOrNull;
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => _PlanReviewDialog(
        current: current,
        selected: plan,
        price: _price(plan),
        t: _t,
      ),
    );
    if (go == true) await _start(plan);
  }

  ClinicSubscription? _lastSub;
  List<BillingPlan> _lastPlans = const [];

  Future<void> _start(BillingPlan plan) => _act(() async {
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

  String _price(BillingPlan p) {
    final rupee = NumberFormat.simpleCurrency(
      name: 'INR',
      decimalDigits: p.amountPaise % 100 == 0 ? 0 : 2,
    ).format(rupees(p.amountPaise));
    if (p.isFree) return rupee;
    return '$rupee / ${_t(p.interval == 'yearly' ? 'perYear' : 'perMonth')}';
  }

  late final Stream<int> _usage = _repo.usage();
  late final Stream<List<PlanPayment>> _payments = _repo.planPayments();
  String _interval = 'monthly';

  bool _isCurrent(BillingPlan plan, ClinicSubscription? sub) {
    final paidActive = sub?.active == true;
    if (plan.isFree) return !paidActive;
    return paidActive && sub!.planCode == plan.code && !sub.cancelAtCycleEnd;
  }

  String _stateLine(ClinicSubscription? sub, List<BillingPlan> plans) {
    final until = sub?.currentEnd == null
        ? ''
        : DateFormat.yMMMd().format(sub!.currentEnd!);
    if (sub == null || (!sub.active && !sub.awaitingCheckout)) {
      if (plans.any((p) => p.isFree)) return _t('onFreePlan');
      return sub == null || sub.status.isEmpty
          ? _t('noPlan')
          : '${sub.planName}: ${_t('planEnded')}';
    }
    if (sub.awaitingCheckout) {
      return '${sub.planName}: ${_t('checkoutPending')}';
    }
    if (sub.cancelAtCycleEnd) return '${sub.planName}: ${_t('endsOn')} $until';
    if (sub.status == 'pending') {
      return '${sub.planName}: ${_t('renewalFailed')}';
    }
    return until.isEmpty
        ? '${sub.planName}: ${_t('planActive')}'
        : '${sub.planName}: ${_t('renewsOn')} $until';
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<BillingPlan>>(
    stream: _plans,
    builder: (context, plansSnap) => StreamBuilder<ClinicSubscription?>(
      stream: _subscription,
      builder: (context, subSnap) {
        final sub = subSnap.data;
        _lastSub = sub;
        final plans = plansSnap.data ?? const <BillingPlan>[];
        _lastPlans = plans;
        final canChoose = sub == null || !sub.active || sub.cancelAtCycleEnd;
        final hasYearly = plans.any((p) => p.interval == 'yearly');
        final hasMonthly = plans.any(
          (p) => !p.isFree && p.interval != 'yearly',
        );
        final interval = hasYearly && hasMonthly
            ? _interval
            : (hasYearly ? 'yearly' : 'monthly');
        final shown = [
          for (final p in plans)
            if (p.isFree || (p.interval == 'yearly') == (interval == 'yearly'))
              p,
        ];
        final current = plans.where((p) => _isCurrent(p, sub)).firstOrNull;
        final recordLimit = current?.limits['clinical_records_per_month'];
        final theme = Theme.of(context);
        return AppSection(
          title: _t('planTitle'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_stateLine(sub, plans), style: theme.textTheme.titleMedium),
              if (sub != null && sub.active && !sub.cancelAtCycleEnd)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _busy ? null : _cancel,
                    child: Text(_t('cancelPlan')),
                  ),
                ),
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
              if (recordLimit != null) ...[
                const SizedBox(height: AppSpacing.md),
                StreamBuilder<int>(
                  stream: _usage,
                  builder: (context, snap) => _UsageCard(
                    used: snap.data ?? 0,
                    limit: recordLimit,
                    t: _t,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              if (plans.isEmpty)
                Text(_t('noPlansYet'))
              else ...[
                if (hasYearly && hasMonthly)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: 'monthly',
                            label: Text(_t('monthly')),
                          ),
                          ButtonSegment(
                            value: 'yearly',
                            label: Text(_t('yearly')),
                          ),
                        ],
                        selected: {interval},
                        onSelectionChanged: (v) =>
                            setState(() => _interval = v.first),
                      ),
                    ),
                  ),
                ResponsiveGrid(
                  minimumItemWidth: 260,
                  children: [
                    for (final plan in shown)
                      _PlanCard(
                        plan: plan,
                        price: _price(plan),
                        details: [
                          ..._limits(plan),
                          if (plan.features['ai_drafts'] == true)
                            _t('includesAiDrafts'),
                        ].join(' · '),
                        badge: plan.interval == 'yearly' && !plan.isFree
                            ? _t('yearlySaving')
                            : null,
                        current: _isCurrent(plan, sub),
                        currentLabel: _t('currentPlan'),
                        action: plan.isFree || _isCurrent(plan, sub)
                            ? null
                            : FilledButton(
                                onPressed: _busy || !canChoose
                                    ? null
                                    : () => _choose(plan),
                                child: Text(_t('choosePlan')),
                              ),
                      ),
                    _PlanCard(
                      name: _t('network'),
                      price: _t('custom'),
                      details: _t('networkBody'),
                      action: OutlinedButton(
                        onPressed: () =>
                            launchUrl(Uri.parse('mailto:inquiry@orbyteza.com')),
                        child: Text(_t('talkToSales')),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(_t('pricesBeforeTax'), style: theme.textTheme.bodySmall),
                const SizedBox(height: AppSpacing.lg),
                _PlanComparison(plans: shown, t: _t),
              ],
              const SizedBox(height: AppSpacing.lg),
              StreamBuilder<List<PlanPayment>>(
                stream: _payments,
                builder: (context, snap) => _PlanPayments(
                  payments: snap.data ?? const [],
                  planNames: {for (final p in plans) p.code: p.name},
                  t: _t,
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

/// Figma 52: subscription payments, separate from patient bills.
class _PlanPayments extends StatelessWidget {
  const _PlanPayments({
    required this.payments,
    required this.planNames,
    required this.t,
  });
  final List<PlanPayment> payments;
  final Map<String, String> planNames;
  final String Function(String) t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final head = theme.textTheme.labelSmall?.copyWith(
      color: AppColors.inkMuted,
      letterSpacing: 0.4,
    );
    final cell = theme.textTheme.bodySmall?.copyWith(color: AppColors.ink);
    Widget pad(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: child,
    );
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: _panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('planPaymentsTitle'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (payments.isEmpty)
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: AppColors.soft,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Text(
                t('noPlanPayments'),
                style: theme.textTheme.bodySmall,
              ),
            )
          else
            LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: box.maxWidth < 480 ? 480 : box.maxWidth,
                  ),
                  child: Table(
                    defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
                    border: const TableBorder(
                      horizontalInside: BorderSide(color: AppColors.softLine),
                    ),
                    children: [
                      TableRow(
                        decoration: const BoxDecoration(
                          color: AppColors.canvas,
                        ),
                        children: [
                          for (final k in const [
                            'paidOn',
                            'plan',
                            'amount',
                            'method',
                            'status',
                          ])
                            pad(Text(t(k).toUpperCase(), style: head)),
                        ],
                      ),
                      for (final p in payments)
                        TableRow(
                          children: [
                            pad(
                              Text(
                                p.receivedAt == null
                                    ? '—'
                                    : DateFormat.yMMMd().format(p.receivedAt!),
                                style: cell,
                              ),
                            ),
                            pad(
                              Text(
                                planNames[p.planCode] ?? p.planCode,
                                style: cell,
                              ),
                            ),
                            pad(Text(formatPaise(p.amountPaise), style: cell)),
                            pad(
                              Text(
                                p.method.isEmpty ? '—' : p.method.toUpperCase(),
                                style: cell,
                              ),
                            ),
                            pad(
                              Align(
                                alignment: Alignment.centerLeft,
                                child: AppStatusPill(t('billPaid')),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          Text(t('planPaymentsNote'), style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

/// Figma 51: review the plan change before the Razorpay checkout opens.
class _PlanReviewDialog extends StatelessWidget {
  const _PlanReviewDialog({
    required this.current,
    required this.selected,
    required this.price,
    required this.t,
  });
  final BillingPlan? current;
  final BillingPlan selected;
  final String price;
  final String Function(String) t;

  String _limit(BillingPlan? p, String key) =>
      p == null ? '—' : p.limits[key]?.toString() ?? t('unlimited');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final head = theme.textTheme.labelSmall?.copyWith(
      color: AppColors.inkMuted,
      letterSpacing: 0.4,
    );
    final cell = theme.textTheme.bodySmall?.copyWith(color: AppColors.ink);
    final rows = <(String, String, String)>[
      for (final (key, label) in const [
        ('clinical_records_per_month', 'clinicalRecords'),
        ('doctors', 'doctors'),
        ('staff', 'staffAccounts'),
        ('locations', 'locations'),
      ])
        (t(label), _limit(current, key), _limit(selected, key)),
      (
        t('aiAssistance'),
        current?.features['ai_drafts'] == true
            ? t('included')
            : t('notIncluded'),
        selected.features['ai_drafts'] == true
            ? t('included')
            : t('notIncluded'),
      ),
    ];
    Widget pad(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: child,
    );
    return AlertDialog(
      title: Text(t('reviewPlanTitle').replaceAll('{plan}', selected.name)),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Table(
                defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
                columnWidths: const {0: IntrinsicColumnWidth(flex: 2)},
                border: const TableBorder(
                  horizontalInside: BorderSide(color: AppColors.softLine),
                ),
                children: [
                  TableRow(
                    decoration: const BoxDecoration(color: AppColors.canvas),
                    children: [
                      pad(Text(t('feature').toUpperCase(), style: head)),
                      pad(
                        Text(
                          '${current?.name ?? '—'} · ${t('currentShort')}'
                              .toUpperCase(),
                          style: head,
                        ),
                      ),
                      pad(
                        Text(
                          '${selected.name} · ${t('selectedShort')}'
                              .toUpperCase(),
                          style: head,
                        ),
                      ),
                    ],
                  ),
                  for (final (label, a, b) in rows)
                    TableRow(
                      children: [
                        pad(Text(label, style: cell)),
                        pad(Text(a, style: cell)),
                        pad(Text(b, style: cell)),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: _panel(color: AppColors.soft),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(t('subtotal'), style: cell)),
                        Text(
                          price,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(t('reviewTaxNote'), style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(t('stayOnCurrent')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(t('continueToPayment')),
        ),
      ],
    );
  }
}

BoxDecoration _panel({Color color = AppColors.surface}) => BoxDecoration(
  color: color,
  borderRadius: BorderRadius.circular(AppRadius.lg),
  border: Border.all(color: AppColors.line),
);

/// Figma 24: "This month's clinical records" with a slim progress bar.
class _UsageCard extends StatelessWidget {
  const _UsageCard({required this.used, required this.limit, required this.t});
  final int used, limit;
  final String Function(String) t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reached = used >= limit;
    final remaining = (limit - used).clamp(0, limit);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: _panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('usageTitle'),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              Text(
                '$used / $limit',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
              AppStatusPill(
                reached
                    ? t('limitReachedTitle')
                    : t('remaining').replaceAll('{count}', '$remaining'),
                tone: reached ? AppStatusTone.warning : AppStatusTone.positive,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: limit == 0 ? 1 : (used / limit).clamp(0, 1).toDouble(),
              minHeight: 6,
              backgroundColor: AppColors.soft,
              color: reached ? AppColors.warning : AppColors.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            reached ? t('limitReachedBody') : t('usageNote'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// One plan as a Figma pricing card.
class _PlanCard extends StatelessWidget {
  const _PlanCard({
    this.plan,
    this.name,
    required this.price,
    required this.details,
    this.badge,
    this.current = false,
    this.currentLabel = '',
    this.action,
  });
  final BillingPlan? plan;
  final String? name;
  final String price, details, currentLabel;
  final String? badge;
  final bool current;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: _panel(color: current ? AppColors.soft : AppColors.surface),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            plan?.name ?? name ?? '',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (badge != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Align(
              alignment: Alignment.centerLeft,
              child: AppStatusPill(badge!),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Text(
            price,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(details, style: theme.textTheme.bodySmall),
          const SizedBox(height: AppSpacing.md),
          if (current)
            OutlinedButton(onPressed: null, child: Text(currentLabel))
          else
            ?action,
        ],
      ),
    );
  }
}

/// Figma 24: "What each plan includes".
class _PlanComparison extends StatelessWidget {
  const _PlanComparison({required this.plans, required this.t});
  final List<BillingPlan> plans;
  final String Function(String) t;

  String _limit(BillingPlan p, String key) =>
      p.limits[key]?.toString() ?? t('unlimited');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final head = theme.textTheme.labelSmall?.copyWith(
      color: AppColors.inkMuted,
      letterSpacing: 0.4,
    );
    final cell = theme.textTheme.bodySmall?.copyWith(color: AppColors.ink);
    final rows = <(String, List<String>, String)>[
      (
        t('clinicalRecords'),
        [for (final p in plans) _limit(p, 'clinical_records_per_month')],
        t('custom'),
      ),
      (
        t('doctors'),
        [for (final p in plans) _limit(p, 'doctors')],
        t('negotiated'),
      ),
      (
        t('staffAccounts'),
        [for (final p in plans) _limit(p, 'staff')],
        t('negotiated'),
      ),
      (
        t('locations'),
        [for (final p in plans) _limit(p, 'locations')],
        t('negotiated'),
      ),
      (
        t('aiAssistance'),
        [
          for (final p in plans)
            p.features['ai_drafts'] == true ? t('included') : t('notIncluded'),
        ],
        t('included'),
      ),
    ];
    Widget pad(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 10,
      ),
      child: child,
    );
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: _panel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('includesTitle'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: box.maxWidth < 560 ? 560 : box.maxWidth,
                ),
                child: Table(
                  defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
                  columnWidths: const {0: IntrinsicColumnWidth(flex: 2)},
                  border: const TableBorder(
                    horizontalInside: BorderSide(color: AppColors.softLine),
                  ),
                  children: [
                    TableRow(
                      decoration: const BoxDecoration(color: AppColors.canvas),
                      children: [
                        pad(Text(t('feature').toUpperCase(), style: head)),
                        for (final p in plans)
                          pad(Text(p.name.toUpperCase(), style: head)),
                        pad(Text(t('network').toUpperCase(), style: head)),
                      ],
                    ),
                    for (final (label, values, network) in rows)
                      TableRow(
                        children: [
                          pad(Text(label, style: cell)),
                          for (final v in values) pad(Text(v, style: cell)),
                          pad(Text(network, style: cell)),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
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
