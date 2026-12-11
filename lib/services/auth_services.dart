import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/platform/account_email_requests.dart';
import '../l10n/app_languages.dart';

class AuthService {
  AuthService({ClinicAuth? auth, AccountEmailRequests? emails})
    : _auth = auth ?? ClinicAuth.instance,
      _emails = emails;
  final ClinicAuth _auth;
  final AccountEmailRequests? _emails;
  AccountEmailRequests get _mail =>
      _emails ?? ServerAccountEmails.standard(auth: _auth);

  /// Server refusals surface as the same codes Firebase uses.
  Future<String> _ask(Future<String> Function() request) async {
    try {
      return await request();
    } on AccountEmailRefused catch (e) {
      throw AuthException(
        code: e.code == 'invalid-argument'
            ? 'invalid-email'
            : 'too-many-requests',
      );
    }
  }

  User? get currentUser => _auth.currentUser;

  // Uvilo's server sends the email with a link to the Uvilo app. Until Uvilo
  // mail is set up, or if the server cannot be reached, Firebase sends it.
  Future<void> sendPasswordResetEmail(
    String email, {
    String locale = 'en',
  }) async {
    final language = AppLanguages.normalize(locale);
    final delivery = await _ask(
      () => _mail.passwordReset(email.trim(), language),
    );
    if (delivery != 'firebase') return;
    await _auth.setLanguageCode(language);
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on AuthException catch (error) {
      // Keep the same response for addresses that are not registered.
      if (error.code != 'user-not-found') rethrow;
    }
  }

  Future<void> sendEmailVerification({String locale = 'en'}) async {
    final user = _auth.currentUser;
    if (user == null || user.emailVerified) return;
    final language = AppLanguages.normalize(locale);
    final delivery = await _ask(() => _mail.emailVerification(language));
    if (delivery != 'firebase') return;
    await _auth.setLanguageCode(language);
    await user.sendEmailVerification();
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
