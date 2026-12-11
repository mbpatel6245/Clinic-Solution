import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/clinic_auth.dart';
import 'app_backend.dart';

/// Who delivered an account email: `uvilo` (our server, Uvilo template and
/// link), `firebase` (Firebase's own email, used until Uvilo mail is set up
/// or when the server cannot be reached) or `none` (nothing to send).
typedef EmailDelivery = String;

/// Thrown when the server refuses for a reason the person should see, such
/// as asking again too soon.
class AccountEmailRefused implements Exception {
  const AccountEmailRefused(this.code);
  final String code;
}

abstract class AccountEmailRequests {
  Future<EmailDelivery> passwordReset(String email, String locale);
  Future<EmailDelivery> emailVerification(String locale);
}

/// Always lets Firebase send the email. Used in previews and tests.
class FirebaseAccountEmails implements AccountEmailRequests {
  const FirebaseAccountEmails();
  @override
  Future<EmailDelivery> passwordReset(String email, String locale) async =>
      'firebase';
  @override
  Future<EmailDelivery> emailVerification(String locale) async => 'firebase';
}

/// Asks the `requestPasswordReset` and `requestEmailVerification` functions
/// to send Uvilo's own email. Works the same on every platform, Linux too.
class ServerAccountEmails implements AccountEmailRequests {
  ServerAccountEmails({ClinicAuth? auth, http.Client? client, String? project})
    : _auth = auth ?? ClinicAuth.instance,
      _client = client ?? http.Client(),
      _project = project;
  final ClinicAuth _auth;
  final http.Client _client;
  final String? _project;

  /// The configured backend when there is one, otherwise Firebase's email.
  static AccountEmailRequests standard({ClinicAuth? auth}) =>
      AppBackend.isConfigured
      ? ServerAccountEmails(auth: auth)
      : const FirebaseAccountEmails();

  Future<EmailDelivery> _call(
    String endpoint,
    Map<String, Object?> data, {
    String? token,
  }) async {
    final project = _project ?? AppBackend.projectId;
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.https('asia-south1-$project.cloudfunctions.net', '/$endpoint'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'data': data}),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      return 'firebase';
    }
    Map<String, dynamic>? body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      body = null;
    }
    final error = body?['error'];
    if (error is Map) {
      final code = '${error['status'] ?? ''}'.toLowerCase().replaceAll(
        '_',
        '-',
      );
      if (code == 'invalid-argument' || code == 'resource-exhausted') {
        throw AccountEmailRefused(code);
      }
      return 'firebase';
    }
    final result = body?['result'];
    if (response.statusCode != 200 || result is! Map) return 'firebase';
    final delivery = '${result['delivery'] ?? 'firebase'}';
    return const ['uvilo', 'firebase', 'none'].contains(delivery)
        ? delivery
        : 'firebase';
  }

  @override
  Future<EmailDelivery> passwordReset(String email, String locale) =>
      _call('requestPasswordReset', {'email': email, 'locale': locale});

  @override
  Future<EmailDelivery> emailVerification(String locale) async {
    final user = _auth.currentUser;
    if (user == null) return 'firebase';
    String? token;
    try {
      token = await user.getIdToken().timeout(const Duration(seconds: 20));
    } catch (_) {
      return 'firebase';
    }
    if (token == null || token.isEmpty) return 'firebase';
    return _call('requestEmailVerification', {'locale': locale}, token: token);
  }
}
