import 'package:clinic_solution/core/store/rest/encrypted_persistence.dart';
import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late EncryptedRestPersistence db;
  final key = SecretKey(List.filled(32, 7));

  setUp(() {
    db = EncryptedRestPersistence.withKey(NativeDatabase.memory(), key);
  });
  tearDown(() => db.close());

  test('documents, queries and the outbox round-trip', () async {
    await db.saveDocuments({
      'clinics/c1/patients/p1': '{"name":{"stringValue":"Asha"}}',
      'clinics/c1/patients/gone': null,
    });
    await db.saveQuery('q1', ['clinics/c1/patients/p1']);
    await db.addOutbox(2, ['m2']);
    await db.addOutbox(1, ['m1a', 'm1b']);

    expect(await db.loadDocuments(), {
      'clinics/c1/patients/p1': '{"name":{"stringValue":"Asha"}}',
      'clinics/c1/patients/gone': null,
    });
    expect(await db.loadQueries(), {
      'q1': ['clinics/c1/patients/p1'],
    });
    final outbox = await db.loadOutbox();
    expect(outbox.map((e) => e.key), [1, 2]);
    expect(outbox.first.value, ['m1a', 'm1b']);

    await db.removeOutbox(1);
    expect((await db.loadOutbox()).map((e) => e.key), [2]);
  });

  test('erasing saved records keeps changes that are not sent', () async {
    await db.saveDocuments({'clinics/c1/patients/p1': '{}'});
    await db.saveQuery('q1', ['clinics/c1/patients/p1']);
    await db.addOutbox(1, ['m1']);
    await db.eraseCache();
    expect(await db.loadDocuments(), isEmpty);
    expect(await db.loadQueries(), isEmpty);
    expect((await db.loadOutbox()).single.value, ['m1']);
  });

  test('nothing readable is stored on disk', () async {
    await db.saveDocuments({
      'clinics/c1/patients/p1': '{"name":{"stringValue":"Asha Patel"}}',
    });
    await db.addOutbox(1, ['diagnosis: fever']);
    final rows = [
      ...await db.customSelect('SELECT * FROM documents').get(),
      ...await db.customSelect('SELECT * FROM outbox').get(),
    ];
    final raw = rows.map((r) => r.data.values.join('|')).join('\n');
    expect(raw, isNot(contains('Asha')));
    // Random base64 ciphertext can contain a short string like "p1" by
    // chance, so check for the whole document path instead.
    expect(raw, isNot(contains('patients/p1')));
    expect(raw, isNot(contains('clinics/c1')));
    expect(raw, isNot(contains('fever')));
  });

  test('rows moved or sealed with another key are ignored', () async {
    await db.saveDocuments({'a/1': '{}', 'a/2': '{"x":{"nullValue":null}}'});
    final rows = await db.customSelect('SELECT * FROM documents').get();
    // Swap the sealed values between the two rows.
    await db.customStatement(
      'UPDATE documents SET sealed = ? WHERE path_id = ?',
      [rows[1].read<String>('sealed'), rows[0].read<String>('path_id')],
    );
    expect((await db.loadDocuments()).length, 1);

    final other = EncryptedRestPersistence.withKey(
      NativeDatabase.memory(),
      SecretKey(List.filled(32, 9)),
    );
    addTearDown(other.close);
    await db.addOutbox(5, ['secret']);
    final sealed = (await db.customSelect('SELECT * FROM outbox').get()).single
        .read<String>('sealed');
    await other.customStatement('INSERT INTO outbox VALUES (5, ?)', [sealed]);
    expect(await other.loadOutbox(), isEmpty);
  });
}
