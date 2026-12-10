import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../store.dart';
import 'local_model.dart';
import 'rest_codec.dart';
import 'rest_transport.dart';

/// Durable state for one signed-in user: the documents last read from the
/// server, the documents each query returned, and writes not yet sent.
abstract interface class RestPersistence {
  /// path -> encoded REST fields, or null for a document known to be absent.
  Future<Map<String, String?>> loadDocuments();
  Future<void> saveDocuments(Map<String, String?> changes);

  /// query key -> document paths the server returned.
  Future<Map<String, List<String>>> loadQueries();
  Future<void> saveQuery(String key, List<String> paths);

  /// Ordered outbox: id -> encoded mutations sent as one atomic commit.
  Future<List<MapEntry<int, List<String>>>> loadOutbox();
  Future<void> addOutbox(int id, List<String> mutations);
  Future<void> removeOutbox(int id);

  Future<void> close();
}

/// Keeps nothing on disk. Used before sign-in and in tests.
class MemoryRestPersistence implements RestPersistence {
  final documents = <String, String?>{};
  final queries = <String, List<String>>{};
  final outbox = <int, List<String>>{};

  @override
  Future<Map<String, String?>> loadDocuments() async => Map.of(documents);
  @override
  Future<void> saveDocuments(Map<String, String?> changes) async =>
      documents.addAll(changes);
  @override
  Future<Map<String, List<String>>> loadQueries() async => Map.of(queries);
  @override
  Future<void> saveQuery(String key, List<String> paths) async =>
      queries[key] = paths;
  @override
  Future<List<MapEntry<int, List<String>>>> loadOutbox() async =>
      (outbox.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  @override
  Future<void> addOutbox(int id, List<String> mutations) async =>
      outbox[id] = mutations;
  @override
  Future<void> removeOutbox(int id) async => outbox.remove(id);
  @override
  Future<void> close() async {}
}

class _Group {
  _Group(this.id, this.mutations);
  final int id;
  final List<Mutation> mutations;
  final completer = Completer<void>();
}

/// [ClinicStore] over the Firestore REST API, for Linux.
///
/// Reads go to the server and fall back to the local cache when offline.
/// Writes apply locally at once, wait in a durable outbox, and are sent in
/// order; the returned future completes when the server accepts them, as
/// with the Firestore SDKs. Listeners poll, since REST has no push channel.
class RestClinicStore extends ClinicStore {
  RestClinicStore({
    required this.transport,
    RestPersistence? persistence,
    this.documentPollInterval = const Duration(seconds: 20),
    this.queryPollInterval = const Duration(seconds: 30),
    DateTime Function()? clock,
  }) : _persistence = persistence ?? MemoryRestPersistence(),
       _clock = clock ?? DateTime.now;

  final RestTransport transport;
  final Duration documentPollInterval;
  final Duration queryPollInterval;
  final DateTime Function() _clock;
  RestPersistence _persistence;

  RestCodec get codec => transport.codec;

  /// Server copies; a null value means the server says it does not exist.
  final _server = <String, Map<String, dynamic>?>{};

  /// Paths each query last returned from the server.
  final _queryResults = <String, Set<String>>{};
  final _outbox = <_Group>[];

  /// Documents written from this device since a server query last covered
  /// them, so a listener keeps showing them between write and next poll.
  final _recentLocal = <String>{};
  var _nextGroupId = 1;
  final _changes = StreamController<Set<String>>.broadcast(sync: true);
  final _watches = <String, _Watch>{};
  final _online = ValueNotifier<bool>(true);
  Timer? _retryTimer;
  var _retryDelay = const Duration(seconds: 2);
  bool _flushing = false;
  bool _active = true;
  var _epoch = 0;

  /// False after a request failed for lack of network, until one succeeds.
  ValueListenable<bool> get online => _online;

  /// Number of local writes the server has not accepted yet.
  int get pendingWriteCount => _outbox.length;

  // ---- user switching -----------------------------------------------------

