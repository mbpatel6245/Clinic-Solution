import 'dart:typed_data';

import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';

/// Lets the web app open Firestore again after it was terminated.
///
/// Erasing the saved data needs `terminate()`. The JavaScript SDK then opens
/// a fresh connection when asked, but the web plugin keeps hold of the closed
/// one for as long as the page lives, so the only way on was to load the
/// whole page again. This passes every call to a plugin connection that
/// [renew] replaces. The mobile and desktop plugins do not need it.
class RenewableFirestore extends FirebaseFirestorePlatform {
  RenewableFirestore._factory(this._plugin) : _current = null;

  RenewableFirestore._(this._plugin, FirebaseApp app, String databaseId)
    : super(appInstance: app, databaseChoice: databaseId) {
    renew();
  }

  final FirebaseFirestorePlatform _plugin;
  FirebaseFirestorePlatform? _current;

  static final _open = <RenewableFirestore>[];

  /// Call before the first use of `FirebaseFirestore.instance`.
  static void install() {
    final plugin = FirebaseFirestorePlatform.instance;
    if (plugin is RenewableFirestore) return;
    FirebaseFirestorePlatform.instance = RenewableFirestore._factory(plugin);
  }

  /// Replaces terminated connections. Settings must be applied again.
  static void renewAll() {
    for (final firestore in _open) {
      firestore.renew();
    }
  }

  void renew() =>
      _current = _plugin.delegateFor(app: app, databaseId: databaseId);

  FirebaseFirestorePlatform get _live => _current ?? _plugin;

  @override
  FirebaseFirestorePlatform delegateFor({
    required FirebaseApp app,
    required String databaseId,
  }) {
    final firestore = RenewableFirestore._(_plugin, app, databaseId);
    _open.add(firestore);
    return firestore;
  }

  @override
  void useEmulator(String host, int port) => _live.useEmulator(host, port);

  @override
  WriteBatchPlatform batch() => _live.batch();

  @override
  Future<void> clearPersistence() => _live.clearPersistence();

  @override
  CollectionReferencePlatform collection(String collectionPath) =>
      _live.collection(collectionPath);

  @override
  QueryPlatform collectionGroup(String collectionPath) =>
      _live.collectionGroup(collectionPath);

  @override
  Future<void> disableNetwork() => _live.disableNetwork();

  @override
  DocumentReferencePlatform doc(String documentPath) => _live.doc(documentPath);

  @override
  Future<void> enableNetwork() => _live.enableNetwork();

  @override
  Stream<void> snapshotsInSync() => _live.snapshotsInSync();

  @override
  LoadBundleTaskPlatform loadBundle(Uint8List bundle) =>
      _live.loadBundle(bundle);

  @override
  Future<QuerySnapshotPlatform> namedQueryGet(
    String name, {
    GetOptions options = const GetOptions(),
  }) => _live.namedQueryGet(name, options: options);

  @override
  Future<T?> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) => _live.runTransaction(
    transactionHandler,
    timeout: timeout,
    maxAttempts: maxAttempts,
  );

  @override
  Settings get settings => _live.settings;

  @override
  set settings(Settings settings) => _live.settings = settings;

  @override
  Future<void> terminate() => _live.terminate();

  @override
  Future<void> waitForPendingWrites() => _live.waitForPendingWrites();

  @override
  PersistentCacheIndexManagerPlatform? persistentCacheIndexManager() =>
      _live.persistentCacheIndexManager();

  @override
  Future<void> setLoggingEnabled(bool enabled) =>
      _live.setLoggingEnabled(enabled);

  @override
  PipelinePlatform pipeline(List<Map<String, dynamic>> initialStages) =>
      _live.pipeline(initialStages);

  @override
  Future<PipelineSnapshotPlatform> executePipeline(
    List<Map<String, dynamic>> stages, {
    Map<String, dynamic>? options,
  }) => _live.executePipeline(stages, options: options);
}
