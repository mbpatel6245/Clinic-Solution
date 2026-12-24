import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'rest_store.dart';

/// The Linux app's offline cache for one user, encrypted at rest.
///
/// Every value is sealed with AES-256-GCM under a random key that lives in
/// the system keyring, not on disk next to the data. The row's table and
/// key are bound in as associated data, so rows cannot be swapped around.
/// Each user has a separate database file named by a hash of their ID.
class EncryptedRestPersistence extends GeneratedDatabase
    implements RestPersistence {
  EncryptedRestPersistence._(super.executor, this._key);

  /// A database built on [executor] and sealed with [key]. For tests.
  factory EncryptedRestPersistence.withKey(
    QueryExecutor executor,
    SecretKey key,
  ) => EncryptedRestPersistence._(executor, key);

  /// Opens (or creates) the cache for [userId].
  static Future<EncryptedRestPersistence> open(
    String userId, {
    FlutterSecureStorage keyring = const FlutterSecureStorage(),
  }) async {
    final digest = await Sha256().hash(utf8.encode('uvilo-cache:$userId'));
    final label = digest.bytes
        .take(12)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final keyName = 'uvilo.cache.key.$label';
    var encoded = await keyring.read(key: keyName);
    if (encoded == null) {
      final random = Random.secure();
      encoded = base64Encode([
        for (var i = 0; i < 32; i++) random.nextInt(256),
      ]);
      await keyring.write(key: keyName, value: encoded);
    }
    return EncryptedRestPersistence._(
      driftDatabase(name: 'uvilo_cache_$label'),
      SecretKey(base64Decode(encoded)),
    );
  }

  final SecretKey _key;
  final _cipher = AesGcm.with256bits();

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      await customStatement(
        'CREATE TABLE documents (path_id TEXT PRIMARY KEY, sealed TEXT NOT NULL)',
      );
      await customStatement(
        'CREATE TABLE queries (query_id TEXT PRIMARY KEY, sealed TEXT NOT NULL)',
      );
      await customStatement(
        'CREATE TABLE outbox (id INTEGER PRIMARY KEY, sealed TEXT NOT NULL)',
      );
    },
  );

  /// Row IDs are keyed hashes so paths (which hold patient IDs) never
  /// appear in clear on disk.
  Future<String> _rowId(String table, String name) async {
    final mac = await Hmac.sha256().calculateMac(
      utf8.encode('$table\u0000$name'),
      secretKey: _key,
    );
    return base64Url.encode(mac.bytes);
  }

  Future<String> _seal(String table, String rowId, Object? value) async {
    final box = await _cipher.encrypt(
      utf8.encode(jsonEncode(value)),
      secretKey: _key,
      aad: utf8.encode('$table:$rowId'),
    );
    return base64Encode(box.concatenation());
  }

  Future<Object?> _open(String table, String rowId, String sealed) async {
    final box = SecretBox.fromConcatenation(
      base64Decode(sealed),
      nonceLength: _cipher.nonceLength,
      macLength: _cipher.macAlgorithm.macLength,
    );
    final clear = await _cipher.decrypt(
      box,
      secretKey: _key,
      aad: utf8.encode('$table:$rowId'),
    );
    return jsonDecode(utf8.decode(clear));
  }

  Future<List<Object?>> _rows(String table, String idColumn) async {
    final rows = await customSelect('SELECT * FROM $table').get();
    final values = <Object?>[];
    for (final row in rows) {
      final id = '${row.data[idColumn]}';
      try {
        values.add(await _open(table, id, row.read<String>('sealed')));
      } on SecretBoxAuthenticationError {
        // A tampered or foreign row is ignored rather than trusted.
      }
    }
    return values;
  }

  @override
  Future<Map<String, String?>> loadDocuments() async => {
    for (final row in await _rows('documents', 'path_id'))
      (row! as Map)['p'] as String: (row as Map)['f'] as String?,
  };

  @override
  Future<void> saveDocuments(Map<String, String?> changes) =>
      transaction(() async {
        for (final entry in changes.entries) {
          final id = await _rowId('documents', entry.key);
          await customStatement(
            'INSERT OR REPLACE INTO documents VALUES (?, ?)',
            [
              id,
              await _seal('documents', id, {'p': entry.key, 'f': entry.value}),
            ],
          );
        }
      });

  @override
  Future<Map<String, List<String>>> loadQueries() async => {
    for (final row in await _rows('queries', 'query_id'))
      (row! as Map)['k'] as String: ((row as Map)['p'] as List).cast<String>(),
  };

  @override
  Future<void> saveQuery(String key, List<String> paths) async {
    final id = await _rowId('queries', key);
    await customStatement('INSERT OR REPLACE INTO queries VALUES (?, ?)', [
      id,
      await _seal('queries', id, {'k': key, 'p': paths}),
    ]);
  }

  /// Removes every saved record but keeps changes waiting to be sent.
  Future<void> eraseCache() => transaction(() async {
    await customStatement('DELETE FROM documents');
    await customStatement('DELETE FROM queries');
  });

  @override
  Future<List<MapEntry<int, List<String>>>> loadOutbox() async {
    final rows = await customSelect('SELECT * FROM outbox ORDER BY id').get();
    final result = <MapEntry<int, List<String>>>[];
    for (final row in rows) {
      final id = row.read<int>('id');
      try {
        final value = await _open('outbox', '$id', row.read<String>('sealed'));
        result.add(MapEntry(id, (value! as List).cast<String>()));
      } on SecretBoxAuthenticationError {
        // Skip a row that fails authentication.
      }
    }
    return result;
  }

  @override
  Future<void> addOutbox(int id, List<String> mutations) async {
    await customStatement('INSERT OR REPLACE INTO outbox VALUES (?, ?)', [
      id,
      await _seal('outbox', '$id', mutations),
    ]);
  }

  @override
  Future<void> removeOutbox(int id) =>
      customStatement('DELETE FROM outbox WHERE id = ?', [id]);
}
