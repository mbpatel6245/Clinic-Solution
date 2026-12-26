import 'package:clinic_solution/core/store/store.dart';
import 'package:flutter/foundation.dart';

import '../../../core/platform/scoped_clinic_callable.dart';

/// Rupees from paise, for display only. Money is counted in paise.
double rupees(int paise) => paise / 100;

int _int(Object? v) => v is num ? v.round() : int.tryParse('$v') ?? 0;

@immutable
class PaymentLink {
  const PaymentLink({
    required this.id,
    required this.url,
    required this.amountPaise,
    this.status = 'created',
  });
  factory PaymentLink.fromMap(Map<String, dynamic> m, String id) => PaymentLink(
    id: id,
    url: '${m['short_url'] ?? ''}',
    amountPaise: _int(m['amount_paise']),
    status: '${m['status'] ?? 'created'}',
  );
  final String id, url, status;
  final int amountPaise;
  bool get paid => status == 'paid';
}

@immutable
class BillingPlan {
  const BillingPlan({
    required this.code,
    required this.name,
    required this.amountPaise,
    required this.interval,
    this.features = const {},
    this.limits = const {},
  });
  final String code, name, interval;
  final int amountPaise;
  final Map<String, bool> features;

  /// Caps such as `doctors`, `staff` and `clinical_records_per_month`.
  final Map<String, int> limits;

  /// The Free plan applies to every clinic without a paid plan.
  bool get isFree => amountPaise == 0;
}

/// The plans the platform owner offers, from `platform_settings/billing`.
List<BillingPlan> plansFrom(Map<String, dynamic>? data) {
  final plans = data?['plans'];
  if (plans is! Map) return const [];
  final result = <BillingPlan>[];
  for (final entry in plans.entries) {
    final v = entry.value;
    if (v is! Map || v['active'] == false) continue;
    final features = v['features'];
    final limits = v['limits'];
    result.add(
      BillingPlan(
        code: '${entry.key}',
        name: '${v['name'] ?? entry.key}',
        amountPaise: _int(v['amount_paise']),
        interval: '${v['interval'] ?? 'monthly'}',
        features: {
          if (features is Map)
            for (final f in features.entries) '${f.key}': f.value == true,
        },
        limits: {
          if (limits is Map)
            for (final l in limits.entries)
              if (l.value is num) '${l.key}': (l.value as num).toInt(),
        },
      ),
    );
  }
  result.sort((a, b) => a.amountPaise.compareTo(b.amountPaise));
  return result;
}

double _monthly(BillingPlan p) =>
    p.amountPaise / (p.interval == 'yearly' ? 12 : 1);

/// The plan that applies now, by the server's rule (entitlements.ts): the
/// better of the paid plan and one Uvilo gave, otherwise Free.
BillingPlan? currentPlan(List<BillingPlan> plans, ClinicSubscription? sub) {
  BillingPlan? find(String code) =>
      plans.where((p) => p.code == code).firstOrNull;
  final paid = sub != null && sub.active ? find(sub.planCode) : null;
  final given = sub != null && sub.granted && sub.grantPlanCode.isNotEmpty
      ? find(sub.grantPlanCode)
      : null;
  if (given != null && (paid == null || _monthly(given) >= _monthly(paid))) {
    return given;
  }
  // A paid plan that is no longer offered still applies.
  if (paid != null || sub?.active == true) return paid;
  return plans.where((p) => p.isFree).firstOrNull;
}

/// One Razorpay renewal charge, recorded by the server webhook.
@immutable
class PlanPayment {
  const PlanPayment({
    required this.id,
    required this.planCode,
    required this.amountPaise,
    this.method = '',
    this.receivedAt,
  });
  factory PlanPayment.fromMap(Map<String, dynamic> m, String id) {
    final at = m['received_at'];
    return PlanPayment(
      id: id,
      planCode: '${m['plan_code'] ?? ''}',
      amountPaise: _int(m['amount_paise']),
      method: '${m['method'] ?? ''}',
      receivedAt: at is Timestamp ? at.toDate() : null,
    );
  }
  final String id, planCode, method;
  final int amountPaise;
  final DateTime? receivedAt;
}

