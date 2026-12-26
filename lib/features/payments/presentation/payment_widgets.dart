import 'dart:async';

import 'package:barcode/barcode.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/design/clinic_brand.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/payments_repository.dart';
import '../../../core/platform/store_policy.dart';
import '../domain/upi.dart';
import 'bill_document.dart';
import 'upi_payment.dart';
import 'razorpay_checkout.dart';
import '../../ai_credits/data/ai_credits_repository.dart';
import '../../ai_credits/presentation/ai_credits_card.dart';
import '../../video_consult/data/video_consult_repository.dart';
import '../../video_consult/presentation/video_visits_card.dart';

String paymentText(BuildContext context, String key) =>
    context.tr('payments', key);

String formatPaise(int paise) =>
    NumberFormat.simpleCurrency(name: 'INR').format(rupees(paise));

typedef UrlOpener = Future<bool> Function(Uri url);

/// Android and iOS keep Razorpay's page inside the app (Custom Tabs /
/// Safari view); web and desktop open it in the browser.
Future<bool> _openExternal(Uri url) {
  final mobile =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  return launchUrl(
    url,
    mode: mobile ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication,
  );
}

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
                child: Center(child: AppSpinner()),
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
    this.checkout,
    this.purchasesAllowed,
    this.aiCredits,
  });
  final String clinicId;

  /// AI credit reads; tests pass a fake.
  final AiCreditsRepository? aiCredits;

  /// Store builds hide plan purchases; see [inAppPlanPurchasesAllowed].
  /// Tests pass a value.
  final bool? purchasesAllowed;
  final PaymentsRepository? repository;
  final UrlOpener? opener;

  /// Opens Razorpay Checkout in place; tests pass a fake.
  final CheckoutLauncher? checkout;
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

  @override
  void initState() {
    super.initState();
    _syncQuietly();
  }

  /// Best effort: only admins may sync, and Billing works without it.
  Future<void> _syncQuietly() async {
    try {
      await _repo.syncPlan();
    } on PaymentFailure {
      // Not an admin, payments off, or offline: the stored state stays.
    }
  }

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
    final started = await _repo.startPlan(plan.code);
    if (started.canOpenInApp) {
      final outcome = await (widget.checkout ?? openRazorpayCheckout)(
        SubscriptionCheckout(
          keyId: started.keyId,
          subscriptionId: started.subscriptionId,
          name: 'Uvilo',
          description: plan.name,
        ),
      );
      if (outcome != CheckoutOutcome.unsupported) {
        if (outcome == CheckoutOutcome.paid) await _syncQuietly();
        if (mounted) {
          setState(
            () => _message = switch (outcome) {
              CheckoutOutcome.paid => _t('planPaymentReceived'),
              CheckoutOutcome.failed => _t('checkoutFailed'),
              _ => '',
            },
          );
        }
        return;
      }
    }
    await openPaymentPage(started.url, opener: widget.opener);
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
      ('locations', 'locationSeats'),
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
  String? _interval;

  bool _isCurrent(BillingPlan plan, ClinicSubscription? sub) =>
      currentPlan(_lastPlans, sub)?.code == plan.code;

  /// On a plan Uvilo gave without payment.
  bool _isGift(ClinicSubscription? sub) {
    final code = currentPlan(_lastPlans, sub)?.code;
    return code != null &&
        sub != null &&
        sub.granted &&
        code == sub.grantPlanCode &&
        !(sub.active && sub.planCode == code);
  }

  /// The status pill on the "Your plan" card.
  (String, AppStatusTone)? _status(
    ClinicSubscription? sub,
    BillingPlan? current,
  ) {
    if (sub != null && sub.awaitingCheckout) {
      return (_t('statusAwaitingPayment'), AppStatusTone.info);
    }
    if (sub != null && sub.active) {
      if (sub.status == 'pending') {
        return (_t('statusPaymentDue'), AppStatusTone.warning);
      }
      if (sub.endsAtCycleEnd) {
        return (_t('statusEnding'), AppStatusTone.warning);
      }
      return (_t('statusActive'), AppStatusTone.positive);
    }
    if (current != null) return (_t('statusActive'), AppStatusTone.positive);
    return null;
  }

  /// The line under the plan name: when it renews or ends, or what to do.
  String _detail(
    ClinicSubscription? sub,
    BillingPlan? current,
    List<BillingPlan> plans,
  ) {
    final until = sub?.currentEnd == null
        ? ''
        : DateFormat.yMMMd().format(sub!.currentEnd!);
    if (sub != null && sub.awaitingCheckout) {
      return '${sub.planName}: ${_t('checkoutPending')}';
    }
    if (_isGift(sub)) {
      final end = sub!.grantUntil;
      return end == null
          ? _t('giftPlan')
          : '${_t('giftPlan')} · ${_t('accessUntil')} ${DateFormat.yMMMd().format(end)}';
    }
    if (sub != null && sub.active) {
      if (sub.status == 'pending') return _t('renewalFailed');
      if (until.isEmpty) return '';
      final line = sub.endsAtCycleEnd
          ? '${_t('accessUntil')} $until'
          : '${_t('renewsOn')} $until';
      return line[0].toUpperCase() + line.substring(1);
    }
    if (sub != null && sub.status.isNotEmpty && sub.planName.isNotEmpty) {
      return '${sub.planName}: ${_t('planEnded')}';
    }
    return '';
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
        final canChoose = sub == null || !sub.active || sub.endsAtCycleEnd;
        final hasYearly = plans.any((p) => p.interval == 'yearly');
        final hasMonthly = plans.any(
          (p) => !p.isFree && p.interval != 'yearly',
        );
        final current = plans.where((p) => _isCurrent(p, sub)).firstOrNull;
        final interval = hasYearly && hasMonthly
            ? (_interval ??
                  (current != null && !current.isFree
                      ? current.interval
                      : 'monthly'))
            : (hasYearly ? 'yearly' : 'monthly');
        final shown = [
          for (final p in plans)
            if (p.isFree || (p.interval == 'yearly') == (interval == 'yearly'))
              p,
        ];
        const records = 'clinical_records_per_month';
        final recordLimit =
            sub != null && sub.granted && sub.grantLimits.containsKey(records)
            ? sub.grantLimits[records]
            : current?.limits[records];
        final theme = Theme.of(context);
        final canBuy = widget.purchasesAllowed ?? inAppPlanPurchasesAllowed;
        return AppSection(
          title: _t('planTitle'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CurrentPlanCard(
                name:
                    current?.name ??
                    (sub != null && sub.planName.isNotEmpty
                        ? sub.planName
                        : _t('noPlan')),
                // Store builds never show prices (Apple 3.1.1, Play Payments).
                price: !canBuy || _isGift(sub)
                    ? ''
                    : current != null
                    ? _price(current)
                    : (sub != null && sub.amountPaise > 0
                          ? formatPaise(sub.amountPaise)
                          : ''),
                status: _status(sub, current),
                detail: _detail(sub, current, plans),
                t: _t,
                actions: [
                  if (sub != null && sub.active && !sub.endsAtCycleEnd)
                    TextButton(
                      onPressed: _busy ? null : _cancel,
                      child: Text(_t('cancelPlan')),
                    ),
                  if (canBuy &&
                      sub != null &&
                      sub.awaitingCheckout &&
                      sub.checkoutUrl.isNotEmpty)
                    FilledButton(
                      onPressed: () => openPaymentPage(
                        sub.checkoutUrl,
                        opener: widget.opener,
                      ),
                      child: Text(_t('openCheckout')),
                    ),
                ],
              ),
              if (recordLimit != null) ...[
                const SizedBox(height: AppSpacing.md),
                StreamBuilder<int>(
                  stream: _usage,
                  builder: (context, snap) => _UsageCard(
                    used: snap.data ?? 0,
                    limit: recordLimit,
                    canBuy: canBuy,
                    t: _t,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              AiCreditsCard(
                clinicId: widget.clinicId,
                planCode:
                    current?.code ??
                    (sub != null && sub.active ? sub.planCode : 'free'),
                canBuy: canBuy,
                payments: _repo,
                repository: widget.aiCredits,
                openPage: (url) => openPaymentPage(url, opener: widget.opener),
              ),
              if (clinicVideoEnabled) ...[
                const SizedBox(height: AppSpacing.md),
                VideoVisitsCard(
                  clinicId: widget.clinicId,
                  planCode:
                      current?.code ??
                      (sub != null && sub.active ? sub.planCode : 'free'),
                  canBuy: canBuy,
                  payments: _repo,
                  openPage: (url) =>
                      openPaymentPage(url, opener: widget.opener),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              if (!canBuy)
                Text(
                  _t('plansManagedOutsideApp'),
                  style: theme.textTheme.bodyMedium,
                )
              else if (plans.isEmpty)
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
                        action: plan.isFree
                            ? null
                            : _isCurrent(plan, sub)
                            ? (sub!.endsAtCycleEnd
                                  ? FilledButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _choose(plan),
                                      child: Text(_t('renewPlan')),
                                    )
                                  : null)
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
          AppHeading(
            level: 2,
            child: Text(
              t('planPaymentsTitle'),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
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

BoxDecoration _panel({
  Color color = AppColors.surface,
  Color border = AppColors.line,
  double width = 1,
}) => BoxDecoration(
  color: color,
  borderRadius: BorderRadius.circular(AppRadius.lg),
  border: Border.all(color: border, width: width),
);

/// Figma 24: "This month's clinical records" with a slim progress bar.
class _UsageCard extends StatelessWidget {
  const _UsageCard({
    required this.used,
    required this.limit,
    required this.canBuy,
    required this.t,
  });
  final int used, limit;
  final bool canBuy;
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
            borderRadius: BorderRadius.circular(AppRadius.xs),
            child: LinearProgressIndicator(
              value: limit == 0 ? 1 : (used / limit).clamp(0, 1).toDouble(),
              minHeight: 6,
              backgroundColor: AppColors.soft,
              color: reached ? AppColors.warning : AppColors.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            reached
                ? t(canBuy ? 'limitReachedBody' : 'limitReachedRenews')
                : t('usageNote'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// "Your plan": which plan the clinic is on, its state and what happens next.
class _CurrentPlanCard extends StatelessWidget {
  const _CurrentPlanCard({
    required this.name,
    required this.price,
    required this.status,
    required this.detail,
    required this.actions,
    required this.t,
  });
  final String name, price, detail;
  final (String, AppStatusTone)? status;
  final List<Widget> actions;
  final String Function(String) t;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: _panel(border: AppColors.primary),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            t('yourPlan').toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.inkMuted,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppHeading(
                level: 2,
                child: Text(
                  name,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (status != null) AppStatusPill(status!.$1, tone: status!.$2),
            ],
          ),
          if (price.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(price, style: theme.textTheme.titleMedium),
          ],
          if (detail.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(detail, style: theme.textTheme.bodyMedium),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(spacing: AppSpacing.sm, children: actions),
          ],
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
      decoration: _panel(
        color: current ? AppColors.soft : AppColors.surface,
        border: current ? AppColors.primary : AppColors.line,
        width: current ? 2 : 1,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (current) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: AppStatusPill(currentLabel),
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          AppHeading(
            level: 2,
            child: Text(
              plan?.name ?? name ?? '',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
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
          AppHeading(
            level: 2,
            child: Text(
              t('includesTitle'),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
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
    this.onAskAboutBill,
    this.clinic,
  });
  final String clinicId, patientId;

  /// For tests; defaults to the clinic in the store.
  final Future<ClinicProfile> Function()? clinic;
  final PaymentsRepository? repository;

  /// Figma 66: lets the patient ask the clinic about a bill.
  final void Function(ClinicInvoice invoice)? onAskAboutBill;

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

  /// The clinic, for its UPI ID. Null until loaded, or when it cannot be.
  ClinicProfile? _clinic;

  @override
  void initState() {
    super.initState();
    unawaited(_loadClinic());
  }

  Future<void> _loadClinic() async {
    try {
      final clinic =
          await (widget.clinic ?? () => loadBillClinic(widget.clinicId))();
      if (mounted) setState(() => _clinic = clinic);
    } catch (_) {
      // The bills and the other ways to pay still work.
    }
  }

  bool _hasQr(ClinicInvoice invoice) =>
      _clinic != null && upiLink(_clinic!, invoice) != null;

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

  String? _selectedId;

  @override
  Widget build(BuildContext context) {
    String t(String key) => paymentText(context, key);
    String money(double value) => formatPaise((value * 100).round());
    return StreamBuilder<List<ClinicInvoice>>(
      stream: _invoices,
      builder: (context, snapshot) {
        final invoices = snapshot.data ?? const <ClinicInvoice>[];
        final unpaid = invoices.where((i) => i.balance >= 1).toList();
        final year = DateTime.now().year;
        final paidThisYear = invoices
            .where((i) => i.issuedAt.year == year)
            .fold<double>(0, (sum, i) => sum + i.amountPaid);
        ClinicInvoice? selected;
        for (final i in invoices) {
          if (i.id == _selectedId) selected = i;
        }
        selected ??= unpaid.firstOrNull ?? invoices.firstOrNull;
        final summary = ResponsiveGrid(
          minimumItemWidth: 240,
          compactMinimumItemWidth: 150,
          spacing: AdaptiveTheme.isCompact(context)
              ? AppSpacing.sm
              : AppSpacing.md,
          children: [
            _BillTotalCard(
              label: t('outstanding'),
              value: money(unpaid.fold<double>(0, (s, i) => s + i.balance)),
              badge: t('unpaidCount').replaceAll('{count}', '${unpaid.length}'),
              tone: unpaid.isEmpty
                  ? AppStatusTone.positive
                  : AppStatusTone.warning,
            ),
            _BillTotalCard(
              label: t('paidThisYear'),
              value: money(paidThisYear),
              tone: AppStatusTone.positive,
            ),
          ],
        );
        final history = _BillHistory(
          invoices: invoices,
          selectedId: selected?.id,
          busyId: _busyId,
          money: money,
          onSelect: (i) => setState(() => _selectedId = i.id),
          onPay: _pay,
          payOnline: (i) => !_hasQr(i),
        );
        final detail = selected == null
            ? null
            : _BillDetail(
                invoice: selected,
                money: money,
                clinic: _hasQr(selected) ? _clinic : null,
                onAsk: widget.onAskAboutBill,
                onPrint: (invoice) => showBill(
                  context,
                  clinicId: widget.clinicId,
                  invoice: invoice,
                ),
              );
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final main = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                summary,
                const SizedBox(height: AppSpacing.md),
                history,
                if (_message.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Text(_message),
                  ),
              ],
            );
            if (detail == null) return main;
            if (!wide) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  main,
                  const SizedBox(height: AppSpacing.md),
                  detail,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: main),
                const SizedBox(width: AppSpacing.md),
                SizedBox(width: 320, child: detail),
              ],
            );
          },
        );
      },
    );
  }
}

BoxDecoration _billPanel() => BoxDecoration(
  color: AppColors.surface,
  borderRadius: BorderRadius.circular(AppRadius.lg),
  border: Border.all(color: AppColors.line),
);

class _BillTotalCard extends StatelessWidget {
  const _BillTotalCard({
    required this.label,
    required this.value,
    required this.tone,
    this.badge,
  });
  final String label, value;
  final String? badge;
  final AppStatusTone tone;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final compact = AdaptiveTheme.isCompact(context);
    final amount = Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
    );
    return Container(
      padding: EdgeInsets.all(compact ? 12 : AppSpacing.md),
      decoration: _billPanel(),
      // Phones: badge under the amount so two cards fit side by side.
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelSmall?.copyWith(color: AppColors.inkMuted),
                ),
                const SizedBox(height: AppSpacing.xs),
                amount,
                if (badge != null) ...[
                  const SizedBox(height: AppSpacing.xs),
                  AppStatusPill(badge!, tone: tone),
                ],
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label.toUpperCase(),
                        style: text.labelSmall?.copyWith(
                          color: AppColors.inkMuted,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      amount,
                    ],
                  ),
                ),
                if (badge != null) AppStatusPill(badge!, tone: tone),
              ],
            ),
    );
  }
}

class _BillHistory extends StatelessWidget {
  const _BillHistory({
    required this.invoices,
    required this.selectedId,
    required this.busyId,
    required this.money,
    required this.onSelect,
    required this.onPay,
    required this.payOnline,
  });
  final List<ClinicInvoice> invoices;
  final String? selectedId, busyId;
  final String Function(double) money;
  final ValueChanged<ClinicInvoice> onSelect, onPay;

  /// False when the bill shows the clinic's own UPI QR instead.
  final bool Function(ClinicInvoice) payOnline;

  @override
  Widget build(BuildContext context) {
    String t(String key) => paymentText(context, key);
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    final muted = text.labelSmall?.copyWith(color: AppColors.inkMuted);
    final compact = AdaptiveTheme.isCompact(context);
    Widget action(ClinicInvoice invoice) =>
        invoice.balance >= 1 && payOnline(invoice)
        ? OutlinedButton(
            onPressed: busyId == null ? () => onPay(invoice) : null,
            child: Text(t('payNow')),
          )
        : TextButton(
            onPressed: () => onSelect(invoice),
            child: Text(t('viewBill')),
          );
    return Container(
      padding: EdgeInsets.all(compact ? 12 : AppSpacing.md),
      decoration: _billPanel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppHeading(
            level: 2,
            child: Text(
              t('myBills'),
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (invoices.isEmpty)
            Text(t('noBills'))
          else if (compact)
            // Phones: one two-line row per bill instead of a squeezed table.
            for (final invoice in invoices)
              InkWell(
                onTap: () => onSelect(invoice),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: invoice.id == selectedId ? AppColors.soft : null,
                    border: const Border(
                      bottom: BorderSide(color: AppColors.line),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              money(invoice.total),
                              style: text.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  DateFormat.yMMMd(
                                    locale,
                                  ).format(invoice.issuedAt),
                                  style: muted,
                                ),
                                _BillStatusPill(invoice: invoice),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      action(invoice),
                    ],
                  ),
                ),
              )
          else ...[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: 6,
              ),
              color: AppColors.canvas,
              child: Row(
                children: [
                  Expanded(flex: 3, child: Text(t('billDate'), style: muted)),
                  Expanded(flex: 2, child: Text(t('status'), style: muted)),
                  Expanded(flex: 2, child: Text(t('amount'), style: muted)),
                  const SizedBox(width: 110),
                ],
              ),
            ),
            for (final invoice in invoices)
              InkWell(
                onTap: () => onSelect(invoice),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: invoice.id == selectedId ? AppColors.soft : null,
                    border: const Border(
                      bottom: BorderSide(color: AppColors.line),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          DateFormat.yMMMd(locale).format(invoice.issuedAt),
                          style: text.bodyMedium,
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _BillStatusPill(invoice: invoice),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          money(invoice.total),
                          style: text.bodyMedium,
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: action(invoice),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _BillStatusPill extends StatelessWidget {
  const _BillStatusPill({required this.invoice});
  final ClinicInvoice invoice;

  @override
  Widget build(BuildContext context) {
    String t(String key) => paymentText(context, key);
    if (invoice.isCancelled) {
      return AppStatusPill(t('billCancelled'), tone: AppStatusTone.neutral);
    }
    if (invoice.balance < 1) {
      return AppStatusPill(t('billPaid'), tone: AppStatusTone.positive);
    }
    return AppStatusPill(
      t(invoice.amountPaid > 0 ? 'partPaid' : 'unpaid'),
      tone: AppStatusTone.warning,
    );
  }
}

class _BillDetail extends StatelessWidget {
  const _BillDetail({
    required this.invoice,
    required this.money,
    required this.onPrint,
    this.onAsk,
    this.clinic,
  });

  /// Set when the bill can be paid by the clinic's own UPI QR.
  final ClinicProfile? clinic;
  final void Function(ClinicInvoice invoice) onPrint;
  final ClinicInvoice invoice;
  final String Function(double) money;
  final void Function(ClinicInvoice invoice)? onAsk;

  @override
  Widget build(BuildContext context) {
    String t(String key) => paymentText(context, key);
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    Widget line(String label, String value, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style ?? text.bodySmall)),
          Text(value, style: style ?? text.bodySmall),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: _billPanel(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: AppHeading(
                  level: 2,
                  child: Text(
                    t('selectedBill'),
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              _BillStatusPill(invoice: invoice),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          AppDetail(
            label: t('billDate'),
            value: DateFormat.yMMMd(locale).format(invoice.issuedAt),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            t('lineItems').toUpperCase(),
            style: text.labelSmall?.copyWith(color: AppColors.inkMuted),
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final item in invoice.lines)
            Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.xs),
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.canvas,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.description.isEmpty ? item.type : item.description,
                      style: text.bodySmall,
                    ),
                  ),
                  Text(money(item.amount), style: text.bodySmall),
                ],
              ),
            ),
          const Divider(color: AppColors.line),
          line(
            t('total'),
            money(invoice.total),
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (invoice.amountPaid > 0)
            line(t('amountPaid'), money(invoice.amountPaid)),
          if (invoice.balance >= 1)
            line(
              t('balanceDue'),
              money(invoice.balance),
              style: text.titleSmall?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          if (clinic != null) ...[
            const SizedBox(height: AppSpacing.md),
            UpiQr(clinic: clinic!, invoice: invoice),
            const SizedBox(height: AppSpacing.xs),
            Text(
              t('upiPatientNote'),
              textAlign: TextAlign.center,
              style: text.bodySmall,
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            key: const ValueKey('print-bill'),
            onPressed: () => onPrint(invoice),
            icon: const Icon(Icons.print_outlined, size: 18),
            label: Text(t('printBill')),
          ),
          if (onAsk != null) ...[
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              key: const ValueKey('ask-about-bill'),
              onPressed: () => onAsk!(invoice),
              icon: const Icon(Icons.help_outline, size: 18),
              label: Text(context.tr('review', 'askAboutBill')),
            ),
          ],
        ],
      ),
    );
  }
}

