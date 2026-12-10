import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'clinic_auth.dart';

/// Where the Linux app keeps its long-lived sign-in.
///
/// Only the refresh token is stored, in the operating system's keyring
/// (libsecret on Linux). ID tokens live in memory and expire within an hour.
abstract interface class CredentialVault {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}

class KeyringCredentialVault implements CredentialVault {
  KeyringCredentialVault([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const _key = 'uvilo.auth.session.v1';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> read() => _storage.read(key: _key);
  @override
  Future<void> write(String value) => _storage.write(key: _key, value: value);
  @override
  Future<void> clear() => _storage.delete(key: _key);
}

/// [ClinicAuth] over Firebase Authentication's REST API, in pure Dart.
///
/// Used on Linux, where there is no firebase_auth plugin. It speaks to the
/// same Firebase project and the same accounts as every other platform.
class RestClinicAuth extends ClinicAuth {
  RestClinicAuth({
    required this.apiKey,
    http.Client? client,
    CredentialVault? vault,
    DateTime Function()? clock,
    Uri? identityBase,
    Uri? tokenBase,
  }) : _client = client ?? http.Client(),
       _vault = vault ?? KeyringCredentialVault(),
       _clock = clock ?? DateTime.now,
       _identityBase =
           identityBase ?? Uri.https('identitytoolkit.googleapis.com', '/v1/'),
       _tokenBase =
           tokenBase ?? Uri.https('securetoken.googleapis.com', '/v1/') {
    for (final uri in [_identityBase, _tokenBase]) {
      final loopback = ['localhost', '127.0.0.1', '::1'].contains(uri.host);
      if (uri.scheme != 'https' && !(uri.scheme == 'http' && loopback)) {
        throw ArgumentError('HTTPS or a loopback emulator is required.');
      }
    }
  }

  final String apiKey;
  final http.Client _client;
  final CredentialVault _vault;
  final DateTime Function() _clock;
  final Uri _identityBase;
  final Uri _tokenBase;
  final _changes = StreamController<User?>.broadcast();
  String? _languageCode;
  _RestUser? _user;
  bool _restored = false;

  @override
  User? get currentUser => _user;

  @override
  Stream<User?> authStateChanges() async* {
    if (!_restored) await restore();
    yield _user;
    yield* _changes.stream;
  }

  /// Restores the previous session from the keyring, if it is still valid.
  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    final saved = await _vault.read();
    if (saved == null) return;
    try {
      final record = jsonDecode(saved) as Map<String, dynamic>;
      final user = _RestUser._(
        this,
        uid: record['uid'] as String,
        refreshToken: record['refreshToken'] as String,
      );
      await user._refresh();
      await user.reload();
      _setUser(user);
    } on AuthException catch (error) {
      // A revoked or expired session signs the device out. A network failure
      // keeps it so the app can open offline and retry later.
      if (error.code != 'network-request-failed') await _vault.clear();
    } on FormatException {
      await _vault.clear();
    }
  }

  void _setUser(_RestUser? user) {
    _user = user;
    _changes.add(user);
  }

  Future<void> _persist(_RestUser user) => _vault.write(
    jsonEncode({'uid': user.uid, 'refreshToken': user._refreshToken}),
  );

  Future<Map<String, dynamic>> _post(
    Uri base,
    String method,
    Object body, {
    bool form = false,
  }) async {
    // Uri.resolve would read "accounts:" as a URI scheme, so append the path.
    final uri = base.replace(
      path: '${base.path}$method',
      queryParameters: {'key': apiKey},
    );
    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: {
              if (!form) 'Content-Type': 'application/json',
              'X-Firebase-Locale': ?_languageCode,
            },
            body: form ? body : jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const AuthException(code: 'network-request-failed');
    } on http.ClientException {
      throw const AuthException(code: 'network-request-failed');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw AuthException(
        code: 'internal-error',
        message: 'http-${response.statusCode}',
      );
    }
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return decoded! as Map<String, dynamic>;
    }
    final error = decoded is Map ? decoded['error'] : null;
    final message = error is Map ? '${error['message']}' : '';
    throw AuthException(code: restErrorCode(message), message: message);
  }

  Future<Map<String, dynamic>> _identity(String method, Object body) =>
      _post(_identityBase, method, body);

  Future<UserCredential> _startSession(Map<String, dynamic> result) async {
    final user = _RestUser._(
      this,
      uid: result['localId'] as String,
      refreshToken: result['refreshToken'] as String,
    );
    user._acceptIdToken(
      result['idToken'] as String,
      int.parse('${result['expiresIn']}'),
    );
    await user.reload();
    await _persist(user);
    _setUser(user);
    return UserCredential(user);
  }

  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async => _startSession(
    await _identity('accounts:signInWithPassword', {
      'email': email,
      'password': password,
      'returnSecureToken': true,
    }),
  );

  @override
  Future<UserCredential> createUserWithEmailAndPassword({
    required String email,
    required String password,
  }) async => _startSession(
    await _identity('accounts:signUp', {
      'email': email,
      'password': password,
      'returnSecureToken': true,
    }),
  );

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    await _identity('accounts:sendOobCode', {
      'requestType': 'PASSWORD_RESET',
      'email': email,
    });
  }

  @override
  Future<EmailActionInfo> checkActionCode(String code) async {
    // resetPassword with only an oobCode reads a reset code without using it.
    final reset = await _identity('accounts:resetPassword', {'oobCode': code});
    return EmailActionInfo(switch ('${reset['requestType'] ?? ''}') {
      'PASSWORD_RESET' => EmailActionKind.resetPassword,
      'VERIFY_EMAIL' => EmailActionKind.verifyEmail,
      'RECOVER_EMAIL' => EmailActionKind.recoverEmail,
      _ => EmailActionKind.other,
    }, '${reset['email'] ?? ''}');
  }

  @override
  Future<void> confirmPasswordReset({
    required String code,
    required String newPassword,
  }) async {
    await _identity('accounts:resetPassword', {
      'oobCode': code,
      'newPassword': newPassword,
    });
  }

  @override
  Future<void> applyActionCode(String code) async {
    await _identity('accounts:update', {'oobCode': code});
  }

  @override
  Future<void> setLanguageCode(String? languageCode) async {
    _languageCode = languageCode;
  }

  @override
  Future<void> signOut() async {
    await _vault.clear();
    if (_user != null) _setUser(null);
  }

  @visibleForTesting
  static String restErrorCode(String message) {
    final key = message.split(RegExp(r'[ :]')).first;
    return switch (key) {
      'EMAIL_NOT_FOUND' => 'user-not-found',
      'INVALID_PASSWORD' => 'wrong-password',
      'INVALID_LOGIN_CREDENTIALS' => 'invalid-credential',
      'USER_DISABLED' => 'user-disabled',
      'USER_NOT_FOUND' => 'user-not-found',
      'TOO_MANY_ATTEMPTS_TRY_LATER' => 'too-many-requests',
      'EMAIL_EXISTS' => 'email-already-in-use',
      'INVALID_EMAIL' => 'invalid-email',
      'WEAK_PASSWORD' => 'weak-password',
      'OPERATION_NOT_ALLOWED' => 'operation-not-allowed',
      'CREDENTIAL_TOO_OLD_LOGIN_AGAIN' => 'requires-recent-login',
      'TOKEN_EXPIRED' || 'INVALID_ID_TOKEN' => 'user-token-expired',
      'INVALID_REFRESH_TOKEN' => 'user-token-expired',
      'MISSING_PASSWORD' => 'missing-password',
      'EXPIRED_OOB_CODE' => 'expired-action-code',
      'INVALID_OOB_CODE' => 'invalid-action-code',
      _ => 'internal-error',
    };
  }
}

