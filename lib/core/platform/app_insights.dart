import 'dart:async';

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;

/// Crash reports (Firebase Crashlytics) and page counts (Google Analytics)
/// for the released Android and iPhone apps.
///
/// Uvilo holds medical records, so only two things are ever sent from here:
/// the *kind* of an error with its place in the code, and the fixed name of
/// the page that was opened. Never pass text a person typed, a record or
/// clinic id, a web address, or a user id. The advertising ID is off in
/// `AndroidManifest.xml` and the iOS `Podfile`.
abstract final class AppInsights {
  static bool _active = false;
  static String? _page;

  /// The web, desktop apps and test builds send nothing.
  @visibleForTesting
  static bool supportedOn({
    required bool web,
    required bool release,
    required TargetPlatform platform,
  }) =>
      release &&
      !web &&
      (platform == TargetPlatform.android || platform == TargetPlatform.iOS);

  /// Call once, after Firebase has started. Never blocks start-up.
  static Future<void> start() async {
    if (_active ||
        !supportedOn(
          web: kIsWeb,
          release: kReleaseMode,
          platform: defaultTargetPlatform,
        )) {
      return;
    }
    try {
      // Both are off in the native settings until this point.
      await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(true);
      await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(true);
      _active = true;
    } catch (error) {
      debugPrint('Crash reports could not start: $error');
      return;
    }
    final showError = FlutterError.onError;
    FlutterError.onError = (details) {
      showError?.call(details);
      _report(details.exception, details.stack, fatal: false);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      _report(error, stack, fatal: true);
      return false; // Still written to the device log.
    };
  }

  static void _report(Object error, StackTrace? stack, {required bool fatal}) {
    unawaited(
      FirebaseCrashlytics.instance
          .recordError(
            describeError(error),
            stack,
            fatal: fatal,
            printDetails: false,
          )
          .catchError((_) {}),
    );
  }

  /// What a crash report says about [error]. Error messages can quote a
  /// patient's name or a record's path, so only the type and code are kept.
  @visibleForTesting
  static String describeError(Object error) => switch (error) {
    FirebaseException(:final plugin, :final code) =>
      '${error.runtimeType} ($plugin/$code)',
    PlatformException(:final code) => 'PlatformException ($code)',
    _ => '${error.runtimeType}',
  };

  /// Counts a visit to [page], a fixed name from the code such as
  /// `appointments` or the route pattern `/c/:code`.
  static void pageOpened(String page) {
    if (!_active || page.isEmpty || page == _page) return;
    _page = page;
    unawaited(
      FirebaseAnalytics.instance
          .logScreenView(screenName: page)
          .catchError((_) {}),
    );
  }
}
