import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart' as cf;
import 'package:firebase_core/firebase_core.dart' show FirebaseException;

import 'store.dart';

/// [ClinicStore] backed by the official cloud_firestore plugin.
///
/// Used everywhere FlutterFire is supported. It only translates types:
/// queries, caching, offline queues and listeners are the plugin's own.
class FirestoreClinicStore extends ClinicStore {
  FirestoreClinicStore([cf.FirebaseFirestore? firestore])
    : native = firestore ?? cf.FirebaseFirestore.instance;

  final cf.FirebaseFirestore native;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection(this, native.collection(path));

  @override
  DocumentReference<Map<String, dynamic>> doc(String path) =>
      _Document(this, native.doc(path));

  @override
  Query<Map<String, dynamic>> collectionGroup(String collectionId) => _Query(
    this,
    native.collectionGroup(collectionId),
    QuerySpec(collectionPath: collectionId, collectionGroup: true),
  );

  @override
  WriteBatch batch() => _Batch(native.batch());

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(Transaction transaction) handler, {
    Duration timeout = const Duration(seconds: 30),
  }) => _guard(
    () => native.runTransaction(
      (transaction) => handler(_Transaction(this, transaction)),
      timeout: timeout,
    ),
  );

  @override
  Future<void> waitForPendingWrites() => _guard(native.waitForPendingWrites);

  // ---- value translation -------------------------------------------------

  Object? toNative(Object? value) => switch (value) {
    Timestamp() => cf.Timestamp(value.seconds, value.nanoseconds),
    FieldValue() => switch (value.kind) {
      FieldValueKind.serverTimestamp => cf.FieldValue.serverTimestamp(),
      FieldValueKind.increment => cf.FieldValue.increment(
        value.operand! as num,
      ),
      FieldValueKind.arrayUnion => cf.FieldValue.arrayUnion(
        (value.operand! as List).map(toNative).toList(),
      ),
      FieldValueKind.arrayRemove => cf.FieldValue.arrayRemove(
        (value.operand! as List).map(toNative).toList(),
      ),
      FieldValueKind.delete => cf.FieldValue.delete(),
    },
    _Document() => value.native,
    Map() => value.map((key, item) => MapEntry('$key', toNative(item))),
    List() => value.map(toNative).toList(),
    _ => value,
  };

  Map<String, dynamic> toNativeMap(Map<String, Object?> data) =>
      toNative(data)! as Map<String, dynamic>;

  Object? fromNative(Object? value) => switch (value) {
    cf.Timestamp() => Timestamp(value.seconds, value.nanoseconds),
    cf.DocumentReference<Map<String, dynamic>>() => _Document(this, value),
    Map() => <String, dynamic>{
      for (final entry in value.entries)
        '${entry.key}': fromNative(entry.value),
    },
    List() => value.map(fromNative).toList(),
    _ => value,
  };

  Map<String, dynamic>? fromNativeMap(Map<String, dynamic>? data) =>
      data == null ? null : fromNative(data)! as Map<String, dynamic>;

  Object _field(Object field) =>
      field == FieldPath.documentId ? cf.FieldPath.documentId : field;
}

StoreException _translate(FirebaseException error) =>
    StoreException(error.code, error.message);

Future<T> _guard<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on FirebaseException catch (error, stack) {
    Error.throwWithStackTrace(_translate(error), stack);
  }
}

Stream<T> _guardStream<T>(Stream<T> stream) => stream.handleError(
  (Object error, StackTrace stack) =>
      Error.throwWithStackTrace(_translate(error as FirebaseException), stack),
  test: (error) => error is FirebaseException,
);

cf.GetOptions? _getOptions(GetOptions? options) => options == null
    ? null
    : cf.GetOptions(
        source: switch (options.source) {
          Source.serverAndCache => cf.Source.serverAndCache,
          Source.server => cf.Source.server,
          Source.cache => cf.Source.cache,
        },
      );