  /// Swaps in another user's durable state, as on sign-in or sign-out.
  Future<void> usePersistence(RestPersistence persistence) async {
    _epoch++;
    _retryTimer?.cancel();
    for (final group in _outbox) {
      if (!group.completer.isCompleted) {
        group.completer.completeError(
          const StoreException('cancelled', 'Signed out'),
        );
      }
    }
    await _persistence.close();
    _persistence = persistence;
    _server.clear();
    _queryResults.clear();
    _outbox.clear();
    _recentLocal.clear();

    final reference = _referenceFor;
    for (final entry in (await persistence.loadDocuments()).entries) {
      _server[entry.key] = entry.value == null
          ? null
          : codec.decodeFields(
              jsonDecode(entry.value!) as Map<String, dynamic>,
              reference,
            );
    }
    for (final entry in (await persistence.loadQueries()).entries) {
      _queryResults[entry.key] = entry.value.toSet();
    }
    for (final entry in await persistence.loadOutbox()) {
      _outbox.add(
        _Group(entry.key, [
          for (final m in entry.value) decodeMutation(codec, m, reference),
        ]),
      );
      _nextGroupId = max(_nextGroupId, entry.key + 1);
    }
    _changes.add({..._server.keys, for (final g in _outbox) ...g.paths});
    for (final watch in _watches.values) {
      watch.restart();
    }
    unawaited(_flush());
  }

  /// Pauses polling while the window is hidden, to save reads and battery.
  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    for (final watch in _watches.values) {
      active ? watch.restart() : watch.pause();
    }
    if (active) unawaited(_flush());
  }

  DocumentReference<Map<String, dynamic>> _referenceFor(String path) =>
      _RestDocument(this, path);

  // ---- local view ---------------------------------------------------------

  bool _hasPending(String path) =>
      _outbox.any((g) => g.mutations.any((m) => m.path == path));

  /// Whether anything is known locally about [path].
  bool _knows(String path) => _server.containsKey(path) || _hasPending(path);

  /// The server copy with pending local writes applied on top.
  Map<String, dynamic>? _view(String path) {
    var data = _server[path];
    final now = Timestamp.fromDate(_clock());
    for (final group in _outbox) {
      for (final mutation in group.mutations) {
        if (mutation.path == path) data = applyMutation(data, mutation, now);
      }
    }
    return data;
  }

  Future<void> _acceptServer(Map<String, Map<String, dynamic>?> docs) async {
    if (docs.isEmpty) return;
    final changed = <String>{};
    final stored = <String, String?>{};
    for (final entry in docs.entries) {
      final before = _server[entry.key];
      final known = _server.containsKey(entry.key);
      _server[entry.key] = entry.value;
      if (!known || !storeValuesEqual(before, entry.value)) {
        changed.add(entry.key);
      }
      stored[entry.key] = entry.value == null
          ? null
          : jsonEncode(codec.encodeFields(entry.value!));
    }
    await _persistence.saveDocuments(stored);
    if (changed.isNotEmpty) _changes.add(changed);
  }

  void _markOnline(bool value) {
    if (_online.value == value) return;
    _online.value = value;
    if (value) unawaited(_flush());
  }

  Future<T> _network<T>(Future<T> Function() request) async {
    try {
      final result = await request();
      _markOnline(true);
      return result;
    } on StoreException catch (error) {
      if (error.isNetwork) _markOnline(false);
      rethrow;
    }
  }

  // ---- reads --------------------------------------------------------------

  Future<_Snapshot> _getDocument(String path, GetOptions? options) async {
    final source = options?.source ?? Source.serverAndCache;
    if (source != Source.cache) {
      try {
        final remote = await _network(() => transport.getDocument(path));
        await _acceptServer({
          path: remote == null
              ? null
              : codec.decodeFields(remote.fields, _referenceFor),
        });
        return _documentSnapshot(path, fromCache: false);
      } on StoreException catch (error) {
        if (!error.isNetwork || source == Source.server) rethrow;
      }
    }
    if (!_knows(path)) {
      throw const StoreException('unavailable', 'Not available offline');
    }
    return _documentSnapshot(path, fromCache: true);
  }