class _RestUser extends User {
  _RestUser._(this._auth, {required this.uid, required String refreshToken})
    : _refreshToken = refreshToken;

  final RestClinicAuth _auth;
  @override
  final String uid;
  String _refreshToken;
  String? _idToken;
  DateTime _expiresAt = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void>? _refreshing;

  @override
  String? email;
  @override
  String? displayName;
  @override
  bool emailVerified = false;
  @override
  String? photoURL;
  @override
  String? phoneNumber;

  void _acceptIdToken(String token, int expiresInSeconds) {
    _idToken = token;
    _expiresAt = _auth._clock().add(Duration(seconds: expiresInSeconds));
  }

  Future<void> _refresh() => _refreshing ??= () async {
    try {
      final result = await _auth._post(_auth._tokenBase, 'token', {
        'grant_type': 'refresh_token',
        'refresh_token': _refreshToken,
      }, form: true);
      if (result['user_id'] != uid) {
        throw const AuthException(code: 'user-mismatch');
      }
      final rotated = result['refresh_token'] as String;
      _acceptIdToken(
        result['id_token'] as String,
        int.parse('${result['expires_in']}'),
      );
      if (rotated != _refreshToken) {
        _refreshToken = rotated;
        await _auth._persist(this);
      }
    } finally {
      _refreshing = null;
    }
  }();

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async {
    final expiresSoon = _auth._clock().isAfter(
      _expiresAt.subtract(const Duration(minutes: 5)),
    );
    if (forceRefresh || _idToken == null || expiresSoon) await _refresh();
    return _idToken;
  }

  Future<String> _token() async => (await getIdToken())!;

  @override
  Future<void> reload() async {
    final result = await _auth._identity('accounts:lookup', {
      'idToken': await _token(),
    });
    final users = result['users'];
    if (users is! List || users.isEmpty) {
      throw const AuthException(code: 'user-not-found');
    }
    final info = users.first as Map<String, dynamic>;
    email = info['email'] as String?;
    displayName = info['displayName'] as String?;
    emailVerified = info['emailVerified'] == true;
    photoURL = info['photoUrl'] as String?;
    phoneNumber = info['phoneNumber'] as String?;
  }

  Future<void> _updateAccount(Map<String, Object?> changes) async {
    final result = await _auth._identity('accounts:update', {
      'idToken': await _token(),
      ...changes,
      'returnSecureToken': true,
    });
    // Password changes rotate the tokens; keep the new pair.
    if (result['idToken'] is String && result['refreshToken'] is String) {
      _refreshToken = result['refreshToken'] as String;
      _acceptIdToken(
        result['idToken'] as String,
        int.parse('${result['expiresIn'] ?? 3600}'),
      );
      await _auth._persist(this);
    }
  }

  @override
  Future<void> sendEmailVerification() async {
    await _auth._identity('accounts:sendOobCode', {
      'requestType': 'VERIFY_EMAIL',
      'idToken': await _token(),
    });
  }

  @override
  Future<void> verifyBeforeUpdateEmail(String newEmail) async {
    await _auth._identity('accounts:sendOobCode', {
      'requestType': 'VERIFY_AND_CHANGE_EMAIL',
      'idToken': await _token(),
      'newEmail': newEmail,
    });
  }

  @override
  Future<void> updatePassword(String newPassword) =>
      _updateAccount({'password': newPassword});

  @override
  Future<void> updateDisplayName(String? displayName) async {
    await _updateAccount(
      displayName == null
          ? {
              'deleteAttribute': ['DISPLAY_NAME'],
            }
          : {'displayName': displayName},
    );
    this.displayName = displayName;
  }

  @override
  Future<void> delete() async {
    await _auth._identity('accounts:delete', {'idToken': await _token()});
    await _auth.signOut();
  }
}
