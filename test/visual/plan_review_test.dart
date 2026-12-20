import 'package:clinic_solution/features/payments/data/payments_repository.dart';
import 'package:clinic_solution/features/payments/presentation/payment_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

/// The Figma plan configuration (docs/release/billing-plans.json), trimmed.
final _plans = plansFrom({
  'plans': {
    'free': {
      'name': 'Free',
      'amount_paise': 0,
      'limits': {
        'clinical_records_per_month': 100,
        'doctors': 1,
        'staff': 2,
        'locations': 1,
      },
    },
    'solo_monthly': {
      'name': 'Solo',
      'amount_paise': 149900,
      'interval': 'monthly',
      'features': {'ai_drafts': true},
      'limits': {'doctors': 1, 'staff': 5, 'locations': 1},
    },
    'solo_yearly': {
      'name': 'Solo',
      'amount_paise': 1499000,
      'interval': 'yearly',
      'features': {'ai_drafts': true},
      'limits': {'doctors': 1, 'staff': 5, 'locations': 1},
    },
    'clinic_monthly': {
      'name': 'Clinic',
      'amount_paise': 349900,
      'interval': 'monthly',
      'features': {'ai_drafts': true},
      'limits': {'doctors': 5, 'staff': 10, 'locations': 2},
    },
  },
});

class _Repo extends PaymentsRepository {
  _Repo([this.sub]) : super('c', command: (_) async => const {});
  final ClinicSubscription? sub;
  @override
  Stream<List<BillingPlan>> plans() => Stream.value(_plans);
  @override
  Stream<ClinicSubscription?> subscription() => Stream.value(sub);
  @override
  Stream<int> usage([DateTime? now]) => Stream.value(63);
  @override
  Stream<List<PlanPayment>> planPayments() => Stream.value([
    PlanPayment(
      id: 'pay_1',
      planCode: 'solo_monthly',
      amountPaise: 149900,
      method: 'upi',
      receivedAt: DateTime(2026, 11, 20),
    ),
  ]);
}

void main() {
  testWidgets('24 plan and usage', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '24-plan-${width.toInt()}',
        reviewApp(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ClinicPlanSection(clinicId: 'c', repository: _Repo()),
            ),
          ),
        ),
        width: width,
        height: width > 500 ? 1300 : 2600,
      );
    }
  });

  testWidgets('24 plan in effect, active and ending', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final (name, status) in [
      ('active', 'active'),
      ('ending', 'completed'),
    ]) {
      final sub = ClinicSubscription.fromMap({
        'status': status,
        'plan_code': 'solo_monthly',
        'plan_name': 'Solo',
        'amount_paise': 149900,
        'current_end': DateTime(2027, 1, 18).millisecondsSinceEpoch ~/ 1000,
      });
      await captureScreen(
        tester,
        '24-plan-$name-1512',
        reviewApp(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ClinicPlanSection(
                clinicId: 'c',
                repository: _Repo(sub),
                purchasesAllowed: true,
              ),
            ),
          ),
        ),
        width: 1512,
        height: 900,
      );
    }
  });
}
