/// The app's document database API.
///
/// Every screen and service talks to this library, never to a Firebase SDK
/// directly. Two backends implement it:
///  * [FirestoreClinicStore] wraps the official cloud_firestore plugin on
///    Android, iOS, macOS, Windows and web.
///  * `RestClinicStore` talks to the Firestore REST API in pure Dart on Linux,
///    where Firebase ships no Flutter SDK.
///
/// The names deliberately mirror cloud_firestore so the two read the same.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

/// A point in time stored with microsecond precision, like Firestore's.
@immutable
class Timestamp implements Comparable<Timestamp> {
  const Timestamp(this.seconds, this.nanoseconds);

  factory Timestamp.fromDate(DateTime date) =>
      Timestamp.fromMicrosecondsSinceEpoch(date.microsecondsSinceEpoch);

  factory Timestamp.fromMillisecondsSinceEpoch(int milliseconds) =>
      Timestamp.fromMicrosecondsSinceEpoch(milliseconds * 1000);

  factory Timestamp.fromMicrosecondsSinceEpoch(int microseconds) {
    final seconds = (microseconds / 1000000).floor();
    return Timestamp(seconds, (microseconds - seconds * 1000000) * 1000);
  }

  factory Timestamp.now() => Timestamp.fromDate(DateTime.now());

  final int seconds;
  final int nanoseconds;

  int get microsecondsSinceEpoch => seconds * 1000000 + nanoseconds ~/ 1000;
  int get millisecondsSinceEpoch => microsecondsSinceEpoch ~/ 1000;

  DateTime toDate() =>
      DateTime.fromMicrosecondsSinceEpoch(microsecondsSinceEpoch);

  @override
  int compareTo(Timestamp other) => seconds == other.seconds
      ? nanoseconds.compareTo(other.nanoseconds)
      : seconds.compareTo(other.seconds);

  @override
  bool operator ==(Object other) =>
      other is Timestamp &&
      other.seconds == seconds &&
      other.nanoseconds == nanoseconds;

  @override
  int get hashCode => Object.hash(seconds, nanoseconds);

  @override
  String toString() => 'Timestamp(${toDate().toUtc().toIso8601String()})';
}

enum FieldValueKind {
  serverTimestamp,
  increment,
  arrayUnion,
  arrayRemove,
  delete,
}

/// Write-time instructions the server applies to a field.
@immutable
class FieldValue {
  const FieldValue._(this.kind, [this.operand]);

  factory FieldValue.serverTimestamp() =>
      const FieldValue._(FieldValueKind.serverTimestamp);
  factory FieldValue.increment(num by) =>
      FieldValue._(FieldValueKind.increment, by);
  factory FieldValue.arrayUnion(List<Object?> elements) =>
      FieldValue._(FieldValueKind.arrayUnion, List.unmodifiable(elements));
  factory FieldValue.arrayRemove(List<Object?> elements) =>
      FieldValue._(FieldValueKind.arrayRemove, List.unmodifiable(elements));
  factory FieldValue.delete() => const FieldValue._(FieldValueKind.delete);

  final FieldValueKind kind;

  /// The number for [FieldValueKind.increment] or the list for array ops.
  final Object? operand;
}

/// Refers to the document ID in [Query.where] and [Query.orderBy].
abstract final class FieldPath {
  static const documentId = '__name__';
}

enum Source { serverAndCache, server, cache }

@immutable
class GetOptions {
  const GetOptions({this.source = Source.serverAndCache});
  final Source source;
}

@immutable
class SetOptions {
  const SetOptions({this.merge = false});
  final bool merge;
}

/// A failure from either backend, with Firestore's error codes such as
/// `unavailable`, `permission-denied`, `not-found` or `aborted`.
class StoreException implements Exception {
  const StoreException(this.code, [this.message]);
  final String code;
  final String? message;

  bool get isNetwork =>
      code == 'unavailable' ||
      code == 'deadline-exceeded' ||
      code == 'network-request-failed';

  @override
  String toString() => 'StoreException($code)';
}

@immutable
class SnapshotMetadata {
  const SnapshotMetadata({
    this.isFromCache = false,
    this.hasPendingWrites = false,
  });
  final bool isFromCache;
  final bool hasPendingWrites;
}

enum FilterOperator { isEqualTo, arrayContains, whereIn }

@immutable
class QueryFilter {
  const QueryFilter(this.field, this.op, this.value);
  final String field;
  final FilterOperator op;
  final Object? value;
}

@immutable
class QueryOrder {
  const QueryOrder(this.field, {this.descending = false});
  final String field;
  final bool descending;
}

