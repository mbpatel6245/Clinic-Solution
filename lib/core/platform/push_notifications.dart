import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/clinic_auth.dart';
import 'scoped_clinic_callable.dart';

/// Where this device stands with app notifications.
enum PushState {
  /// This platform or build cannot receive app notifications.
  unsupported,

  /// Not asked yet: show the "Turn on" button.
  notAsked,

  /// The person refused in the system prompt; only system settings can undo it.
  blocked,

  /// Allowed and this device is registered for the signed-in person.
  on,

  /// Allowed by the system but turned off in the app.
  off,
}

/// What the "App notifications" control needs; a fake in widget tests.
abstract interface class PushControls {
  Future<PushState> state();
  Future<PushState> enable();
  Future<PushState> disable();

  /// Sends one test notification to this device, a few seconds later.
  Future<void> sendTest();
}

typedef PushRegister =
    Future<void> Function(String action, String token, String platform);

/// App push notifications (Firebase Cloud Messaging) for reminders.
///
/// Android and iOS always; the web app only when built with
/// `--dart-define=FCM_VAPID_KEY=<Web Push certificate key>`. Windows, macOS
/// and Linux builds do not receive push. The device token is stored on the
/// server by the pushTokenCommand callable, never in the browser bundle.
/// Nothing asks for permission at start-up: the person turns notifications on
/// from their preferences, as Apple and Google recommend.
class PushNotifications implements PushControls {
  PushNotifications._();
  static final instance = PushNotifications._();

  static const vapidKey = String.fromEnvironment('FCM_VAPID_KEY');
  static const _offKey = 'push_notifications_off';

  /// Shows foreground notifications as a snack bar. Set on MaterialApp.
  final messengerKey = GlobalKey<ScaffoldMessengerState>();

  /// Opens a notification's in-app link, such as /home.
  void Function(String link)? onOpenLink;

  @visibleForTesting
  PushRegister? registerOverride;

  bool _listening = false;
  String? _registeredFor;

  static bool get isSupported {
    if (kIsWeb) return vapidKey.isNotEmpty;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };
  }

  static String get platformName {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'ios',
      TargetPlatform.macOS => 'macos',
      _ => 'android',
    };
  }

  Future<void> _register(String action, String token) async {
    final override = registerOverride;
    if (override != null) return override(action, token, platformName);
    final transport = ScopedClinicCallable('');
    try {
      await transport.call('pushTokenCommand', {
        'action': action,
        'token': token,
        'platform': platformName,
        'locale': WidgetsBinding.instance.platformDispatcher.locale
            .toLanguageTag(),
      });
    } finally {
      transport.close();
    }
  }

  Future<String?> _token() async {
    final messaging = FirebaseMessaging.instance;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      // Just after permission is given, Apple's own token can take a moment,
      // and getToken fails without it.
      for (var i = 0; i < 10 && await messaging.getAPNSToken() == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
    return messaging.getToken(vapidKey: kIsWeb ? vapidKey : null);
  }

  @override
  Future<PushState> state() async {
    if (!isSupported) return PushState.unsupported;
    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings();
      switch (settings.authorizationStatus) {
        case AuthorizationStatus.denied:
        case AuthorizationStatus.deniedPermanently:
          return PushState.blocked;
        case AuthorizationStatus.notDetermined:
          return PushState.notAsked;
        case AuthorizationStatus.authorized:
        case AuthorizationStatus.provisional:
          final prefs = await SharedPreferences.getInstance();
          return prefs.getBool(_offKey) == true ? PushState.off : PushState.on;
      }
    } catch (error) {
      debugPrint('Push notification state unavailable: $error');
      return PushState.unsupported;
    }
  }

  /// Asks the system for permission (once) and registers this device.
  @override
  Future<PushState> enable() async {
    if (!isSupported) return PushState.unsupported;
    final settings = await FirebaseMessaging.instance.requestPermission();
    if (settings.authorizationStatus == AuthorizationStatus.denied ||
        settings.authorizationStatus == AuthorizationStatus.deniedPermanently) {
      return PushState.blocked;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_offKey);
    final token = await _token();
    if (token == null || token.isEmpty) return PushState.notAsked;
    await _register('register', token);
    _registeredFor = ClinicAuth.instance.currentUser?.uid;
    _listen();
    return PushState.on;
  }

  /// Stops notifications on this device for the signed-in person.
  @override
  Future<PushState> disable() async {
    if (!isSupported) return PushState.unsupported;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_offKey, true);
    final token = await _token();
    if (token != null && token.isNotEmpty) await _register('remove', token);
    _registeredFor = null;
    return PushState.off;
  }

  /// Registers again first, so a device the server lost still gets the test.
  @override
  Future<void> sendTest() async {
    final token = await _token();
    if (token == null || token.isEmpty) throw StateError('No device token');
    await _register('register', token);
    _registeredFor = ClinicAuth.instance.currentUser?.uid;
    _listen();
    await _register('test', token);
  }

  /// After sign-in: refresh this device's registration if the person
  /// already allowed notifications. Never shows a permission prompt.
  Future<void> syncForSignedInUser() async {
    final uid = ClinicAuth.instance.currentUser?.uid;
    if (uid == null || uid == _registeredFor) return;
    if (await state() != PushState.on) return;
    try {
      final token = await _token();
      if (token == null || token.isEmpty) return;
      await _register('register', token);
      _registeredFor = uid;
      _listen();
    } catch (error) {
      debugPrint('Push registration failed: $error');
    }
  }

  /// Before sign-out: this device stops receiving the person's reminders.
  Future<void> unregisterBeforeSignOut() async {
    if (_registeredFor == null || !isSupported) return;
    try {
      final token = await _token();
      if (token != null && token.isNotEmpty) await _register('remove', token);
    } catch (error) {
      debugPrint('Push unregister failed: $error');
    }
    _registeredFor = null;
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    FirebaseMessaging.instance.onTokenRefresh.listen((token) {
      if (_registeredFor != null) {
        unawaited(
          _register(
            'register',
            token,
          ).catchError((Object e) => debugPrint('Push refresh failed: $e')),
        );
      }
    });
  }

  /// Foreground banners and notification taps. Call once at start-up.
  Future<void> attachHandlers() async {
    if (!isSupported) return;
    FirebaseMessaging.onMessage.listen((message) {
      final n = message.notification;
      if (n == null) return;
      messengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text([n.title, n.body].whereType<String>().join('\n')),
          duration: const Duration(seconds: 6),
        ),
      );
    });
    FirebaseMessaging.onMessageOpenedApp.listen(_open);
    try {
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) _open(initial);
    } catch (error) {
      debugPrint('Initial push message unavailable: $error');
    }
  }

  void _open(RemoteMessage message) {
    final link = '${message.data['link'] ?? ''}';
    // Only in-app paths: a notification can never send the app elsewhere.
    if (!link.startsWith('/') || link.startsWith('//')) return;
    // The time makes a second tap on the same kind of notification count.
    final uri = Uri.parse(link);
    onOpenLink?.call(
      uri
          .replace(
            queryParameters: {
              ...uri.queryParameters,
              'at': '${DateTime.now().millisecondsSinceEpoch}',
            },
          )
          .toString(),
    );
  }
}
