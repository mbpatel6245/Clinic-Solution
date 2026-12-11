import 'package:clinic_solution/services/auth_services.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'dart:convert';

import 'package:clinic_solution/core/platform/account_email_requests.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class TestAuth extends Fake implements ClinicAuth {
  String? language;
  String? resetEmail;
  String? errorCode;
  final TestUser user = TestUser();
  @override
  Future<void> setLanguageCode(String? code) async {
    language = code;
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    resetEmail = email;
    if (errorCode != null) throw AuthException(code: errorCode!);
  }

  @override
  User? get currentUser => user;
}

class TestUser extends Fake implements User {
  bool verified = false;
  int sends = 0;
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'token-1';
  @override
  bool get emailVerified => verified;
  @override
  Future<void> sendEmailVerification() async {
    sends++;
  }
}

void main() {
  test(
    'password reset uses Firebase with trimmed email and Gujarati locale',
    () async {
      final auth = TestAuth();
      await AuthService(
        auth: auth,
      ).sendPasswordResetEmail(' person@example.com ', locale: 'gu');
      expect(auth.resetEmail, 'person@example.com');
      expect(auth.language, 'gu');
    },
  );
  test(
    'unknown accounts remain private but provider failures are reported',
    () async {
      final auth = TestAuth()..errorCode = 'user-not-found';
      final service = AuthService(auth: auth);
      await service.sendPasswordResetEmail(
        'unknown@example.com',
        locale: 'invalid',
      );
      expect(auth.language, 'en');
      auth.errorCode = 'too-many-requests';
      await expectLater(
        service.sendPasswordResetEmail('person@example.com'),
        throwsA(isA<AuthException>()),
      );
    },
  );
  test('verification uses Firebase and skips verified users', () async {
    final auth = TestAuth();
    final service = AuthService(auth: auth);
    await service.sendEmailVerification(locale: 'hi');
    expect(auth.language, 'hi');
    expect(auth.user.sends, 1);
    auth.user.verified = true;
    await service.sendEmailVerification();
    expect(auth.user.sends, 1);
  });

  test('Uvilo server emails replace Firebase emails when delivered', () async {
    final auth = TestAuth();
    final emails = _Emails('uvilo');
    final service = AuthService(auth: auth, emails: emails);
    await service.sendPasswordResetEmail(' a@x.in ', locale: 'gu');
    await service.sendEmailVerification(locale: 'hi');
    expect(emails.calls, ['reset:a@x.in:gu', 'verify:hi']);
    expect(auth.resetEmail, isNull);
    expect(auth.user.sends, 0);
    emails.result = 'firebase';
    await service.sendPasswordResetEmail('a@x.in');
    await service.sendEmailVerification();
    expect(auth.resetEmail, 'a@x.in');
    expect(auth.user.sends, 1);
    emails.refuse = 'resource-exhausted';
    await expectLater(
      service.sendEmailVerification(),
      throwsA(
        isA<AuthException>().having((e) => e.code, 'code', 'too-many-requests'),
      ),
    );
  });

  test(
    'server client posts to the right function and falls back safely',
    () async {
      final requests = <http.Request>[];
      var reply = http.Response(
        jsonEncode({
          'result': {'ok': true, 'delivery': 'uvilo'},
        }),
        200,
      );
      final client = MockClient((r) async {
        requests.add(r);
        return reply;
      });
      final auth = TestAuth();
      final emails = ServerAccountEmails(
        auth: auth,
        client: client,
        project: 'p1',
      );
      expect(await emails.passwordReset('a@x.in', 'gu'), 'uvilo');
      expect(
        requests.last.url.toString(),
        'https://asia-south1-p1.cloudfunctions.net/requestPasswordReset',
      );
      expect(requests.last.headers['Authorization'], isNull);
      expect(jsonDecode(requests.last.body), {
        'data': {'email': 'a@x.in', 'locale': 'gu'},
      });
      expect(await emails.emailVerification('hi'), 'uvilo');
      expect(requests.last.headers['Authorization'], 'Bearer token-1');
      expect(requests.last.url.path, '/requestEmailVerification');

      reply = http.Response(
        jsonEncode({
          'error': {'status': 'UNAVAILABLE', 'message': 'x'},
        }),
        500,
      );
      expect(await emails.passwordReset('a@x.in', 'en'), 'firebase');
      reply = http.Response(
        jsonEncode({
          'error': {'status': 'INVALID_ARGUMENT', 'message': 'x'},
        }),
        400,
      );
      await expectLater(
        emails.passwordReset('bad', 'en'),
        throwsA(isA<AccountEmailRefused>()),
      );
      final offline = ServerAccountEmails(
        auth: auth,
        client: MockClient((_) async => throw Exception('offline')),
        project: 'p1',
      );
      expect(await offline.passwordReset('a@x.in', 'en'), 'firebase');
    },
  );
}

class _Emails implements AccountEmailRequests {
  _Emails(this.result);
  String result;
  String? refuse;
  final calls = <String>[];
  @override
  Future<String> passwordReset(String email, String locale) async {
    calls.add('reset:$email:$locale');
    return result;
  }

  @override
  Future<String> emailVerification(String locale) async {
    if (refuse != null) throw AccountEmailRefused(refuse!);
    calls.add('verify:$locale');
    return result;
  }
}