SnapshotMetadata _metadata(cf.SnapshotMetadata metadata) => SnapshotMetadata(
  isFromCache: metadata.isFromCache,
  hasPendingWrites: metadata.hasPendingWrites,
);

class _Query extends Query<Map<String, dynamic>> {
  _Query(this.store, this.native, this.spec);

  @override
  final FirestoreClinicStore store;
  final cf.Query<Map<String, dynamic>> native;
  @override
  final QuerySpec spec;

  _Query _derive(cf.Query<Map<String, dynamic>> query, QuerySpec spec) =>
      _Query(store, query, spec);

  @override
  Query<Map<String, dynamic>> where(
    Object field, {
    Object? isEqualTo,
    Object? arrayContains,
    List<Object?>? whereIn,
  }) {
    final (op, value) = whereIn != null
        ? (FilterOperator.whereIn, whereIn)
        : arrayContains != null
        ? (FilterOperator.arrayContains, arrayContains)
        : (FilterOperator.isEqualTo, isEqualTo);
    return _derive(
      native.where(
        store._field(field),
        isEqualTo: op == FilterOperator.isEqualTo
            ? store.toNative(isEqualTo)
            : null,
        arrayContains: op == FilterOperator.arrayContains
            ? store.toNative(arrayContains)
            : null,
        whereIn: op == FilterOperator.whereIn
            ? whereIn!.map(store.toNative).toList()
            : null,
      ),
      spec.copyWith(
        filters: [...spec.filters, QueryFilter('$field', op, value)],
      ),
    );
  }

  @override
  Query<Map<String, dynamic>> orderBy(
    Object field, {
    bool descending = false,
  }) => _derive(
    native.orderBy(store._field(field), descending: descending),
    spec.copyWith(
      orders: [
        ...spec.orders,
        QueryOrder('$field', descending: descending),
      ],
    ),
  );

  @override
  Query<Map<String, dynamic>> limit(int limit) =>
      _derive(native.limit(limit), spec.copyWith(limit: limit));

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) =>
      _guard(
        () async =>
            _QuerySnapshot(store, await native.get(_getOptions(options))),
      );

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
  }) => _guardStream(
    native
        .snapshots(includeMetadataChanges: includeMetadataChanges)
        .map((snapshot) => _QuerySnapshot(store, snapshot)),
  );
}

class _Collection extends _Query
    implements CollectionReference<Map<String, dynamic>> {
  _Collection(FirestoreClinicStore store, this.nativeCollection)
    : super(
        store,
        nativeCollection,
        QuerySpec(collectionPath: nativeCollection.path),
      );

  final cf.CollectionReference<Map<String, dynamic>> nativeCollection;

  @override
  String get id => nativeCollection.id;
  @override
  String get path => nativeCollection.path;
  @override
  DocumentReference<Map<String, dynamic>>? get parent {
    final parent = nativeCollection.parent;
    return parent == null ? null : _Document(store, parent);
  }

  @override
  DocumentReference<Map<String, dynamic>> doc([String? id]) =>
      _Document(store, nativeCollection.doc(id));

  @override
  Future<DocumentReference<Map<String, dynamic>>> add(
    Map<String, dynamic> data,
  ) async {
    final document = doc();
    await document.set(data);
    return document;
  }
}

class _Document extends DocumentReference<Map<String, dynamic>> {
  _Document(this.store, this.native);

  @override
  final FirestoreClinicStore store;
  final cf.DocumentReference<Map<String, dynamic>> native;

  @override
  String get id => native.id;
  @override
  String get path => native.path;
  @override
  CollectionReference<Map<String, dynamic>> get parent =>
      _Collection(store, native.parent);

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _Collection(store, native.collection(path));

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) =>
      _guard(
        () async =>
            _DocumentSnapshot(store, await native.get(_getOptions(options))),
      );

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) => _guard(
    () => native.set(
      store.toNativeMap(data),
      options == null ? null : cf.SetOptions(merge: options.merge),
    ),
  );

  @override
  Future<void> update(Map<String, Object?> data) =>
      _guard(() => native.update(store.toNativeMap(data)));

  @override
  Future<void> delete() => _guard(native.delete);

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
  }) => _guardStream(
    native
        .snapshots(includeMetadataChanges: includeMetadataChanges)
        .map((snapshot) => _DocumentSnapshot(store, snapshot)),
  );

  @override
  bool operator ==(Object other) => other is _Document && other.path == path;
  @override
  int get hashCode => path.hashCode;
}

