import 'dart:convert';

import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/auth/rest_clinic_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class MemoryVault implements CredentialVault {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async => this.value = value;
  @override
  Future<void> clear() async => value = null;
}

void main() {
  late MemoryVault vault;
  late List<http.Request> requests;
  var now = DateTime(2026, 12, 10, 9);
  var tokenCounter = 0;

  RestClinicAuth create({String? signInError}) {
    vault = MemoryVault();
    requests = [];
    final client = MockClient((request) async {
      requests.add(request);
      final path = request.url.path;
      if (path.endsWith('accounts:signInWithPassword')) {
        if (signInError != null) {
          return http.Response(
            jsonEncode({
              'error': {'message': signInError},
            }),
            400,
          );
        }
        return http.Response(
          jsonEncode({
            'localId': 'doctor-1',
            'idToken': 'id-0',
            'refreshToken': 'refresh-0',
            'expiresIn': '3600',
          }),
          200,
        );
      }
      if (path.endsWith('accounts:lookup')) {
        return http.Response(
          jsonEncode({
            'users': [
              {'email': 'dr@example.test', 'emailVerified': true},
            ],
          }),
          200,
        );
      }
      if (path.endsWith('/token')) {
        tokenCounter++;
        return http.Response(
          jsonEncode({
            'user_id': 'doctor-1',
            'id_token': 'id-$tokenCounter',
            'refresh_token': 'refresh-$tokenCounter',
            'expires_in': '3600',
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    return RestClinicAuth(
      apiKey: 'test-key',
      client: client,
      vault: vault,
      clock: () => now,
    );
  }

  setUp(() {
    now = DateTime(2026, 12, 10, 9);
    tokenCounter = 0;
  });

  test('signing in keeps only the refresh token in the keyring', () async {
    final auth = create();
    await auth.setLanguageCode('gu');
    final result = await auth.signInWithEmailAndPassword(
      email: 'dr@example.test',
      password: 'correct horse battery',
    );
    expect(result.user!.uid, 'doctor-1');
    expect(result.user!.emailVerified, isTrue);
    expect(auth.currentUser!.email, 'dr@example.test');
    final saved = jsonDecode(vault.value!) as Map;
    expect(saved.keys, unorderedEquals(['uid', 'refreshToken']));
    expect(vault.value, isNot(contains('id-0')));
    expect(requests.first.headers['X-Firebase-Locale'], 'gu');
    expect(requests.first.url.queryParameters['key'], 'test-key');
  });

  test('ID tokens refresh shortly before they expire', () async {
    final auth = create();
    await auth.signInWithEmailAndPassword(email: 'a@b.test', password: 'x');
    expect(await auth.currentUser!.getIdToken(), 'id-0');
    now = now.add(const Duration(minutes: 56));
    expect(await auth.currentUser!.getIdToken(), 'id-1');
    expect(jsonDecode(vault.value!)['refreshToken'], 'refresh-1');
  });

  test('a saved session is restored on the next start', () async {
    final first = create();
    await first.signInWithEmailAndPassword(email: 'a@b.test', password: 'x');
    final saved = vault.value;
    final second = create();
    vault.value = saved;
    final user = await second.authStateChanges().first;
    expect(user?.uid, 'doctor-1');
  });

  test('Firebase REST errors map to the plugin error codes', () async {
    final auth = create(signInError: 'INVALID_LOGIN_CREDENTIALS');
    await expectLater(
      auth.signInWithEmailAndPassword(email: 'a@b.test', password: 'bad'),
      throwsA(
        isA<AuthException>().having(
          (e) => e.code,
          'code',
          'invalid-credential',
        ),
      ),
    );
    expect(
      RestClinicAuth.restErrorCode('WEAK_PASSWORD : Password should be'),
      'weak-password',
    );
    expect(
      RestClinicAuth.restErrorCode('TOO_MANY_ATTEMPTS_TRY_LATER'),
      'too-many-requests',
    );
  });

  test('signing out clears the keyring', () async {
    final auth = create();
    await auth.signInWithEmailAndPassword(email: 'a@b.test', password: 'x');
    await auth.signOut();
    expect(vault.value, isNull);
    expect(auth.currentUser, isNull);
  });

  test('plain HTTP is refused except for a local emulator', () {
    expect(
      () => RestClinicAuth(
        apiKey: 'k',
        vault: MemoryVault(),
        identityBase: Uri.parse('http://example.com/v1/'),
      ),
      throwsArgumentError,
    );
  });
}
