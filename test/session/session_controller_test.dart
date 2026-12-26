import 'package:clinic_solution/core/auth/app_role.dart';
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

class _Snapshot extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  _Snapshot(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic>? _data;
  @override
  Map<String, dynamic>? data() => _data;
  @override
  bool get exists => _data != null;
  @override
  SnapshotMetadata get metadata =>
      const SnapshotMetadata(isFromCache: false, hasPendingWrites: false);
}

/// Serves fixed documents by id.
class _Records extends Fake implements ClinicStore {
  _Records(this.records);
  final Map<String, Map<String, dynamic>> records;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #collection
      ? _RecordCollection(records)
      : super.noSuchMethod(invocation);
}

class _RecordCollection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _RecordCollection(this.records);
  final Map<String, Map<String, dynamic>> records;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _Record(path!, records[path]);
}

class _Record extends Fake implements DocumentReference<Map<String, dynamic>> {
  _Record(this.id, this._data);
  @override
  final String id;
  final Map<String, dynamic>? _data;
  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
  }) => Stream.value(_Snapshot(id, _data));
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

  test('a doctor gets billing only where the clinic allows it', () async {
    Future<SessionController> open(List<String> roles, bool? allowed) async {
      SharedPreferences.setMockInitialValues({});
      final auth = _Auth();
      final session = SessionController(
        auth: auth,
        firestore: _Records({
          'u': {
            'status': 'approved',
            'role': roles.first,
            'clinic_ids': ['c1'],
            'active_clinic_id': 'c1',
            'clinic_roles': {'c1': roles.first},
            'clinic_role_lists': {'c1': roles},
          },
          'c1': {'name': 'Maruti', 'doctors_collect_payment': ?allowed},
        }),
      );
      addTearDown(session.dispose);
      auth.changes.add(_User('u'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return session;
    }

    expect((await open(['doctor'], null)).can(AppFeature.billing), isFalse);
    expect((await open(['doctor'], false)).can(AppFeature.billing), isFalse);
    final allowed = await open(['doctor'], true);
    expect(allowed.can(AppFeature.billing), isTrue);
    expect(allowed.billsTodayOnly, isTrue);
    expect(allowed.can(AppFeature.reports), isFalse);
    expect(allowed.can(AppFeature.finance), isFalse);
    // The setting is for doctors, and a manager keeps the full page.
    expect((await open(['vaccinator'], true)).can(AppFeature.billing), isFalse);
    final manager = await open(['clinic_admin', 'doctor'], true);
    expect(manager.billsTodayOnly, isFalse);
  });
}