class _DocumentSnapshot extends DocumentSnapshot<Map<String, dynamic>> {
  _DocumentSnapshot(this.store, this.native);
  final FirestoreClinicStore store;
  final cf.DocumentSnapshot<Map<String, dynamic>> native;
  late final Map<String, dynamic>? _data = store.fromNativeMap(native.data());

  @override
  String get id => native.id;
  @override
  bool get exists => native.exists;
  @override
  Map<String, dynamic>? data() => _data;
  @override
  DocumentReference<Map<String, dynamic>> get reference =>
      _Document(store, native.reference);
  @override
  SnapshotMetadata get metadata => _metadata(native.metadata);
}

class _QueryDocumentSnapshot
    extends QueryDocumentSnapshot<Map<String, dynamic>> {
  _QueryDocumentSnapshot(this.store, this.native);
  final FirestoreClinicStore store;
  final cf.QueryDocumentSnapshot<Map<String, dynamic>> native;
  late final Map<String, dynamic> _data = store.fromNativeMap(native.data())!;

  @override
  String get id => native.id;
  @override
  bool get exists => true;
  @override
  Map<String, dynamic> data() => _data;
  @override
  DocumentReference<Map<String, dynamic>> get reference =>
      _Document(store, native.reference);
  @override
  SnapshotMetadata get metadata => _metadata(native.metadata);
}

class _QuerySnapshot extends QuerySnapshot<Map<String, dynamic>> {
  _QuerySnapshot(this.store, this.native);
  final FirestoreClinicStore store;
  final cf.QuerySnapshot<Map<String, dynamic>> native;

  @override
  late final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs = [
    for (final doc in native.docs) _QueryDocumentSnapshot(store, doc),
  ];
  @override
  SnapshotMetadata get metadata => _metadata(native.metadata);
}

cf.DocumentReference<Map<String, dynamic>> _nativeRef(DocumentReference ref) {
  if (ref is! _Document) {
    throw ArgumentError('Document belongs to a different store backend.');
  }
  return ref.native;
}

class _Batch implements WriteBatch {
  _Batch(this.native);
  final cf.WriteBatch native;

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    final ref = document as _Document;
    native.set(
      _nativeRef(ref),
      ref.store.toNativeMap(data! as Map<String, Object?>),
      options == null ? null : cf.SetOptions(merge: options.merge),
    );
  }

  @override
  void update(DocumentReference document, Map<String, Object?> data) {
    final ref = document as _Document;
    native.update(_nativeRef(ref), ref.store.toNativeMap(data));
  }

  @override
  void delete(DocumentReference document) =>
      native.delete(_nativeRef(document));

  @override
  Future<void> commit() => _guard(native.commit);
}

class _Transaction implements Transaction {
  _Transaction(this.store, this.native);
  final FirestoreClinicStore store;
  final cf.Transaction native;

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> document,
  ) => _guard(
    () async =>
        _DocumentSnapshot(store, await native.get(_nativeRef(document)))
            as DocumentSnapshot<T>,
  );

  @override
  Transaction set<T>(
    DocumentReference<T> document,
    T data, [
    SetOptions? options,
  ]) {
    native.set(
      _nativeRef(document),
      store.toNativeMap(data! as Map<String, Object?>),
      options == null ? null : cf.SetOptions(merge: options.merge),
    );
    return this;
  }

  @override
  Transaction update(DocumentReference document, Map<String, Object?> data) {
    native.update(_nativeRef(document), store.toNativeMap(data));
    return this;
  }

  @override
  Transaction delete(DocumentReference document) {
    native.delete(_nativeRef(document));
    return this;
  }
}
