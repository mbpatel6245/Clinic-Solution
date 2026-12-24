import 'dart:io';

import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/platform/app_backend.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/features/appointments/data/operational_repository.dart';
import 'package:clinic_solution/features/clinical/data/firebase_clinical_repository.dart';
import 'package:clinic_solution/features/clinical/domain/clinical_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Store extends Fake implements ClinicStore {}

class _User extends Fake implements User {
  @override
  String get uid => 'doctor-1';
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'token';
}

class _Auth extends Fake implements ClinicAuth {
  @override
  final User currentUser = _User();
}

/// Linux has no Firebase plugins: `Firebase.app()` throws there, exactly as
/// it does in these tests, which never start Firebase.
void main() {
  late Uri called;
  final client = MockClient((request) async {
    called = request.url;
    return http.Response('{"result":{}}', 200);
  });

  setUp(() => AppBackend.configure(projectId: 'demo-linux'));
  tearDown(AppBackend.reset);

  test('booking works out its server address without Firebase', () async {
    final repository = FirebaseOperationalRepository(
      'clinic-1',
      firestore: _Store(),
      auth: _Auth(),
      client: client,
    );
    // Only the address matters here, not what the empty reply turns into.
    try {
      await repository.command({'action': 'cancel'});
    } on OperationalFailure catch (_) {}
    expect(called.host, 'asia-south1-demo-linux.cloudfunctions.net');
  });

  test(
    'clinical visits work out their server address without Firebase',
    () async {
      final ClinicalRepository repository = FirebaseClinicalRepository(
        'clinic-1',
        firestore: _Store(),
        auth: _Auth(),
        client: client,
      );
      await repository.command({'action': 'saveDraft'});
      expect(
        called.toString(),
        'https://asia-south1-demo-linux.cloudfunctions.net/clinicalCommand',
      );
    },
  );

  test('screens, features and services import no Firebase plugin', () {
    final plugin = RegExp(r'''^import ['"]package:(firebase_|cloud_)''');
    final problems = <String>[];
    for (final root in ['lib/features', 'lib/ui', 'lib/services', 'lib/data']) {
      for (final file in Directory(root).listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        for (final (i, line) in file.readAsLinesSync().indexed) {
          if (plugin.hasMatch(line)) problems.add('${file.path}:${i + 1}');
        }
      }
    }
    expect(
      problems,
      isEmpty,
      reason: 'Use ClinicStore, ClinicAuth or AppBackend:\n$problems',
    );
  });
}
