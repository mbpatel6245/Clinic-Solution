import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../store.dart';
import 'rest_codec.dart';

/// A document as the server returned it.
class RemoteDocument {
  const RemoteDocument(this.path, this.fields);
  final String path;

  /// Encoded REST fields; decode with [RestCodec.decodeFields].
  final Map<String, dynamic> fields;
}

/// Supplies Firebase ID tokens; `force` asks for a fresh one after a 401.
typedef IdTokenSource = Future<String?> Function({bool force});

/// Thin HTTP client for the Firestore REST API. Knows nothing about caching.
class RestTransport {
  RestTransport({
    required this.codec,
    required this.idToken,
    http.Client? client,
    Uri? base,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client(),
       base = base ?? Uri.https('firestore.googleapis.com', '/v1/') {
    final loopback = ['localhost', '127.0.0.1', '::1'].contains(this.base.host);
    if (this.base.scheme != 'https' &&
        !(this.base.scheme == 'http' && loopback)) {
      throw ArgumentError('HTTPS or a loopback emulator is required.');
    }
  }

  final RestCodec codec;
  final IdTokenSource idToken;
  final http.Client _client;
  final Uri base;
  final Duration timeout;

  Uri _uri(String resource, [Map<String, String>? query]) =>
      base.replace(path: '${base.path}$resource', queryParameters: query);

  Future<Object?> _send(
    String method,
    String resource, {
    Object? body,
    Map<String, String>? query,
  }) async {
    for (var attempt = 0; ; attempt++) {
      final token = await idToken(force: attempt > 0);
      if (token == null) {
        throw const StoreException('unauthenticated', 'Not signed in');
      }
      final request = http.Request(method, _uri(resource, query))
        ..headers['Authorization'] = 'Bearer $token';
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }
      final http.Response response;
      try {
        response = await http.Response.fromStream(
          await _client.send(request).timeout(timeout),
        ).timeout(timeout);
      } on TimeoutException {
        throw const StoreException('unavailable', 'timeout');
      } on http.ClientException {
        throw const StoreException('unavailable', 'network');
      }
      if (response.statusCode == 401 && attempt == 0) continue;
      final decoded = response.body.isEmpty ? null : jsonDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return decoded;
      }
      throw errorFrom(response.statusCode, decoded);
    }
  }

  static StoreException errorFrom(int status, Object? body) {
    final error = body is Map
        ? body['error']
        : body is List && body.isNotEmpty && body.first is Map
        ? (body.first as Map)['error']
        : null;
    final grpc = error is Map ? '${error['status'] ?? ''}' : '';
    final code = switch (grpc) {
      'NOT_FOUND' => 'not-found',
      'PERMISSION_DENIED' => 'permission-denied',
      'UNAUTHENTICATED' => 'unauthenticated',
      'ABORTED' => 'aborted',
      'FAILED_PRECONDITION' => 'failed-precondition',
      'ALREADY_EXISTS' => 'already-exists',
      'INVALID_ARGUMENT' => 'invalid-argument',
      'RESOURCE_EXHAUSTED' => 'resource-exhausted',
      'DEADLINE_EXCEEDED' => 'deadline-exceeded',
      'UNAVAILABLE' => 'unavailable',
      'CANCELLED' => 'cancelled',
      _ => switch (status) {
        404 => 'not-found',
        403 => 'permission-denied',
        401 => 'unauthenticated',
        409 => 'aborted',
        429 => 'resource-exhausted',
        >= 500 => 'unavailable',
        _ => 'unknown',
      },
    };
    // Only the code is kept; server messages can echo request data.
    return StoreException(code);
  }

  /// Fetches one document; null when it does not exist.
  Future<RemoteDocument?> getDocument(
    String path, {
    String? transaction,
  }) async {
    try {
      final body =
          await _send(
                'GET',
                codec.documentName(path),
                query: transaction == null
                    ? null
                    : {'transaction': transaction},
              )
              as Map<String, dynamic>;
      return RemoteDocument(
        path,
        (body['fields'] as Map<String, dynamic>?) ?? const {},
      );
    } on StoreException catch (error) {
      if (error.code == 'not-found') return null;
      rethrow;
    }
  }

