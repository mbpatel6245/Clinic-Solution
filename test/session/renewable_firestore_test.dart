import 'package:clinic_solution/core/store/renewable_firestore.dart';
import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';

class _App extends Fake implements FirebaseApp {
  @override
  String get name => '[DEFAULT]';
}

/// Behaves like the web plugin: a terminated connection stays closed.
class _Plugin extends FirebaseFirestorePlatform {
  _Plugin({super.appInstance, super.databaseChoice});

  static final opened = <_Plugin>[];
  bool closed = false;

  @override
  FirebaseFirestorePlatform delegateFor({
    required FirebaseApp app,
    required String databaseId,
  }) {
    final plugin = _Plugin(appInstance: app, databaseChoice: databaseId);
    opened.add(plugin);
    return plugin;
  }

  @override
  Future<void> terminate() async => closed = true;

  @override
  Future<void> waitForPendingWrites() async {
    if (closed) throw StateError('The client has already been terminated.');
  }
}

void main() {
  test('Firestore works again after it was terminated', () async {
    FirebaseFirestorePlatform.instance = _Plugin();
    RenewableFirestore.install();
    RenewableFirestore.install(); // A retried start-up must not wrap twice.
    final firestore = FirebaseFirestorePlatform.instanceFor(
      app: _App(),
      databaseId: '(default)',
    );
    expect(_Plugin.opened, hasLength(1));

    await firestore.waitForPendingWrites();
    await firestore.terminate();
    await expectLater(firestore.waitForPendingWrites(), throwsStateError);

    RenewableFirestore.renewAll();
    await firestore.waitForPendingWrites();
    expect(_Plugin.opened, hasLength(2));
    expect(_Plugin.opened.last.databaseId, '(default)');
  });
}