@immutable
class ClinicSubscription {
  const ClinicSubscription({
    required this.status,
    required this.planCode,
    required this.planName,
    required this.amountPaise,
    this.checkoutUrl = '',
    this.currentEnd,
    this.cancelAtCycleEnd = false,
    this.grantPlanCode = '',
    this.grantUntil,
    this.grantLimits = const {},
  });
  factory ClinicSubscription.fromMap(Map<String, dynamic> m) {
    final end = _int(m['current_end']);
    final grant = m['override'] is Map ? m['override'] as Map : const {};
    final until = _int(grant['until']);
    final limits = grant['limits'];
    return ClinicSubscription(
      status: '${m['status'] ?? ''}',
      planCode: '${m['plan_code'] ?? ''}',
      planName: '${m['plan_name'] ?? ''}',
      amountPaise: _int(m['amount_paise']),
      checkoutUrl: '${m['short_url'] ?? ''}',
      currentEnd: end > 0
          ? DateTime.fromMillisecondsSinceEpoch(end * 1000)
          : null,
      cancelAtCycleEnd: m['cancel_at_cycle_end'] == true,
      grantPlanCode: '${grant['plan_code'] ?? ''}',
      grantUntil: until > 0
          ? DateTime.fromMillisecondsSinceEpoch(until * 1000)
          : null,
      grantLimits: {
        if (limits is Map)
          for (final l in limits.entries)
            '${l.key}': l.value is num ? (l.value as num).toInt() : null,
      },
    );
  }

  /// A plan (and limits; null means no limit) Uvilo gave this clinic without
  /// payment, until [grantUntil] when that is set.
  final String grantPlanCode;
  final DateTime? grantUntil;
  final Map<String, int?> grantLimits;
  bool get granted => grantUntil == null || grantUntil!.isAfter(DateTime.now());
  final String status, planCode, planName, checkoutUrl;
  final int amountPaise;
  final DateTime? currentEnd;
  final bool cancelAtCycleEnd;

  /// Paid up, or Razorpay is retrying a failed renewal. A subscription whose
  /// paid cycles are all used up (`completed`) stays in effect until the end
  /// of the period it paid for.
  bool get active =>
      const {'authenticated', 'active', 'pending'}.contains(status) ||
      (status == 'completed' &&
          currentEnd != null &&
          currentEnd!.isAfter(DateTime.now()));

  /// The plan stops at the end of this period unless the clinic renews.
  bool get endsAtCycleEnd => cancelAtCycleEnd || status == 'completed';

  /// Checkout opened but not finished yet.
  bool get awaitingCheckout => status == 'created';
}

/// What the server returns when a clinic starts a plan: the hosted page
/// address, and what the app needs to open Razorpay Checkout in place.
@immutable
class PlanCheckout {
  const PlanCheckout({
    required this.url,
    this.subscriptionId = '',
    this.keyId = '',
  });
  factory PlanCheckout.fromMap(Map<String, dynamic> m) => PlanCheckout(
    url: '${m['url'] ?? ''}',
    subscriptionId: '${m['subscriptionId'] ?? ''}',
    keyId: '${m['keyId'] ?? ''}',
  );
  final String url, subscriptionId, keyId;

  /// Razorpay Checkout needs the public key id and the subscription id.
  bool get canOpenInApp =>
      keyId.startsWith('rzp_') && subscriptionId.startsWith('sub_');
}

/// Why a payment action failed, as a label key in the `payments` namespace.
class PaymentFailure implements Exception {
  const PaymentFailure(this.key);
  final String key;
}

typedef PaymentCommand =
    Future<Map<String, dynamic>> Function(Map<String, Object?> input);

/// Reads payment state from the store; every change goes through the
/// server's `paymentCommand`, and money is recorded only by its webhook.
class PaymentsRepository {
  PaymentsRepository(
    this.clinicId, {
    ClinicStore? store,
    PaymentCommand? command,
  }) : _store = store,
       _command = command ?? _callable(clinicId);

  final String clinicId;
  final ClinicStore? _store;
  ClinicStore get _db => _store ?? ClinicStore.instance;
  final PaymentCommand _command;

  static PaymentCommand _callable(String clinicId) => (input) async {
    final transport = ScopedClinicCallable(clinicId);
    try {
      return await transport.call('paymentCommand', input);
    } finally {
      transport.close();
    }
  };

  DocumentReference<Map<String, dynamic>> get _clinic =>
      _db.collection('clinics').doc(clinicId);

