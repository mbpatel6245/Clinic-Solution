import 'dart:async';

import 'package:clinic_solution/core/store/rest/rest_codec.dart';
import 'package:clinic_solution/core/store/rest/rest_store.dart';
import 'package:clinic_solution/core/store/rest/rest_transport.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_firestore_rest.dart';

void main() {
  late FakeFirestoreRest server;
  late MemoryRestPersistence persistence;
  late RestClinicStore store;

  RestClinicStore create({MemoryRestPersistence? reuse}) {
    persistence = reuse ?? MemoryRestPersistence();
    final s = RestClinicStore(
      transport: RestTransport(
        codec: RestCodec(projectId: 'demo-clinic'),
        idToken: ({force = false}) async => 'token',
        client: server.client,
      ),
      persistence: persistence,
      documentPollInterval: const Duration(seconds: 5),
      queryPollInterval: const Duration(seconds: 5),
      clock: () => DateTime.utc(2026, 12, 10, 10),
    );
    addTearDown(s.dispose);
    return s;
  }

  setUp(() async {
    server = FakeFirestoreRest();
    store = create();
    await store.usePersistence(persistence);
  });

  test('reads documents and decodes every value type', () async {
    server.put('clinics/c1', {
      'name': {'stringValue': 'Maruti Clinic'},
      'beds': {'integerValue': '12'},
      'rating': {'doubleValue': 4.5},
      'open': {'booleanValue': true},
      'since': {'timestampValue': '2024-01-02T03:04:05.123456Z'},
      'tags': {
        'arrayValue': {
          'values': [
            {'stringValue': 'opd'},
          ],
        },
      },
      'address': {
        'mapValue': {
          'fields': {
            'city': {'stringValue': 'Surat'},
          },
        },
      },
      'note': {'nullValue': null},
    });
    final snapshot = await store.doc('clinics/c1').get();
    final data = snapshot.data()!;
    expect(snapshot.exists, isTrue);
    expect(snapshot.metadata.isFromCache, isFalse);
    expect(data['name'], 'Maruti Clinic');
    expect(data['beds'], 12);
    expect(data['rating'], 4.5);
    expect(data['open'], isTrue);
    expect(
      (data['since'] as Timestamp).toDate().toUtc(),
      DateTime.utc(2024, 1, 2, 3, 4, 5, 123, 456),
    );
    expect(data['tags'], ['opd']);
    expect(data['address'], {'city': 'Surat'});
    expect(data.containsKey('note'), isTrue);
    expect((await store.doc('clinics/missing').get()).exists, isFalse);
  });

  test('set, merge, update and delete reach the server correctly', () async {
    final doc = store.doc('clinics/c1/stocks/s1');
    await doc.set({
      'name': 'Paracetamol',
      'qty': 10,
      'meta': {'batch': 'B1', 'expiry': 'x'},
      'updated_at': FieldValue.serverTimestamp(),
    });
    expect(server.fieldsOf('clinics/c1/stocks/s1')!['updated_at'], {
      'timestampValue': '2026-12-10T10:00:00.000000000Z',
    });

    await doc.set({
      'meta': {'batch': 'B2'},
    }, const SetOptions(merge: true));
    var fields = server.fieldsOf('clinics/c1/stocks/s1')!;
    expect(fields['name'], {'stringValue': 'Paracetamol'});
    expect(((fields['meta'] as Map)['mapValue'] as Map)['fields'], {
      'batch': {'stringValue': 'B2'},
      'expiry': {'stringValue': 'x'},
    });

    await doc.update({
      'qty': FieldValue.increment(-3),
      'meta.expiry': FieldValue.delete(),
      'tags': FieldValue.arrayUnion(['otc']),
    });
    fields = server.fieldsOf('clinics/c1/stocks/s1')!;
    expect(fields['qty'], {'integerValue': '7'});
    expect(((fields['meta'] as Map)['mapValue'] as Map)['fields'], {
      'batch': {'stringValue': 'B2'},
    });
    expect((await doc.get()).data()!['tags'], ['otc']);

    await doc.delete();
    expect(server.fieldsOf('clinics/c1/stocks/s1'), isNull);
  });

  test(
    'update of a missing document fails and leaves nothing behind',
    () async {
      await expectLater(
        store.doc('clinics/c1/stocks/none').update({'qty': 1}),
        throwsA(
          isA<StoreException>().having((e) => e.code, 'code', 'not-found'),
        ),
      );
      expect(store.pendingWriteCount, 0);
    },
  );

  test('field names that are not identifiers are quoted', () async {
    final doc = store.doc('users/u1');
    await doc.set({'name': 'A'});
    await doc.update({'roles.clinic-1': 'doctor'});
    final fields = server.fieldsOf('users/u1')!;
    expect(((fields['roles'] as Map)['mapValue'] as Map)['fields'], {
      'clinic-1': {'stringValue': 'doctor'},
    });
  });

  test('queries filter, order and limit on the server', () async {
    for (final (id, status, n) in [
      ('a', 'open', 3),
      ('b', 'open', 1),
      ('c', 'done', 2),
    ]) {
      server.put('clinics/c1/appointments/$id', {
        'status': {'stringValue': status},
        'n': {'integerValue': '$n'},
      });
    }
    server.put('clinics/c2/appointments/z', {
      'status': {'stringValue': 'open'},
      'n': {'integerValue': '0'},
    });
    final result = await store
        .collection('clinics/c1/appointments')
        .where('status', isEqualTo: 'open')
        .orderBy('n')
        .get();
    expect(result.docs.map((d) => d.id), ['b', 'a']);

    final group = await store
        .collectionGroup('appointments')
        .where('status', isEqualTo: 'open')
        .get();
    expect(group.docs.map((d) => d.reference.path).toSet(), {
      'clinics/c1/appointments/a',
      'clinics/c1/appointments/b',
      'clinics/c2/appointments/z',
    });
    expect(group.docs.first.reference.parent.parent!.id, startsWith('c'));

    final byId = await store
        .collection('clinics')
        .where(FieldPath.documentId, whereIn: ['c1'])
        .get();
    expect(byId.docs, isEmpty); // clinics/c1 itself was never created
  });

  test(
    'offline writes apply locally, survive restart and sync later',
    () async {
      server.put('clinics/c1/stocks/s1', {
        'qty': {'integerValue': '10'},
      });
      await store.doc('clinics/c1/stocks/s1').get();
      server.offline = true;

      final write = store.doc('clinics/c1/stocks/s1').update({
        'qty': FieldValue.increment(-4),
      });
      unawaited(write.catchError((Object _) {}));
      await pumpEventQueue();
      expect(store.pendingWriteCount, 1);
      final local = await store.doc('clinics/c1/stocks/s1').get();
      expect(local.data()!['qty'], 6);
      expect(local.metadata.isFromCache, isTrue);
      expect(local.metadata.hasPendingWrites, isTrue);
      expect(persistence.outbox, hasLength(1));

      // A restart reloads the queued write from disk.
      final restarted = create(reuse: persistence);
      await restarted.usePersistence(persistence);
      expect(restarted.pendingWriteCount, 1);
      expect(
        (await restarted
                .doc('clinics/c1/stocks/s1')
                .get(const GetOptions(source: Source.cache)))
            .data()!['qty'],
        6,
      );

      server.offline = false;
      restarted.setActive(false);
      restarted.setActive(true);
      await restarted.waitForPendingWrites();
      expect(server.fieldsOf('clinics/c1/stocks/s1')!['qty'], {
        'integerValue': '6',
      });
      expect(persistence.outbox, isEmpty);
    },
  );

  test('a write the server refuses is dropped and the view reverts', () async {
    server.denyPathPrefix = 'clinics/c9';
    final write = store.doc('clinics/c9/finance_entries/f1').set({'a': 1});
    await expectLater(
      write,
      throwsA(
        isA<StoreException>().having(
          (e) => e.code,
          'code',
          'permission-denied',
        ),
      ),
    );
    expect(store.pendingWriteCount, 0);
    await expectLater(
      store
          .doc('clinics/c9/finance_entries/f1')
          .get(const GetOptions(source: Source.cache)),
      throwsA(isA<StoreException>()),
    );
  });

  test('batches commit atomically', () async {
    final batch = store.batch()
      ..set(store.doc('clinics/c1/invoices/i1'), {'total': 50})
      ..set(store.doc('clinics/c1/stocks/s1'), {'qty': 1});
    await batch.commit();
    expect(server.requests.where((r) => r.endsWith(':commit')), hasLength(1));
    expect(server.fieldsOf('clinics/c1/invoices/i1'), isNotNull);
  });

  test('transactions read on the server and retry when aborted', () async {
    server.put('clinics/c1/stocks/s1', {
      'qty': {'integerValue': '5'},
    });
    server.abortNextCommits = 1;
    var runs = 0;
    final left = await store.runTransaction((tx) async {
      runs++;
      final ref = store.doc('clinics/c1/stocks/s1');
      final snap = await tx.get(ref);
      final qty = snap.data()!['qty'] as int;
      tx.update(ref, {'qty': qty - 2});
      return qty - 2;
    });
    expect(left, 3);
    expect(runs, 2);
    expect(server.fieldsOf('clinics/c1/stocks/s1')!['qty'], {
      'integerValue': '3',
    });
  });

  test('transactions fail fast while offline', () async {
    server.offline = true;
    await expectLater(
      store.runTransaction((tx) async => 1),
      throwsA(
        isA<StoreException>().having((e) => e.code, 'code', 'unavailable'),
      ),
    );
  });

  testWidgets('listeners see local writes at once and server changes on poll', (
    tester,
  ) async {
    final seen = <List<String>>[];
    late StreamSubscription<QuerySnapshot<Map<String, dynamic>>> sub;
    await tester.runAsync(() async {
      sub = store
          .collection('clinics/c1/patients')
          .snapshots()
          .listen((s) => seen.add([for (final d in s.docs) d.id]));
      await pumpEventQueue();
      expect(seen.last, isEmpty);

      await store.doc('clinics/c1/patients/p1').set({'name': 'Asha'});
      await pumpEventQueue();
      expect(seen.last, ['p1']);

      server.put('clinics/c1/patients/p2', {
        'name': {'stringValue': 'Ravi'},
      });
      await Future<void>.delayed(const Duration(seconds: 6));
      await pumpEventQueue();
      expect(seen.last, ['p1', 'p2']);
      await sub.cancel();
    });
  });

  test('switching user forgets the previous user\'s data', () async {
    server.put('clinics/c1', {
      'name': {'stringValue': 'Private'},
    });
    await store.doc('clinics/c1').get();
    await store.usePersistence(MemoryRestPersistence());
    server.offline = true;
    await expectLater(
      store.doc('clinics/c1').get(),
      throwsA(isA<StoreException>()),
    );
  });
}
