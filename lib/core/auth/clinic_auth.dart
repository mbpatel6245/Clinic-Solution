/// The app's sign-in API.
///
/// Screens and services use this instead of firebase_auth so the Linux app,
/// which has no Firebase Auth plugin, can sign in through Firebase's REST API
/// with the same code paths. Names mirror firebase_auth.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

/// A sign-in failure with Firebase Auth's error codes, such as
/// `wrong-password`, `user-not-found`, `too-many-requests` or
/// `requires-recent-login`.
class AuthException implements Exception {
  const AuthException({required this.code, this.message});
  final String code;
  final String? message;

  @override
  String toString() => 'AuthException($code)';
}

/// The signed-in account.
abstract class User {
  String get uid;
  String? get email;
  String? get displayName;
  bool get emailVerified;
  String? get photoURL;
  String? get phoneNumber;

  /// A Firebase ID token for authenticating HTTPS calls to Cloud Functions.
  Future<String?> getIdToken([bool forceRefresh = false]);
  Future<void> sendEmailVerification();
  Future<void> updatePassword(String newPassword);
  Future<void> updateDisplayName(String? displayName);
  Future<void> reload();

  /// Sends a link to [newEmail]; the address changes once it is opened.
  Future<void> verifyBeforeUpdateEmail(String newEmail);

  /// Deletes this sign-in account.
  Future<void> delete();
}

/// What an emailed action link (password reset, email verification or
/// email change undo) will do, read before acting on it.
enum EmailActionKind { resetPassword, verifyEmail, recoverEmail, other }

@immutable
class EmailActionInfo {
  const EmailActionInfo(this.kind, this.email);
  final EmailActionKind kind;
  final String email;
}

@immutable
class UserCredential {
  const UserCredential(this.user);
  final User? user;
}

abstract class ClinicAuth {
  /// The auth backend the running app uses. Set once during start-up.
  static ClinicAuth get instance {
    final value = _instance;
    if (value == null) {
      throw StateError('ClinicAuth.instance used before start-up set it.');
    }
    return value;
  }

  static set instance(ClinicAuth value) => _instance = value;
  static ClinicAuth? _instance;

  @visibleForTesting
  static void resetForTesting() => _instance = null;

  User? get currentUser;
  Stream<User?> authStateChanges();

  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  });

  Future<UserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  });

  Future<void> sendPasswordResetEmail({required String email});

  /// Language for emails Firebase sends, such as password resets.
  Future<void> setLanguageCode(String? languageCode);

  Future<void> signOut();

  /// Reads an emailed action code without using it. Throws [AuthException]
  /// with `expired-action-code` or `invalid-action-code` when it cannot be used.
  Future<EmailActionInfo> checkActionCode(String code);

  /// Finishes a password reset from an emailed link.
  Future<void> confirmPasswordReset({
    required String code,
    required String newPassword,
  });

  /// Applies a verify-email or recover-email link.
  Future<void> applyActionCode(String code);
}