  Future<Map<String, dynamic>> _run(Map<String, Object?> input) async {
    try {
      return await _command(input);
    } on ClinicCallableFailure catch (e) {
      throw PaymentFailure(switch (e.message) {
        'payments-disabled' => 'disabled',
        // The product owner paused online payments, or this clinic's monthly share.
        final m when m.startsWith('paid-service-') => 'paused',
        'nothing-to-pay' => 'nothingToPay',
        'bill-cancelled' => 'billIsCancelled',
        'bill-has-payment' => 'billHasPayment',
        'already-subscribed' => 'alreadySubscribed',
        'plan-unavailable' => 'planUnavailable',
        'no-active-plan' => 'noActivePlan',
        'payment-provider-rejected' => 'providerRejected',
        'pack-unavailable' => 'packUnavailable',
        _ => e.code == 'permission-denied' ? 'notAllowed' : 'tryAgain',
      });
    } catch (_) {
      throw const PaymentFailure('tryAgain');
    }
  }

  /// A Razorpay link for the invoice's unpaid balance. Reuses an open link.
  Future<PaymentLink> invoiceLink(String invoiceId) async {
    final r = await _run({'action': 'invoiceLink', 'invoiceId': invoiceId});
    return PaymentLink(
      id: '${r['linkId']}',
      url: '${r['url']}',
      amountPaise: _int(r['amountPaise']),
    );
  }

  /// Keeps the bill on record as cancelled. Refused once money was received.
  Future<void> cancelInvoice(String invoiceId, String reason) => _run({
    'action': 'cancelInvoice',
    'invoiceId': invoiceId,
    'reason': reason.trim(),
  });

  /// A Razorpay link for a pack of extra video visits, added to the main
  /// clinic's wallet when Razorpay reports the payment.
  Future<PaymentLink> videoCreditsLink(String packId) async {
    final r = await _run({'action': 'videoCreditsLink', 'packId': packId});
    return PaymentLink(
      id: '${r['linkId']}',
      url: '${r['url']}',
      amountPaise: _int(r['amountPaise']),
    );
  }

  /// A Razorpay link for a pack of AI credits. The credits go to the main
  /// clinic's wallet when Razorpay reports the payment.
  Future<PaymentLink> aiCreditsLink(String packId) async {
    final r = await _run({'action': 'aiCreditsLink', 'packId': packId});
    return PaymentLink(
      id: '${r['linkId']}',
      url: '${r['url']}',
      amountPaise: _int(r['amountPaise']),
    );
  }

  Stream<PaymentLink?> link(String linkId) => _clinic
      .collection('payment_links')
      .doc(linkId)
      .snapshots()
      .map((d) => d.exists ? PaymentLink.fromMap(d.data()!, d.id) : null);

  Stream<List<BillingPlan>> plans() => _db
      .collection('platform_settings')
      .doc('billing')
      .snapshots()
      .map((d) => plansFrom(d.data()));

  Stream<ClinicSubscription?> subscription() => _clinic
      .collection('billing')
      .doc('subscription')
      .snapshots()
      .map((d) => d.exists ? ClinicSubscription.fromMap(d.data()!) : null);

  /// The clinic's latest plan payments, newest first.
  Stream<List<PlanPayment>> planPayments() => _clinic
      .collection('billing_payments')
      .orderBy('received_at', descending: true)
      .limit(24)
      .snapshots()
      .map(
        (q) => [for (final d in q.docs) PlanPayment.fromMap(d.data(), d.id)],
      );

  /// Clinical records counted this month (UTC), as the server counts them.
  Stream<int> usage([DateTime? now]) {
    final d = (now ?? DateTime.now()).toUtc();
    return _clinic
        .collection('usage')
        .doc('${d.year * 100 + d.month}')
        .snapshots()
        .map((s) => _int(s.data()?['clinical_records']));
  }

  /// Starts (or reuses) the Razorpay subscription for the chosen plan.
  Future<PlanCheckout> startPlan(String planCode) async => PlanCheckout.fromMap(
    await _run({'action': 'startSubscription', 'planCode': planCode}),
  );

  Future<void> cancelPlan() => _run({'action': 'cancelSubscription'});

  /// Asks the server to read the plan's state from Razorpay, so Billing is
  /// right even when a payment webhook was missed.
  Future<void> syncPlan() => _run({'action': 'syncSubscription'});
}