/// Figma 44 "Payment verification and receipt": staff record money the
/// clinic received outside Uvilo (cash, UPI, card or bank), after checking
/// it, then see a receipt summary. Online payments are recorded by the
/// Razorpay webhook instead, never here.
Future<void> showRecordPaymentDialog(
  BuildContext context, {
  required ClinicInvoice invoice,
  required Future<void> Function(ClinicInvoice updated) save,
  String recordedBy = '',
  void Function(ClinicInvoice updated)? onPrint,
  String method = 'cash',
}) => showDialog<void>(
  context: context,
  builder: (_) => _RecordPaymentDialog(
    invoice: invoice,
    save: save,
    recordedBy: recordedBy,
    onPrint: onPrint,
    method: method,
  ),
);

class _RecordPaymentDialog extends StatefulWidget {
  const _RecordPaymentDialog({
    required this.invoice,
    required this.save,
    required this.recordedBy,
    this.onPrint,
    this.method = 'cash',
  });
  final String method;
  final ClinicInvoice invoice;
  final Future<void> Function(ClinicInvoice updated) save;
  final String recordedBy;

  /// Opens the receipt to print or share, once the payment is recorded.
  final void Function(ClinicInvoice updated)? onPrint;

  @override
  State<_RecordPaymentDialog> createState() => _RecordPaymentDialogState();
}