  _Snapshot _documentSnapshot(String path, {required bool fromCache}) =>
      _Snapshot(
        _RestDocument(this, path),
        _view(path),
        SnapshotMetadata(
          isFromCache: fromCache,
          hasPendingWrites: _hasPending(path),
        ),
      );

  static String _queryKey(QuerySpec spec) => jsonEncode({
    'c': spec.collectionPath,
    'g': spec.collectionGroup,
    'f': [
      for (final f in spec.filters) [f.field, f.op.name, _plain(f.value)],
    ],
    'o': [
      for (final o in spec.orders) [o.field, o.descending],
    ],
    'l': spec.limit,
  });

  static Object? _plain(Object? value) => switch (value) {
    DocumentReference() => {'ref': value.path},
    Timestamp() => {'ts': value.microsecondsSinceEpoch},
    DateTime() => {'ts': value.microsecondsSinceEpoch},
    List() => value.map(_plain).toList(),
    Map() => value.map((k, v) => MapEntry('$k', _plain(v))),
    _ => value,
  };

  Future<void> _fetchQuery(QuerySpec spec) async {
    final remote = await _network(() => transport.runQuery(spec));
    await _acceptServer({
      for (final doc in remote)
        doc.path: codec.decodeFields(doc.fields, _referenceFor),
    });
    _recentLocal.removeWhere((path) => queryCovers(spec, path));
    final key = _queryKey(spec);
    final paths = [for (final doc in remote) doc.path];
    _queryResults[key] = paths.toSet();
    await _persistence.saveQuery(key, paths);
    _changes.add({key});
  }

  _QuerySnapshot _querySnapshot(QuerySpec spec, {required bool fromCache}) {
    final known = _queryResults[_queryKey(spec)];
    final candidates = <String>{
      ...?known,
      if (known == null) ..._server.keys,
      for (final path in _recentLocal)
        if (queryCovers(spec, path)) path,
      for (final group in _outbox)
        for (final m in group.mutations)
          if (queryCovers(spec, m.path)) m.path,
    };
    final docs = evaluateQuery(spec, [
      for (final path in candidates)
        if (_view(path) case final data?) MapEntry(path, data),
    ]);
    final pending = docs.any((d) => _hasPending(d.key));
    final metadata = SnapshotMetadata(
      isFromCache: fromCache,
      hasPendingWrites: pending,
    );
    return _QuerySnapshot([
      for (final doc in docs)
        _QueryDocSnapshot(_RestDocument(this, doc.key), doc.value, metadata),
    ], metadata);
  }

  Future<_QuerySnapshot> _getQuery(QuerySpec spec, GetOptions? options) async {
    final source = options?.source ?? Source.serverAndCache;
    if (source != Source.cache) {
      try {
        await _fetchQuery(spec);
        return _querySnapshot(spec, fromCache: false);
      } on StoreException catch (error) {
        if (!error.isNetwork || source == Source.server) rethrow;
      }
    }
    return _querySnapshot(spec, fromCache: true);
  }

  // ---- writes -------------------------------------------------------------

  Future<void> _enqueue(List<Mutation> mutations) async {
    if (mutations.isEmpty) return;
    for (final mutation in mutations) {
      encodeWrite(codec, mutation); // validate before queueing
    }
    final group = _Group(_nextGroupId++, mutations);
    await _persistence.addOutbox(group.id, [
      for (final m in mutations) encodeMutation(codec, m),
    ]);
    _outbox.add(group);
    _changes.add(group.paths);
    unawaited(_flush());
    return group.completer.future;
  }

