import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// Runs the real Firebase library through the steps the app takes at sign-out
/// (`_restartStore` and `_eraseIfDue` in `lib/main.dart`). It uses a demo
/// project with the network off, so nothing leaves the computer.
///
///   flutter test integration_test/saved_data_erase_test.dart -d windows
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  FirebaseFirestore open() => FirebaseFirestore.instance
    ..settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
    );

  Future<bool> saved(FirebaseFirestore store) async {
    try {
      final record = await store
          .doc('clinics/demo/patients/one')
          .get(const GetOptions(source: Source.cache));
      return record.exists;
    } on FirebaseException {
      return false; // Not in the saved copy.
    }
  }

  testWidgets('unsent work survives a restart; an erase removes it', (_) async {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'demo',
        appId: '1:1:web:1',
        messagingSenderId: '1',
        projectId: 'demo-clinic',
      ),
    );
    var store = open();
    await store.clearPersistence();
    await store.disableNetwork();
    // Never completes: the server cannot confirm it.
    store.doc('clinics/demo/patients/one').set({'name': 'Demo'}).ignore();
    expect(await saved(store), isTrue);

    await store.terminate();
    store = open();
    await store.disableNetwork();
    expect(await saved(store), isTrue, reason: 'unsent work must be kept');

    await store.terminate();
    store = open();
    await store.clearPersistence();
    await store.disableNetwork();
    expect(await saved(store), isFalse, reason: 'the erase must remove it');
    await store.terminate();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
