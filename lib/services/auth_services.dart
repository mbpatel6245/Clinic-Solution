import 'package:clinic_solution/core/auth/clinic_auth.dart';
import '../l10n/app_languages.dart';

class AuthService {
  AuthService({ClinicAuth? auth}) : _auth = auth ?? ClinicAuth.instance;
  final ClinicAuth _auth;
  User? get currentUser => _auth.currentUser;

  // Firebase owns authentication email delivery and its localized templates.
  Future<void> sendPasswordResetEmail(
    String email, {
    String locale = 'en',
  }) async {
    await _auth.setLanguageCode(AppLanguages.normalize(locale));
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on AuthException catch (error) {
      // Keep the same response for addresses that are not registered.
      if (error.code != 'user-not-found') rethrow;
    }
  }

  Future<void> sendEmailVerification({String locale = 'en'}) async {
    await _auth.setLanguageCode(AppLanguages.normalize(locale));
    final user = _auth.currentUser;
    if (user != null && !user.emailVerified) await user.sendEmailVerification();
  }

  Future<UserCredential> createUserWithEmailAndPassword(
    String email,
    String password,
  ) async {
    UserCredential userCredential = await _auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    );
    return userCredential;
  }

  Future<UserCredential> login(String email, String password) async {
    UserCredential userCredential = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    return userCredential;
  }
}
