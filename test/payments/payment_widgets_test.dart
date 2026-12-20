import 'dart:async';

import 'package:clinic_solution/core/platform/scoped_clinic_callable.dart';
import 'package:clinic_solution/core/platform/store_policy.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/payments/data/payments_repository.dart';
import 'package:clinic_solution/features/payments/presentation/payment_widgets.dart';
import 'package:clinic_solution/features/payments/presentation/razorpay_checkout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Streams come from controllers so tests never touch a real store.
class _Repo extends PaymentsRepository {
  _Repo(PaymentCommand command) : super('c1', command: command);
  final linkState = StreamController<PaymentLink?>.broadcast();
  final sub = StreamController<ClinicSubscription?>.broadcast();
  final planList = StreamController<List<BillingPlan>>.broadcast();
  @override
  Stream<PaymentLink?> link(String linkId) => linkState.stream;
  @override
  Stream<ClinicSubscription?> subscription() => sub.stream;
  @override
  Stream<List<BillingPlan>> plans() => planList.stream;
  @override
  Stream<int> usage([DateTime? now]) => Stream.value(63);
  @override
  Stream<List<PlanPayment>> planPayments() => Stream.value(const []);
}

Widget _wrap(Widget child) => MaterialApp(
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  test('only https payment pages are opened', () async {
    final opened = <Uri>[];
    Future<bool> opener(Uri u) async {
      opened.add(u);
      return true;
    }

    expect(await openPaymentPage('javascript:alert(1)', opener: opener), false);
    expect(await openPaymentPage('http://rzp.io/x', opener: opener), false);
    expect(await openPaymentPage('https://rzp.io/x', opener: opener), true);
    expect(opened, [Uri.parse('https://rzp.io/x')]);
  });

  test('server reasons become friendly label keys', () async {
    final repo = PaymentsRepository(
      'c1',
      command: (_) async => throw const ClinicCallableFailure(
        'failed-precondition',
        message: 'payments-disabled',
      ),
    );
    await expectLater(
      repo.invoiceLink('inv'),
      throwsA(isA<PaymentFailure>().having((e) => e.key, 'key', 'disabled')),
    );
  });

  test('plans skip inactive entries and sort by price', () {
    final plans = plansFrom({
      'plans': {
        'pro': {'name': 'Pro', 'amount_paise': 199900},
        'old': {'name': 'Old', 'active': false},
        'clinic': {
          'name': 'Clinic',
          'amount_paise': 99900,
          'features': {'ai_drafts': false},
        },
      },
    });
    expect(plans.map((p) => p.code), ['clinic', 'pro']);
  });

  testWidgets('staff sheet shows the QR, then turns to paid', (tester) async {
    final inputs = <Map<String, Object?>>[];
    final repo = _Repo((input) async {
      inputs.add(input);
      return {
        'linkId': 'plink_1',
        'url': 'https://rzp.io/l/1',
        'amountPaise': 40000,
      };
    });
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showInvoicePaymentSheet(
              context,
              repository: repo,
              invoiceId: 'inv1',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(inputs.single, {'action': 'invoiceLink', 'invoiceId': 'inv1'});
    expect(find.text('Waiting for payment…'), findsOneWidget);
    expect(find.textContaining('400'), findsOneWidget);
    repo.linkState.add(
      const PaymentLink(
        id: 'plink_1',
        url: 'https://rzp.io/l/1',
        amountPaise: 40000,
        status: 'paid',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Payment received. Thank you.'), findsOneWidget);
  });

  testWidgets('plan checkout opens in the app when the key is known', (
    tester,
  ) async {
    final opened = <Uri>[];
    final launched = <SubscriptionCheckout>[];
    final repo = _Repo(
      (input) async => {
        'url': 'https://rzp.io/s/1',
        'subscriptionId': 'sub_123',
        'keyId': 'rzp_live_abc',
      },
    );
    await tester.pumpWidget(
      _wrap(
        ClinicPlanSection(
          purchasesAllowed: true,
          clinicId: 'c1',
          repository: repo,
          opener: (u) async {
            opened.add(u);
            return true;
          },
          checkout: (c) async {
            launched.add(c);
            return CheckoutOutcome.paid;
          },
        ),
      ),
    );
    repo.sub.add(null);
    repo.planList.add(const [
      BillingPlan(
        code: 'clinic',
        name: 'Clinic',
        amountPaise: 99900,
        interval: 'monthly',
      ),
    ]);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue to payment'));
    await tester.pumpAndSettle();
    expect(launched.single.subscriptionId, 'sub_123');
    expect(launched.single.keyId, 'rzp_live_abc');
    expect(
      opened,
      isEmpty,
      reason: 'no browser tab when checkout opens in place',
    );
    expect(find.textContaining('Payment received.'), findsOneWidget);
  });

  testWidgets('admins choose a plan and can cancel an active one', (
    tester,
  ) async {
    final inputs = <Map<String, Object?>>[];
    final opened = <Uri>[];
    final repo = _Repo((input) async {
      inputs.add(input);
      return {'url': 'https://rzp.io/s/1', 'status': 'cancelRequested'};
    });
    await tester.pumpWidget(
      _wrap(
        ClinicPlanSection(
          purchasesAllowed: true,
          clinicId: 'c1',
          repository: repo,
          opener: (u) async {
            opened.add(u);
            return true;
          },
        ),
      ),
    );
    repo.sub.add(null);
    repo.planList.add(const [
      BillingPlan(
        code: 'clinic',
        name: 'Clinic',
        amountPaise: 99900,
        interval: 'monthly',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('No plan yet'), findsOneWidget);
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    expect(inputs, [
      {'action': 'syncSubscription'},
    ], reason: 'Billing syncs once on open; the review comes before checkout');
    expect(find.text('Review the Clinic plan'), findsOneWidget);
    await tester.tap(find.text('Continue to payment'));
    await tester.pumpAndSettle();
    expect(inputs.last, {'action': 'startSubscription', 'planCode': 'clinic'});
    expect(opened.single.toString(), 'https://rzp.io/s/1');

    repo.sub.add(
      ClinicSubscription.fromMap({
        'status': 'active',
        'plan_code': 'clinic',
        'plan_name': 'Clinic',
        'current_end': 1893456000,
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('Current plan'), findsOneWidget);
    await tester.tap(find.text('Cancel plan'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel plan'));
    await tester.pumpAndSettle();
    expect(inputs.last, {'action': 'cancelSubscription'});
  });

  testWidgets('clinics without a paid plan are on Free with its limits', (
    tester,
  ) async {
    final repo = _Repo((input) async => {});
    await tester.pumpWidget(
      _wrap(
        ClinicPlanSection(
          purchasesAllowed: true,
          clinicId: 'c1',
          repository: repo,
        ),
      ),
    );
    repo.sub.add(null);
    repo.planList.add(
      plansFrom({
        'plans': {
          'free': {
            'name': 'Free',
            'amount_paise': 0,
            'limits': {
              'clinical_records_per_month': 100,
              'doctors': 1,
              'staff': 2,
            },
          },
          'solo_monthly': {
            'name': 'Solo',
            'amount_paise': 149900,
            'interval': 'monthly',
            'features': {'ai_drafts': true},
          },
        },
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('YOUR PLAN'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget, reason: 'Free is in effect');
    expect(
      find.textContaining(
        '100 records a month · Doctors: 1 · Staff accounts: 2',
      ),
      findsOneWidget,
    );
    expect(find.text('Current plan'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Choose'), findsOneWidget);

    repo.sub.add(
      ClinicSubscription.fromMap({
        'status': 'active',
        'plan_code': 'solo_monthly',
        'plan_name': 'Solo',
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('Current plan'), findsOneWidget, reason: 'Solo only');
  });

  testWidgets('patients pay the balance of their own bills', (tester) async {
    final opened = <Uri>[];
    final repo = _Repo(
      (input) async => {
        'linkId': 'plink_2',
        'url': 'https://rzp.io/l/2',
        'amountPaise': 25000,
      },
    );
    await tester.pumpWidget(
      _wrap(
        PortalInvoicesSection(
          clinicId: 'c1',
          patientId: 'pat',
          repository: repo,
          opener: (u) async {
            opened.add(u);
            return true;
          },
          invoices: Stream.value([
            ClinicInvoice(
              id: 'inv1',
              patientId: 'pat',
              patientName: 'A',
              issuedAt: DateTime(2026, 12, 1),
              amountPaid: 250,
              lines: const [
                InvoiceLine(type: 'doctor', description: 'Visit', amount: 500),
              ],
            ),
          ]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Balance due'), findsOneWidget);
    await tester.tap(find.text('Pay now'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), 'https://rzp.io/l/2');
  });

  testWidgets('store builds show the plan but never sell one', (tester) async {
    final repo = _Repo((input) async => {});
    await tester.pumpWidget(
      _wrap(
        ClinicPlanSection(
          purchasesAllowed: false,
          clinicId: 'c1',
          repository: repo,
        ),
      ),
    );
    repo.sub.add(
      ClinicSubscription.fromMap({
        'status': 'active',
        'plan_code': 'clinic',
        'plan_name': 'Clinic',
        'current_end': 1893456000,
      }),
    );
    repo.planList.add(const [
      BillingPlan(
        code: 'clinic',
        name: 'Clinic',
        amountPaise: 349900,
        interval: 'monthly',
      ),
      BillingPlan(
        code: 'solo',
        name: 'Solo',
        amountPaise: 149900,
        interval: 'monthly',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Clinic'), findsOneWidget, reason: 'the Your plan card');
    expect(find.textContaining('Renews on'), findsOneWidget);
    expect(
      find.text("Plan changes aren't available in this app."),
      findsOneWidget,
    );
    expect(find.text('Choose'), findsNothing);
    expect(find.textContaining('₹'), findsNothing, reason: 'no prices');
    expect(find.text('Talk to sales'), findsNothing);
  });

  test('only web, Windows and Linux sell plans by default', () {
    for (final p in TargetPlatform.values) {
      expect(
        planPurchasesAllowedFor(false, p, force: false),
        !{
          TargetPlatform.android,
          TargetPlatform.iOS,
          TargetPlatform.macOS,
        }.contains(p),
        reason: '$p',
      );
    }
    expect(
      planPurchasesAllowedFor(true, TargetPlatform.iOS, force: false),
      isTrue,
    );
    expect(
      planPurchasesAllowedFor(false, TargetPlatform.iOS, force: true),
      isTrue,
    );
  });

  test('a completed plan stays in effect until its paid period ends', () {
    final future = DateTime.now().add(const Duration(days: 20));
    final done = ClinicSubscription.fromMap({
      'status': 'completed',
      'plan_code': 'test_monthly',
      'current_end': future.millisecondsSinceEpoch ~/ 1000,
    });
    expect(done.active, isTrue);
    expect(done.endsAtCycleEnd, isTrue, reason: 'nothing left to cancel');
    final past = ClinicSubscription.fromMap({
      'status': 'completed',
      'plan_code': 'test_monthly',
      'current_end': 1000,
    });
    expect(past.active, isFalse);
  });

  testWidgets('a completed plan shows as current, ending, with Renew', (
    tester,
  ) async {
    final repo = _Repo((input) async => {});
    await tester.pumpWidget(
      _wrap(
        ClinicPlanSection(
          purchasesAllowed: true,
          clinicId: 'c1',
          repository: repo,
        ),
      ),
    );
    final end = DateTime.now().add(const Duration(days: 20));
    repo.sub.add(
      ClinicSubscription.fromMap({
        'status': 'completed',
        'plan_code': 'test_monthly',
        'plan_name': 'Test',
        'current_end': end.millisecondsSinceEpoch ~/ 1000,
      }),
    );
    repo.planList.add(const [
      BillingPlan(code: 'free', name: 'Free', amountPaise: 0, interval: ''),
      BillingPlan(
        code: 'test_monthly',
        name: 'Test',
        amountPaise: 100,
        interval: 'monthly',
      ),
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Ending'), findsOneWidget);
    expect(find.textContaining('Access until'), findsOneWidget);
    expect(find.text('Current plan'), findsOneWidget, reason: 'the Test card');
    expect(find.text('Renew'), findsOneWidget);
    expect(find.text('Cancel plan'), findsNothing);
  });
}
