import 'dart:async';

import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _User extends Fake implements User {
  _User(this.uid);
  @override
  final String uid;
  @override
  String? get displayName => null;
}

class _Auth extends Fake implements ClinicAuth {
  final changes = StreamController<User?>.broadcast();
  @override
  User? get currentUser => null;
  @override
  Stream<User?> authStateChanges() => changes.stream;
}

/// Counts how often a profile is opened.
class _Store extends Fake implements ClinicStore {
  final opened = <String>[];
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #collection) {
      return _Collection(opened);
    }
    return super.noSuchMethod(invocation);
  }
}

class _Collection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _Collection(this.opened);
  final List<String> opened;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    opened.add(path!);
    return _Doc();
  }
}

class _Doc extends Fake implements DocumentReference<Map<String, dynamic>> {
  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
  }) => const Stream.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('confirming the password does not load the workspace again', () async {
    SharedPreferences.setMockInitialValues({});
    final auth = _Auth(), store = _Store();
    final session = SessionController(auth: auth, firestore: store);
    Future<void> signIn(User? user) async {
      auth.changes.add(user);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    await signIn(_User('a'));
    expect(store.opened.where((id) => id == 'a'), hasLength(1));
    var changes = 0;
    session.addListener(() => changes++);
    await signIn(_User('a'));
    expect(store.opened.where((id) => id == 'a'), hasLength(1));
    expect(changes, 0);

    await signIn(null);
    await signIn(_User('b'));
    expect(store.opened.last, 'b');
    session.dispose();
  });
}
