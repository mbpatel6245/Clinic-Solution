import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Remembers on this device whether the guide shown before sign-in is done.
abstract final class AppTour {
  static const _seenKey = 'APP_TOUR_SEEN';

  /// True when the app should open on the guide instead of the sign-in page.
  static bool get due => _due;
  static bool _due = false;

  /// Phones and tablets show the guide on the first start. Other devices only
  /// open it from the sign-in page. Someone already signed in knows the app,
  /// so signing out later does not bring the guide up.
  static Future<void> load({
    required bool signedIn,
    bool web = kIsWeb,
    TargetPlatform? platform,
  }) async {
    final target = platform ?? defaultTargetPlatform;
    if (web ||
        (target != TargetPlatform.android && target != TargetPlatform.iOS)) {
      _due = false;
      return;
    }
    try {
      final seen =
          (await SharedPreferences.getInstance()).getBool(_seenKey) ?? false;
      _due = !seen && !signedIn;
      if (!seen && signedIn) await finish();
    } catch (error) {
      // Never keep someone from signing in because of the guide.
      _due = false;
      debugPrint('Guide state could not be read: $error');
    }
  }

  /// The person finished or skipped the guide.
  static Future<void> finish() async {
    _due = false;
    try {
      await (await SharedPreferences.getInstance()).setBool(_seenKey, true);
    } catch (error) {
      debugPrint('Guide state could not be saved: $error');
    }
  }
}
