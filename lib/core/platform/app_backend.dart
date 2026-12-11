import 'package:flutter/foundation.dart';

/// Which Firebase project the running app is connected to, on every
/// platform. On Linux there is no Firebase plugin, so screens ask this
/// instead of `Firebase.apps`.
abstract final class AppBackend {
  static String? _projectId;

  /// Whether start-up connected the app to Firebase. False in previews
  /// and widget tests.
  static bool get isConfigured => _projectId != null;

  static String get projectId {
    final value = _projectId;
    if (value == null) throw StateError('No Firebase project configured.');
    return value;
  }

  static void configure({required String projectId}) {
    _projectId = projectId;
  }

  @visibleForTesting
  static void reset() => _projectId = null;
}