  Future<void> _flush() async {
    if (_flushing || !_active) return;
    _flushing = true;
    final epoch = _epoch;
    try {
      while (_outbox.isNotEmpty && epoch == _epoch) {
        final group = _outbox.first;
        try {
          await _network(
            () => transport.commit([
              for (final m in group.mutations) encodeWrite(codec, m),
            ]),
          );
        } on StoreException catch (error) {
          if (epoch != _epoch) return;
          if (error.isNetwork ||
              error.code == 'unauthenticated' ||
              error.code == 'resource-exhausted' ||
              error.code == 'aborted') {
            _scheduleRetry();
            return;
          }
          // The server refused it for good: drop it so the view reverts.
          await _finish(group, error);
          continue;
        }
        if (epoch != _epoch) return;
        // Fold the accepted write into the server copy until the next read.
        final now = Timestamp.fromDate(_clock());
        final accepted = <String, Map<String, dynamic>?>{};
        for (final m in group.mutations) {
          accepted[m.path] = applyMutation(
            accepted.containsKey(m.path) ? accepted[m.path] : _server[m.path],
            m,
            now,
          );
        }
        _outbox.remove(group);
        _recentLocal.addAll(accepted.keys);
        await _persistence.removeOutbox(group.id);
        await _acceptServer(accepted);
        _changes.add(group.paths);
        group.completer.complete();
        _retryDelay = const Duration(seconds: 2);
      }
    } finally {
      _flushing = false;
    }
  }

  Future<void> _finish(_Group group, StoreException error) async {
    _outbox.remove(group);
    await _persistence.removeOutbox(group.id);
    _changes.add(group.paths);
    group.completer.completeError(error);
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    _retryTimer = Timer(_retryDelay, () => unawaited(_flush()));
    _retryDelay = Duration(seconds: min(_retryDelay.inSeconds * 2, 60));
  }

  // ---- ClinicStore --------------------------------------------------------

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    if (storePathSegments(path).length.isEven) {
      throw ArgumentError.value(path, 'path', 'Not a collection path');
    }
    return _RestCollection(this, path);
  }

  @override
  DocumentReference<Map<String, dynamic>> doc(String path) {
    if (storePathSegments(path).length.isOdd) {
      throw ArgumentError.value(path, 'path', 'Not a document path');
    }
    return _RestDocument(this, path);
  }

  @override
  Query<Map<String, dynamic>> collectionGroup(String collectionId) =>
      _RestQuery(
        this,
        QuerySpec(collectionPath: collectionId, collectionGroup: true),
      );

  @override
  WriteBatch batch() => _RestBatch(this);

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(Transaction transaction) handler, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    Future<T> attempt() async {
      for (var tries = 0; ; tries++) {
        final id = await _network(transport.beginTransaction);
        final transaction = _RestTransaction(this, id);
        final T result;
        try {
          result = await handler(transaction);
        } catch (_) {
          unawaited(transport.rollback(id).catchError((_) {}));
          rethrow;
        }
        try {
          await _network(
            () => transport.commit([
              for (final m in transaction.writes) encodeWrite(codec, m),
            ], transaction: id),
          );
        } on StoreException catch (error) {
          if (error.code == 'aborted' && tries < 4) continue;
          rethrow;
        }
        final now = Timestamp.fromDate(_clock());
        final accepted = <String, Map<String, dynamic>?>{
          for (final entry in transaction.reads.entries) entry.key: entry.value,
        };
        for (final m in transaction.writes) {
          accepted[m.path] = applyMutation(accepted[m.path], m, now);
        }
        _recentLocal.addAll(transaction.writes.map((m) => m.path));
        await _acceptServer({
          for (final m in transaction.writes) m.path: accepted[m.path],
        });
        return result;
      }
    }

    return attempt().timeout(
      timeout,
      onTimeout: () =>
          throw const StoreException('deadline-exceeded', 'Transaction'),
    );
  }

  @override
  Future<void> waitForPendingWrites() async {
    if (_outbox.isEmpty) return;
    await Future.wait([
      for (final g in List.of(_outbox))
        g.completer.future.catchError((Object _) {}),
    ]);
  }

  _Watch _watch(String key, _Watch Function() create) =>
      _watches.putIfAbsent(key, create);

  @visibleForTesting
  Future<void> dispose() async {
    _retryTimer?.cancel();
    for (final watch in _watches.values.toList()) {
      watch.pause();
    }
    _watches.clear();
    await _changes.close();
    await _persistence.close();
  }
}