/// A backend-neutral description of a query: which documents and in what
/// order. Backends translate it into their own request.
@immutable
class QuerySpec {
  const QuerySpec({
    required this.collectionPath,
    this.collectionGroup = false,
    this.filters = const [],
    this.orders = const [],
    this.limit,
  });

  /// Path of the collection, or just its ID for a collection group.
  final String collectionPath;
  final bool collectionGroup;
  final List<QueryFilter> filters;
  final List<QueryOrder> orders;
  final int? limit;

  QuerySpec copyWith({
    List<QueryFilter>? filters,
    List<QueryOrder>? orders,
    int? limit,
  }) => QuerySpec(
    collectionPath: collectionPath,
    collectionGroup: collectionGroup,
    filters: filters ?? this.filters,
    orders: orders ?? this.orders,
    limit: limit ?? this.limit,
  );
}

/// Splits `a/b/c/d` into segments and checks it is well formed.
List<String> storePathSegments(String path) {
  final segments = path.split('/');
  if (segments.isEmpty || segments.any((s) => s.isEmpty)) {
    throw ArgumentError.value(path, 'path', 'Invalid document path');
  }
  return segments;
}

abstract class DocumentSnapshot<T extends Object?> {
  String get id;
  bool get exists;
  T? data();
  DocumentReference<T> get reference;
  SnapshotMetadata get metadata;

  /// The value at a top-level [field], or null.
  Object? get(String field) {
    final value = data();
    return value is Map ? value[field] : null;
  }
}

abstract class QueryDocumentSnapshot<T extends Object?>
    extends DocumentSnapshot<T> {
  @override
  T data();
}

abstract class QuerySnapshot<T extends Object?> {
  List<QueryDocumentSnapshot<T>> get docs;
  SnapshotMetadata get metadata;
  int get size => docs.length;
}

abstract class Query<T extends Object?> {
  ClinicStore get store;
  QuerySpec get spec;

  Query<T> where(
    Object field, {
    Object? isEqualTo,
    Object? arrayContains,
    List<Object?>? whereIn,
  });
  Query<T> orderBy(Object field, {bool descending = false});
  Query<T> limit(int limit);
  Future<QuerySnapshot<T>> get([GetOptions? options]);
  Stream<QuerySnapshot<T>> snapshots({bool includeMetadataChanges = false});
}

abstract class CollectionReference<T extends Object?> extends Query<T> {
  String get id;
  String get path;
  DocumentReference<Map<String, dynamic>>? get parent;
  DocumentReference<T> doc([String? id]);

  /// Creates a document with a generated ID.
  Future<DocumentReference<T>> add(T data) async {
    final document = doc();
    await document.set(data);
    return document;
  }
}

abstract class DocumentReference<T extends Object?> {
  ClinicStore get store;
  String get id;
  String get path;
  CollectionReference<T> get parent;
  CollectionReference<Map<String, dynamic>> collection(String path);
  Future<DocumentSnapshot<T>> get([GetOptions? options]);
  Future<void> set(T data, [SetOptions? options]);
  Future<void> update(Map<String, Object?> data);
  Future<void> delete();
  Stream<DocumentSnapshot<T>> snapshots({bool includeMetadataChanges = false});
}

abstract class WriteBatch {
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]);
  void update(DocumentReference document, Map<String, Object?> data);
  void delete(DocumentReference document);
  Future<void> commit();
}

abstract class Transaction {
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> document,
  );
  Transaction set<T>(
    DocumentReference<T> document,
    T data, [
    SetOptions? options,
  ]);
  Transaction update(DocumentReference document, Map<String, Object?> data);
  Transaction delete(DocumentReference document);
}

abstract class ClinicStore {
  /// The store the running app uses. Set once during start-up.
  static ClinicStore get instance {
    final value = _instance;
    if (value == null) {
      throw StateError('ClinicStore.instance used before start-up set it.');
    }
    return value;
  }

  static set instance(ClinicStore value) => _instance = value;
  static ClinicStore? _instance;

  @visibleForTesting
  static void resetForTesting() => _instance = null;

  CollectionReference<Map<String, dynamic>> collection(String path);
  DocumentReference<Map<String, dynamic>> doc(String path);
  Query<Map<String, dynamic>> collectionGroup(String collectionId);
  WriteBatch batch();
  Future<T> runTransaction<T>(
    Future<T> Function(Transaction transaction) handler, {
    Duration timeout = const Duration(seconds: 30),
  });

  /// Completes once every queued local write has reached the server.
  Future<void> waitForPendingWrites();
}