  Map<String, Object?> _filter(QueryFilter filter, QuerySpec spec) {
    final field = {'fieldPath': encodeFieldPath(splitFieldPath(filter.field))};
    final isId = filter.field == FieldPath.documentId;
    Map<String, Object?> encode(Object? value) {
      if (isId && value is String) {
        return {
          'referenceValue': codec.documentName('${spec.collectionPath}/$value'),
        };
      }
      return codec.encodeValue(value);
    }

    if (filter.op == FilterOperator.isEqualTo && filter.value == null) {
      return {
        'unaryFilter': {'op': 'IS_NULL', 'field': field},
      };
    }
    return {
      'fieldFilter': {
        'field': field,
        'op': switch (filter.op) {
          FilterOperator.isEqualTo => 'EQUAL',
          FilterOperator.arrayContains => 'ARRAY_CONTAINS',
          FilterOperator.whereIn => 'IN',
        },
        'value': filter.op == FilterOperator.whereIn
            ? {
                'arrayValue': {
                  'values': [for (final v in filter.value! as List) encode(v)],
                },
              }
            : encode(filter.value),
      },
    };
  }

  /// Runs [spec] on the server.
  Future<List<RemoteDocument>> runQuery(QuerySpec spec) async {
    final String parent;
    final String collectionId;
    if (spec.collectionGroup) {
      parent = codec.documentsRoot;
      collectionId = spec.collectionPath;
    } else {
      final segments = storePathSegments(spec.collectionPath);
      collectionId = segments.last;
      parent = segments.length == 1
          ? codec.documentsRoot
          : codec.documentName(
              segments.sublist(0, segments.length - 1).join('/'),
            );
    }
    final filters = [for (final f in spec.filters) _filter(f, spec)];
    final body =
        await _send(
              'POST',
              '$parent:runQuery',
              body: {
                'structuredQuery': {
                  'from': [
                    {
                      'collectionId': collectionId,
                      if (spec.collectionGroup) 'allDescendants': true,
                    },
                  ],
                  if (filters.length == 1) 'where': filters.single,
                  if (filters.length > 1)
                    'where': {
                      'compositeFilter': {'op': 'AND', 'filters': filters},
                    },
                  if (spec.orders.isNotEmpty)
                    'orderBy': [
                      for (final o in spec.orders)
                        {
                          'field': {
                            'fieldPath': encodeFieldPath(
                              splitFieldPath(o.field),
                            ),
                          },
                          'direction': o.descending
                              ? 'DESCENDING'
                              : 'ASCENDING',
                        },
                    ],
                  'limit': ?spec.limit,
                },
              },
            )
            as List;
    return [
      for (final entry in body)
        if ((entry as Map)['document'] case final Map doc)
          RemoteDocument(
            codec.pathOf(doc['name'] as String),
            (doc['fields'] as Map<String, dynamic>?) ?? const {},
          ),
    ];
  }

  Future<String> beginTransaction() async {
    final body =
        await _send(
              'POST',
              '${codec.documentsRoot}:beginTransaction',
              body: const <String, Object?>{},
            )
            as Map<String, dynamic>;
    return body['transaction'] as String;
  }

  Future<void> rollback(String transaction) async {
    await _send(
      'POST',
      '${codec.documentsRoot}:rollback',
      body: {'transaction': transaction},
    );
  }

  /// Applies [writes] atomically.
  Future<void> commit(
    List<Map<String, Object?>> writes, {
    String? transaction,
  }) async {
    await _send(
      'POST',
      '${codec.documentsRoot}:commit',
      body: {'writes': writes, 'transaction': ?transaction},
    );
  }
}