extension on _Group {
  Set<String> get paths => {for (final m in mutations) m.path};
}

// ---- listeners --------------------------------------------------------------

/// One polling loop shared by every listener of the same document or query.
class _Watch {
  _Watch({
    required this.store,
    required this.key,
    required this.interval,
    required this.fetch,
    required this.snapshot,
    required this.affectedBy,
  });

  final RestClinicStore store;
  final String key;
  final Duration interval;
  final Future<void> Function() fetch;
  final Object Function({required bool fromCache}) snapshot;
  final bool Function(Set<String> changed) affectedBy;

  final _controller = StreamController<Object>.broadcast(sync: true);
  StreamSubscription<Set<String>>? _localChanges;
  Timer? _timer;
  Object? latest;
  bool _fromCache = true;
  bool _hadServer = false;
  var _listeners = 0;
  var _generation = 0;

  Stream<Object> get stream => _controller.stream;

  void attach() {
    if (_listeners++ == 0) restart();
  }

  void detach() {
    if (--_listeners == 0) {
      pause();
      store._watches.remove(key);
    }
  }

  void pause() {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _localChanges?.cancel();
    _localChanges = null;
  }

  void restart() {
    if (_listeners == 0) return;
    pause();
    final generation = _generation;
    _localChanges = store._changes.stream.listen((changed) {
      if (affectedBy(changed)) _emit();
    });
    _poll(generation);
  }

  void _emit() {
    final next = snapshot(fromCache: _fromCache);
    latest = next;
    _controller.add(next);
  }

  Future<void> _poll(int generation) async {
    if (generation != _generation || !store._active) return;
    try {
      await fetch();
      if (generation != _generation) return;
      _fromCache = false;
      _hadServer = true;
      _emit();
    } on StoreException catch (error) {
      if (generation != _generation) return;
      if (error.isNetwork) {
        _fromCache = true;
        if (latest == null || _hadServer) _emit();
        _hadServer = false;
      } else {
        _controller.addError(error);
        return; // Like the SDKs, a refused listener stops.
      }
    }
    if (generation == _generation) {
      _timer = Timer(interval, () => _poll(generation));
    }
  }
}

Stream<T> _listen<T>(
  _Watch watch, {
  required bool includeMetadataChanges,
  required Object? Function(T value) content,
}) {
  late StreamController<T> controller;
  StreamSubscription<Object>? subscription;
  const unset = Object();
  Object? lastContent = unset;
  controller = StreamController<T>(
    onListen: () {
      void deliver(Object value) {
        final next = content(value as T);
        // Without metadata changes, only data changes reach the listener.
        if (!includeMetadataChanges &&
            !identical(lastContent, unset) &&
            storeValuesEqual(lastContent, next)) {
          return;
        }
        lastContent = next;
        controller.add(value as T);
      }

      subscription = watch.stream.listen(deliver, onError: controller.addError);
      watch.attach();
      if (watch.latest case final latest?) deliver(latest);
    },
    onCancel: () async {
      await subscription?.cancel();
      watch.detach();
    },
  );
  return controller.stream;
}

// ---- references -------------------------------------------------------------

class _RestQuery extends Query<Map<String, dynamic>> {
  _RestQuery(this.store, this.spec);

  @override
  final RestClinicStore store;
  @override
  final QuerySpec spec;

  @override
  Query<Map<String, dynamic>> where(
    Object field, {
    Object? isEqualTo,
    Object? arrayContains,
    List<Object?>? whereIn,
  }) {
    final filter = whereIn != null
        ? QueryFilter('$field', FilterOperator.whereIn, whereIn)
        : arrayContains != null
        ? QueryFilter('$field', FilterOperator.arrayContains, arrayContains)
        : QueryFilter('$field', FilterOperator.isEqualTo, isEqualTo);
    return _RestQuery(store, spec.copyWith(filters: [...spec.filters, filter]));
  }

