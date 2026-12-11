import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/foundation.dart';

/// Firebase App Check proves requests come from this app, not a script.
///
/// Activation never blocks start-up. Server enforcement is switched on
/// separately (see docs/security/app-check.md) once every platform in use
/// sends valid tokens, because enforcing early would lock out real users.
abstract final class AppCheckSetup {
  /// reCAPTCHA Enterprise site key for the web build, passed with
  /// `--dart-define=APP_CHECK_WEB_SITE_KEY=...`. Web App Check stays off
  /// until it is set.
  static const webSiteKey = String.fromEnvironment('APP_CHECK_WEB_SITE_KEY');

  static bool _active = false;

  /// Whether this platform has a production App Check attestation provider.
  @visibleForTesting
  static bool supportedOn({
    required bool web,
    required TargetPlatform platform,
    required String siteKey,
  }) {
    if (web) return siteKey.isNotEmpty;
    return switch (platform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.macOS => true,
      // Windows only offers a debug provider and Linux has no plugin, so the
      // desktop apps rely on sign-in plus server checks instead.
      _ => false,
    };
  }

  /// Whether this build on this device can send App Check tokens.
  static bool get availableHere => supportedOn(
    web: kIsWeb,
    platform: defaultTargetPlatform,
    siteKey: webSiteKey,
  );

  static Future<void> activate() async {
    if (!supportedOn(
      web: kIsWeb,
      platform: defaultTargetPlatform,
      siteKey: webSiteKey,
    )) {
      return;
    }
    try {
      await FirebaseAppCheck.instance.activate(
        providerWeb: kIsWeb && webSiteKey.isNotEmpty
            ? ReCaptchaEnterpriseProvider(webSiteKey)
            : null,
        providerAndroid: kDebugMode
            ? const AndroidDebugProvider()
            : const AndroidPlayIntegrityProvider(),
        providerApple: kDebugMode
            ? const AppleDebugProvider()
            : const AppleAppAttestWithDeviceCheckFallbackProvider(),
      );
      await FirebaseAppCheck.instance.setTokenAutoRefreshEnabled(true);
      _active = true;
    } catch (error) {
      debugPrint('App Check could not start: $error');
    }
  }

  /// Current token for HTTPS function calls, or null where App Check is off.
  static Future<String?> token() async {
    if (!_active) return null;
    try {
      return await FirebaseAppCheck.instance.getToken();
    } catch (_) {
      return null;
    }
  }
}
