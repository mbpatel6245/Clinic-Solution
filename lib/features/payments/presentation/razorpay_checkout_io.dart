import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

/// Android and iOS: the Razorpay SDK shows checkout inside the app.
Future<String> openCheckout({
  required String keyId,
  required String subscriptionId,
  required String name,
  required String description,
}) async {
  final mobile =
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  if (kIsWeb || !mobile) return 'unsupported';
  final done = Completer<String>();
  void finish(String value) {
    if (!done.isCompleted) done.complete(value);
  }

  final razorpay = Razorpay();
  razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, (_) => finish('paid'));
  razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, (PaymentFailureResponse r) {
    finish(r.code == Razorpay.PAYMENT_CANCELLED ? 'dismissed' : 'failed');
  });
  razorpay.on(Razorpay.EVENT_EXTERNAL_WALLET, (_) => finish('dismissed'));
  try {
    razorpay.open({
      'key': keyId,
      'subscription_id': subscriptionId,
      'name': name,
      'description': description,
      'theme': {'color': '#007C83'},
    });
    return await done.future;
  } catch (_) {
    return done.isCompleted ? done.future : 'unsupported';
  } finally {
    razorpay.clear();
  }
}
