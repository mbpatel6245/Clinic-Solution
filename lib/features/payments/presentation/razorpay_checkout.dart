import 'razorpay_checkout_io.dart'
    if (dart.library.js_interop) 'razorpay_checkout_web.dart'
    as impl;

/// How an in-app Razorpay Checkout ended. The server's webhook, not this
/// result, decides whether a plan is active.
enum CheckoutOutcome { paid, dismissed, failed, unsupported }

/// What Razorpay Checkout needs to collect a subscription in place.
class SubscriptionCheckout {
  const SubscriptionCheckout({
    required this.keyId,
    required this.subscriptionId,
    required this.name,
    required this.description,
  });
  final String keyId, subscriptionId, name, description;
}

typedef CheckoutLauncher =
    Future<CheckoutOutcome> Function(SubscriptionCheckout checkout);

/// Opens Razorpay Checkout inside the app: a dialog on the web and the
/// Razorpay SDK on Android and iOS. Other platforms get [unsupported] and fall
/// back to the hosted page.
Future<CheckoutOutcome> openRazorpayCheckout(
  SubscriptionCheckout checkout,
) async {
  final result = await impl.openCheckout(
    keyId: checkout.keyId,
    subscriptionId: checkout.subscriptionId,
    name: checkout.name,
    description: checkout.description,
  );
  return switch (result) {
    'paid' => CheckoutOutcome.paid,
    'dismissed' => CheckoutOutcome.dismissed,
    'failed' => CheckoutOutcome.failed,
    _ => CheckoutOutcome.unsupported,
  };
}
