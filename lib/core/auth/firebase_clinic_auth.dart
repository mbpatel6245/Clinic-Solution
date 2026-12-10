import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' as fa;

import 'clinic_auth.dart';

/// [ClinicAuth] backed by the official firebase_auth plugin.
class FirebaseClinicAuth extends ClinicAuth {
  FirebaseClinicAuth([fa.FirebaseAuth? auth])
    : native = auth ?? fa.FirebaseAuth.instance;

  final fa.FirebaseAuth native;

  User? _wrap(fa.User? user) => user == null ? null : _User(user);

  @override
  User? get currentUser => _wrap(native.currentUser);

  @override
  Stream<User?> authStateChanges() => native.authStateChanges().map(_wrap);

  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) => _guard(() async {
    final result = await native.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    return UserCredential(_wrap(result.user));
  });

  @override
  Future<UserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) => _guard(() async {
    final result = await native.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    return UserCredential(_wrap(result.user));
  });

  @override
  Future<void> sendPasswordResetEmail({required String email}) =>
      _guard(() => native.sendPasswordResetEmail(email: email));

  @override
  Future<void> setLanguageCode(String? languageCode) =>
      _guard(() => native.setLanguageCode(languageCode));

  @override
  Future<void> signOut() => _guard(native.signOut);

  @override
  Future<EmailActionInfo> checkActionCode(String code) => _guard(() async {
    final info = await native.checkActionCode(code);
    return EmailActionInfo(switch (info.operation) {
      fa.ActionCodeInfoOperation.passwordReset => EmailActionKind.resetPassword,
      fa.ActionCodeInfoOperation.verifyEmail => EmailActionKind.verifyEmail,
      fa.ActionCodeInfoOperation.recoverEmail => EmailActionKind.recoverEmail,
      _ => EmailActionKind.other,
    }, '${info.data['email'] ?? ''}');
  });

  @override
  Future<void> confirmPasswordReset({
    required String code,
    required String newPassword,
  }) => _guard(
    () => native.confirmPasswordReset(code: code, newPassword: newPassword),
  );

  @override
  Future<void> applyActionCode(String code) =>
      _guard(() => native.applyActionCode(code));
}

Future<T> _guard<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on fa.FirebaseAuthException catch (error, stack) {
    Error.throwWithStackTrace(
      AuthException(code: error.code, message: error.message),
      stack,
    );
  }
}

class _User extends User {
  _User(this.native);
  final fa.User native;

  @override
  String get uid => native.uid;
  @override
  String? get email => native.email;
  @override
  String? get displayName => native.displayName;
  @override
  bool get emailVerified => native.emailVerified;
  @override
  String? get photoURL => native.photoURL;
  @override
  String? get phoneNumber => native.phoneNumber;

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) =>
      _guard(() => native.getIdToken(forceRefresh));
  @override
  Future<void> sendEmailVerification() => _guard(native.sendEmailVerification);
  @override
  Future<void> updatePassword(String newPassword) =>
      _guard(() => native.updatePassword(newPassword));
  @override
  Future<void> updateDisplayName(String? displayName) =>
      _guard(() => native.updateDisplayName(displayName));
  @override
  Future<void> reload() => _guard(native.reload);
  @override
  Future<void> verifyBeforeUpdateEmail(String newEmail) =>
      _guard(() => native.verifyBeforeUpdateEmail(newEmail));
  @override
  Future<void> delete() => _guard(native.delete);
}