enum _RecordStep { enter, confirm, receipt }

class _RecordPaymentDialogState extends State<_RecordPaymentDialog> {
  static const methods = ['cash', 'upi', 'card', 'bank'];
  late final _amount = TextEditingController(
    text: widget.invoice.balance.toStringAsFixed(
      widget.invoice.balance.truncateToDouble() == widget.invoice.balance
          ? 0
          : 2,
    ),
  );
  final _reference = TextEditingController();
  final _form = GlobalKey<FormState>();
  late String _method = widget.method;
  final _errorKey = GlobalKey();
  bool _checkedReceipt = false;
  bool _checkedNoDuplicate = false;
  _RecordStep _step = _RecordStep.enter;
  bool _saving = false;
  String _error = '';
  DateTime? _recordedAt;
  ClinicInvoice? _recorded;

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  double get _value => double.tryParse(_amount.text.trim()) ?? 0;

  String _money(double v) => formatPaise((v * 100).round());

  void _review() {
    if (!_form.currentState!.validate()) return;
    if (!_checkedReceipt || !_checkedNoDuplicate) {
      setState(() => _error = paymentText(context, 'recordTickBoth'));
      // On a short screen the message is below the fold.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final message = _errorKey.currentContext;
        if (message != null) Scrollable.ensureVisible(message);
      });
      return;
    }
    setState(() {
      _error = '';
      _step = _RecordStep.confirm;
    });
  }

  Future<void> _confirm() async {
    final i = widget.invoice;
    final paid = i.amountPaid + _value;
    final now = DateTime.now();
    final line = [
      'Received ${_money(_value)}',
      _method.toUpperCase(),
      if (_reference.text.trim().isNotEmpty) 'ref ${_reference.text.trim()}',
      DateFormat('d MMM y HH:mm').format(now),
      if (widget.recordedBy.isNotEmpty) 'by ${widget.recordedBy}',
    ].join(' · ');
    final updated = ClinicInvoice(
      id: i.id,
      patientId: i.patientId,
      patientName: i.patientName,
      lines: i.lines,
      issuedAt: i.issuedAt,
      amountPaid: paid,
      status: paid >= i.total
          ? InvoiceStatus.paid
          : paid > 0
          ? InvoiceStatus.partiallyPaid
          : InvoiceStatus.unpaid,
      paymentMethod: _method,
      notes: [if (i.notes.trim().isNotEmpty) i.notes.trim(), line].join('\n'),
    );
    setState(() => _saving = true);
    try {
      await widget.save(updated);
      if (!mounted) return;
      setState(() {
        _recordedAt = now;
        _recorded = updated;
        _step = _RecordStep.receipt;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = paymentText(context, 'recordFailed'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => paymentText(context, key);
    final text = Theme.of(context).textTheme;
    final i = widget.invoice;
    final locale = Localizations.localeOf(context).toString();
    Widget summary() => Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            i.patientName,
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          Text(
            DateFormat.yMMMd(locale).add_jm().format(i.issuedAt),
            style: text.bodySmall,
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final line in i.lines)
            Row(
              children: [
                Expanded(child: Text(line.description, style: text.bodySmall)),
                Text(_money(line.amount), style: text.bodySmall),
              ],
            ),
          const Divider(color: AppColors.line),
          Row(
            children: [
              Expanded(child: Text(t('total'), style: text.bodyMedium)),
              Text(_money(i.total), style: text.bodyMedium),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  t('balanceDue'),
                  style: text.bodyMedium?.copyWith(color: AppColors.primary),
                ),
              ),
              Text(
                _money(i.balance),
                style: text.bodyMedium?.copyWith(color: AppColors.primary),
              ),
            ],
          ),
        ],
      ),
    );
    final Widget body;
    final List<Widget> actions;
    switch (_step) {
      case _RecordStep.enter:
        body = Form(
          key: _form,
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              summary(),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: t('recordAmount'),
                  prefixText: '₹ ',
                ),
                validator: (_) => _value <= 0 || _value > i.balance + 0.001
                    ? t(
                        'recordAmountRule',
                      ).replaceAll('{max}', _money(i.balance))
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              DropdownButtonFormField<String>(
                initialValue: _method,
                decoration: InputDecoration(labelText: t('method')),
                items: [
                  for (final m in methods)
                    DropdownMenuItem(value: m, child: Text(t('method_$m'))),
                ],
                onChanged: (v) => setState(() => _method = v ?? _method),
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: _reference,
                decoration: InputDecoration(
                  labelText: t('recordReference'),
                  helperText: t('recordReferenceHelp'),
                ),
                validator: (v) => _method != 'cash' && (v ?? '').trim().isEmpty
                    ? t('recordReferenceNeeded')
                    : null,
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _checkedReceipt,
                onChanged: (v) => setState(() => _checkedReceipt = v ?? false),
                title: Text(t('recordCheckReceived'), style: text.bodySmall),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _checkedNoDuplicate,
                onChanged: (v) =>
                    setState(() => _checkedNoDuplicate = v ?? false),
                title: Text(t('recordCheckNoDuplicate'), style: text.bodySmall),
              ),
            ],
          ),
        );
        actions = [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(t('close')),
          ),
          FilledButton(onPressed: _review, child: Text(t('recordReview'))),
        ];
      case _RecordStep.confirm:
        body = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppHeading(
              level: 2,
              child: Text(
                t('recordConfirmTitle').replaceAll('{amount}', _money(_value)),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppDetail(
              label: t('method'),
              value: [
                t('method_$_method'),
                if (_reference.text.trim().isNotEmpty) _reference.text.trim(),
              ].join(' · '),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(t('recordConfirmBody'), style: text.bodySmall),
          ],
        );
        actions = [
          TextButton(
            onPressed: _saving
                ? null
                : () => setState(() => _step = _RecordStep.enter),
            child: Text(t('recordBack')),
          ),
          FilledButton(
            onPressed: _saving ? null : _confirm,
            child: Text(t('recordConfirm')),
          ),
        ];
      case _RecordStep.receipt:
        final paid = i.amountPaid + _value;
        body = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const ClinicLogo(size: 28),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  ClinicBrand.name,
                  style: text.titleSmall?.copyWith(color: AppColors.primary),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            AppStatusPill(t('recordDone'), tone: AppStatusTone.positive),
            const SizedBox(height: AppSpacing.sm),
            AppHeading(
              level: 2,
              child: Text(
                t('recordReceiptTitle').replaceAll('{amount}', _money(_value)),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            AppDetail(label: t('patient'), value: i.patientName),
            const SizedBox(height: AppSpacing.xs),
            AppDetail(
              label: t('recordReceivedDue'),
              value:
                  '${_money(paid)} · ${_money((i.total - paid).clamp(0, double.infinity))}',
            ),
            const SizedBox(height: AppSpacing.xs),
            AppDetail(
              label: t('method'),
              value: [
                t('method_$_method'),
                if (_reference.text.trim().isNotEmpty) _reference.text.trim(),
              ].join(' · '),
            ),
            const SizedBox(height: AppSpacing.xs),
            AppDetail(
              label: t('recordRecordedAt'),
              value: [
                if (widget.recordedBy.isNotEmpty) widget.recordedBy,
                DateFormat.yMMMd(locale).add_jm().format(_recordedAt!),
              ].join(' · '),
            ),
          ],
        );
        actions = [
          if (widget.onPrint != null)
            TextButton.icon(
              icon: const Icon(Icons.print_outlined, size: 18),
              label: Text(t('printReceipt')),
              onPressed: () => widget.onPrint!(_recorded!),
            ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(t('close')),
          ),
        ];
    }
    return AlertDialog(
      title: Text(t('recordTitle')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              body,
              if (_error.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  _error,
                  key: _errorKey,
                  style: text.bodySmall?.copyWith(color: AppColors.danger),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: actions,
    );
  }
}