  @override
  Query<Map<String, dynamic>> orderBy(
    Object field, {
    bool descending = false,
  }) => _RestQuery(
    store,
    spec.copyWith(
      orders: [
        ...spec.orders,
        QueryOrder('$field', descending: descending),
      ],
    ),
  );

  @override
  Query<Map<String, dynamic>> limit(int limit) =>
      _RestQuery(store, spec.copyWith(limit: limit));

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) =>
      store._getQuery(spec, options);

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
  }) {
    final key = 'q:${RestClinicStore._queryKey(spec)}';
    final queryKey = RestClinicStore._queryKey(spec);
    final watch = store._watch(
      key,
      () => _Watch(
        store: store,
        key: key,
        interval: store.queryPollInterval,
        fetch: () => store._fetchQuery(spec),
        snapshot: ({required fromCache}) =>
            store._querySnapshot(spec, fromCache: fromCache),
        affectedBy: (changed) =>
            changed.contains(queryKey) ||
            changed.any((path) => queryCovers(spec, path)),
      ),
    );
    return _listen<QuerySnapshot<Map<String, dynamic>>>(
      watch,
      includeMetadataChanges: includeMetadataChanges,
      content: (snapshot) => [
        for (final doc in snapshot.docs) [doc.reference.path, doc.data()],
      ],
    );
  }
}

class _RestCollection extends _RestQuery
    implements CollectionReference<Map<String, dynamic>> {
  _RestCollection(RestClinicStore store, this.path)
    : super(store, QuerySpec(collectionPath: path));

  @override
  final String path;

  @override
  String get id => path.split('/').last;

  @override
  DocumentReference<Map<String, dynamic>>? get parent {
    final segments = path.split('/');
    return segments.length == 1
        ? null
        : _RestDocument(
            store,
            segments.sublist(0, segments.length - 1).join('/'),
          );
  }

  @override
  DocumentReference<Map<String, dynamic>> doc([String? id]) =>
      _RestDocument(store, '$path/${id ?? autoId()}');

  @override
  Future<DocumentReference<Map<String, dynamic>>> add(
    Map<String, dynamic> data,
  ) async {
    final document = doc();
    await document.set(data);
    return document;
  }
}

final _random = Random.secure();
const _autoIdChars =
    'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';

/// A 20-character random ID, as the Firestore SDKs generate.
String autoId() => String.fromCharCodes([
  for (var i = 0; i < 20; i++)
    _autoIdChars.codeUnitAt(_random.nextInt(_autoIdChars.length)),
]);

class _RestDocument extends DocumentReference<Map<String, dynamic>> {
  _RestDocument(this.store, this.path) {
    storePathSegments(path);
  }

  @override
  final RestClinicStore store;
  @override
  final String path;

  @override
  String get id => path.split('/').last;

