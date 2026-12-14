import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/services/auth_services.dart';
import 'package:clinic_solution/services/firestore_services.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

class _Unused implements ClinicStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoAuth implements ClinicAuth {
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Offline session and store for review renders; nothing reaches Firebase.
Widget withReviewProviders(Widget child) => MultiProvider(
  providers: [
    ChangeNotifierProvider<FirebaseFireStore>(
      create: (_) => FirebaseFireStore(
        firestore: _Unused(),
        authService: AuthService(auth: _NoAuth()),
      ),
    ),
    ChangeNotifierProvider<SessionController>(
      create: (_) => SessionController(auth: _NoAuth(), firestore: _Unused()),
    ),
  ],
  child: child,
);
