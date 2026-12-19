import 'package:flutter/foundation.dart';

/// Whether this build may sell Uvilo plans inside the app.
///
/// Apple (App Review Guideline 3.1.1) and Google Play (Payments policy)
/// require their own billing for digital subscriptions bought inside an app
/// from their stores, and forbid steering people to another way to pay.
/// Uvilo plans are sold to clinics on the web, so Android, iOS and macOS
/// builds only show the current plan, usage and past payments: no plan
/// prices, buttons or sales links. Patient bills stay payable in every
/// build because they pay for care given in person, which both stores allow.
///
/// Builds that never go through a store (for example Firebase App
/// Distribution test builds) can turn purchases back on with
/// `--dart-define=IN_APP_PLAN_PURCHASES=true`.
bool get inAppPlanPurchasesAllowed =>
    planPurchasesAllowedFor(kIsWeb, defaultTargetPlatform);

const _forcePlanPurchases = bool.fromEnvironment('IN_APP_PLAN_PURCHASES');

@visibleForTesting
bool planPurchasesAllowedFor(
  bool web,
  TargetPlatform platform, {
  bool force = _forcePlanPurchases,
}) {
  if (force || web) return true;
  return switch (platform) {
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.macOS => false,
    _ => true,
  };
}
