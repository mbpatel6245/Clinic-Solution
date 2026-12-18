import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('uviloRazorpayCheckout')
external JSPromise<JSString> _uviloRazorpayCheckout(JSObject options);

/// Web: Razorpay Checkout opens as a dialog over the app, in the same tab.
/// The loader lives in web/index.html and fetches checkout.js on first use.
Future<String> openCheckout({
  required String keyId,
  required String subscriptionId,
  required String name,
  required String description,
}) async {
  if (!globalContext.has('uviloRazorpayCheckout')) return 'unsupported';
  final options =
      <String, Object?>{
            'key': keyId,
            'subscription_id': subscriptionId,
            'name': name,
            'description': description,
            'theme': {'color': '#007C83'},
          }.jsify()!
          as JSObject;
  try {
    return (await _uviloRazorpayCheckout(options).toDart).toDart;
  } catch (_) {
    return 'failed';
  }
}
