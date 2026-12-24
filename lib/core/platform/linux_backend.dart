import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../firebase_options.dart';
import '../auth/clinic_auth.dart';
import '../auth/rest_clinic_auth.dart';
import '../store/rest/encrypted_persistence.dart';
import '../store/rest/rest_codec.dart';
import '../store/rest/rest_store.dart';
import '../store/rest/rest_transport.dart';
import '../store/store.dart';
import 'app_backend.dart';

/// Starts the pure-Dart Firebase connection used by the Linux app.
///
/// Sign-in and data go to the same Firebase project as every other
/// platform, through Firebase's REST APIs. Each signed-in user gets their
/// own encrypted offline cache; signing out closes it.
abstract final class LinuxBackend {
  /// API key for REST calls. Defaults to the project's web app key; a
  /// Linux-only key restricted to the Identity Toolkit, Secure Token and
  /// Firestore APIs can be passed with --dart-define=LINUX_FIREBASE_API_KEY.
  static const _apiKeyOverride = String.fromEnvironment(
    'LINUX_FIREBASE_API_KEY',
  );

  static StreamSubscription<User?>? _authSubscription;
  static AppLifecycleListener? _lifecycle;

  static Future<void> start() async {
    final options = DefaultFirebaseOptions.web;
    final apiKey = _apiKeyOverride.isEmpty ? options.apiKey : _apiKeyOverride;
    AppBackend.configure(projectId: options.projectId);

    final auth = RestClinicAuth(apiKey: apiKey);
    final store = RestClinicStore(
      transport: RestTransport(
        codec: RestCodec(projectId: options.projectId),
        idToken: ({force = false}) async => auth.currentUser?.getIdToken(force),
      ),
    );
    ClinicAuth.instance = auth;
    ClinicStore.instance = store;

    await auth.restore();
    String? openedFor;
    Future<void> follow(User? user) async {
      if (user?.uid == openedFor) return;
      final left = openedFor;
      openedFor = user?.uid;
      await store.usePersistence(
        user == null
            ? MemoryRestPersistence()
            : await EncryptedRestPersistence.open(user.uid),
      );
      if (left == null) return;
      // Unsent changes stay, encrypted, for the next time they sign in.
      final saved = await EncryptedRestPersistence.open(left);
      await saved.eraseCache();
      await saved.close();
    }

    await follow(auth.currentUser);
    _authSubscription = auth.authStateChanges().listen(
      (user) => unawaited(follow(user)),
    );
    _lifecycle = AppLifecycleListener(
      onShow: () => store.setActive(true),
      onResume: () => store.setActive(true),
      onHide: () => store.setActive(false),
    );
  }

  static Future<void> stop() async {
    await _authSubscription?.cancel();
    _lifecycle?.dispose();
  }
}