  @override
  CollectionReference<Map<String, dynamic>> get parent {
    final segments = path.split('/');
    return _RestCollection(
      store,
      segments.sublist(0, segments.length - 1).join('/'),
    );
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      store.collection('${this.path}/$path');

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) =>
      store._getDocument(path, options);

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) =>
      store._enqueue([
        Mutation(
          path,
          options?.merge == true ? MutationType.merge : MutationType.set,
          data,
        ),
      ]);

  @override
  Future<void> update(Map<String, Object?> data) =>
      store._enqueue([Mutation(path, MutationType.update, data)]);

  @override
  Future<void> delete() =>
      store._enqueue([Mutation(path, MutationType.delete)]);

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
  }) {
    final key = 'd:$path';
    final watch = store._watch(
      key,
      () => _Watch(
        store: store,
        key: key,
        interval: store.documentPollInterval,
        fetch: () =>
            store._getDocument(path, const GetOptions(source: Source.server)),
        snapshot: ({required fromCache}) =>
            store._documentSnapshot(path, fromCache: fromCache),
        affectedBy: (changed) => changed.contains(path),
      ),
    );
    return _listen<DocumentSnapshot<Map<String, dynamic>>>(
      watch,
      includeMetadataChanges: includeMetadataChanges,
      content: (snapshot) => [snapshot.exists, snapshot.data()],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DocumentReference && other.path == path;
  @override
  int get hashCode => path.hashCode;
}

class _Snapshot extends DocumentSnapshot<Map<String, dynamic>> {
  _Snapshot(this.reference, this._data, this.metadata);
  @override
  final DocumentReference<Map<String, dynamic>> reference;
  final Map<String, dynamic>? _data;
  @override
  final SnapshotMetadata metadata;

  @override
  String get id => reference.id;
  @override
  bool get exists => _data != null;
  @override
  Map<String, dynamic>? data() => _data;
}

class _QueryDocSnapshot extends QueryDocumentSnapshot<Map<String, dynamic>> {
  _QueryDocSnapshot(this.reference, this._data, this.metadata);
  @override
  final DocumentReference<Map<String, dynamic>> reference;
  final Map<String, dynamic> _data;
  @override
  final SnapshotMetadata metadata;

  @override
  String get id => reference.id;
  @override
  bool get exists => true;
  @override
  Map<String, dynamic> data() => _data;
}

class _QuerySnapshot extends QuerySnapshot<Map<String, dynamic>> {
  _QuerySnapshot(this.docs, this.metadata);
  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;
  @override
  final SnapshotMetadata metadata;
}

class _RestBatch implements WriteBatch {
  _RestBatch(this.store);
  final RestClinicStore store;
  final _mutations = <Mutation>[];
  bool _committed = false;

  void _add(Mutation mutation) {
    if (_committed) throw StateError('This batch was already committed.');
    _mutations.add(mutation);
  }

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) =>
      _add(
        Mutation(
          document.path,
          options?.merge == true ? MutationType.merge : MutationType.set,
          (data! as Map).cast<String, Object?>(),
        ),
      );

  @override
  void update(DocumentReference document, Map<String, Object?> data) =>
      _add(Mutation(document.path, MutationType.update, data));

  @override
  void delete(DocumentReference document) =>
      _add(Mutation(document.path, MutationType.delete));

  @override
  Future<void> commit() {
    _committed = true;
    return store._enqueue(List.of(_mutations));
  }
}

class _RestTransaction implements Transaction {
  _RestTransaction(this.store, this.id);
  final RestClinicStore store;
  final String id;
  final reads = <String, Map<String, dynamic>?>{};
  final writes = <Mutation>[];

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> document,
  ) async {
    if (writes.isNotEmpty) {
      throw const StoreException(
        'invalid-argument',
        'Transactions must read before they write.',
      );
    }
    final remote = await store._network(
      () => store.transport.getDocument(document.path, transaction: id),
    );
    final data = remote == null
        ? null
        : store.codec.decodeFields(remote.fields, store._referenceFor);
    reads[document.path] = data;
    return _Snapshot(
          _RestDocument(store, document.path),
          data,
          const SnapshotMetadata(),
        )
        as DocumentSnapshot<T>;
  }

  @override
  Transaction set<T>(
    DocumentReference<T> document,
    T data, [
    SetOptions? options,
  ]) {
    writes.add(
      Mutation(
        document.path,
        options?.merge == true ? MutationType.merge : MutationType.set,
        (data! as Map).cast<String, Object?>(),
      ),
    );
    return this;
  }

  @override
  Transaction update(DocumentReference document, Map<String, Object?> data) {
    writes.add(Mutation(document.path, MutationType.update, data));
    return this;
  }

  @override
  Transaction delete(DocumentReference document) {
    writes.add(Mutation(document.path, MutationType.delete));
    return this;
  }
}
