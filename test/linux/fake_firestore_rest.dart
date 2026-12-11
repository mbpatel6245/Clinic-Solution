import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A small in-memory Firestore REST server for tests.
///
/// It works on raw REST JSON, independently of the app's codec, so tests
/// check that the app sends what Firestore actually expects.
class FakeFirestoreRest {
  FakeFirestoreRest({this.projectId = 'demo-clinic'});

  final String projectId;
  String get root => 'projects/$projectId/databases/(default)/documents';

  /// Document name -> REST fields.
  final docs = <String, Map<String, dynamic>>{};
  final requests = <String>[];
  bool offline = false;
  String? denyPathPrefix;
  int abortNextCommits = 0;

  late final http.Client client = MockClient(_handle);

  void put(String path, Map<String, dynamic> fields) =>
      docs['$root/$path'] = fields;

  Map<String, dynamic>? fieldsOf(String path) => docs['$root/$path'];

  Future<http.Response> _handle(http.Request request) async {
    if (offline) throw http.ClientException('offline');
    final path = Uri.decodeComponent(request.url.path).replaceFirst('/v1/', '');
    requests.add('${request.method} $path');
    if (request.headers['Authorization'] != 'Bearer token') {
      return _error(401, 'UNAUTHENTICATED');
    }
    if (request.method == 'GET') {
      final doc = docs[path];
      if (doc == null) return _error(404, 'NOT_FOUND');
      return _json({'name': path, 'fields': doc});
    }
    final body = jsonDecode(request.body) as Map<String, dynamic>;
    if (path.endsWith(':commit')) return _commit(body);
    if (path.endsWith(':beginTransaction')) {
      return _json({'transaction': 'dHg='});
    }
    if (path.endsWith(':rollback')) return _json({});
    if (path.endsWith(':runQuery')) {
      return _query(path.substring(0, path.length - ':runQuery'.length), body);
    }
    return _error(400, 'INVALID_ARGUMENT');
  }

  http.Response _json(Object body) => http.Response(jsonEncode(body), 200);
  http.Response _error(int code, String status) => http.Response(
    jsonEncode({
      'error': {'code': code, 'status': status, 'message': status},
    }),
    code,
  );

  http.Response _commit(Map<String, dynamic> body) {
    if (abortNextCommits > 0 && body['transaction'] != null) {
      abortNextCommits--;
      return _error(409, 'ABORTED');
    }
    final writes = (body['writes'] as List).cast<Map<String, dynamic>>();
    final staged = Map.of(docs);
    for (final write in writes) {
      final name =
          (write['delete'] ?? (write['update'] as Map)['name']) as String;
      if (denyPathPrefix != null && name.startsWith('$root/$denyPathPrefix')) {
        return _error(403, 'PERMISSION_DENIED');
      }
      if (write['delete'] != null) {
        staged.remove(name);
        continue;
      }
      final update = write['update'] as Map<String, dynamic>;
      final fields = Map<String, dynamic>.from(
        (update['fields'] as Map?) ?? const {},
      );
      if ((write['currentDocument'] as Map?)?['exists'] == true &&
          !staged.containsKey(name)) {
        return _error(404, 'NOT_FOUND');
      }
      final mask = (write['updateMask'] as Map?)?['fieldPaths'] as List?;
      Map<String, dynamic> next;
      if (mask == null) {
        next = fields;
      } else {
        next = _deepCopy(staged[name] ?? const {});
        for (final p in mask.cast<String>()) {
          final segments = _segments(p);
          final value = _read(fields, segments);
          if (value == null) {
            _remove(next, segments);
          } else {
            _write(next, segments, value);
          }
        }
      }
      for (final t
          in ((write['updateTransforms'] as List?) ?? const [])
              .cast<Map<String, dynamic>>()) {
        final segments = _segments(t['fieldPath'] as String);
        if (t['setToServerValue'] == 'REQUEST_TIME') {
          _write(next, segments, {
            'timestampValue': '2026-12-10T10:00:00.000000000Z',
          });
        } else if (t['increment'] != null) {
          final current = _read(next, segments);
          final base = int.parse('${current?['integerValue'] ?? 0}');
          final by = int.parse('${(t['increment'] as Map)['integerValue']}');
          _write(next, segments, {'integerValue': '${base + by}'});
        } else if (t['appendMissingElements'] != null) {
          final current =
              ((_read(next, segments)?['arrayValue'] as Map?)?['values']
                      as List?)
                  ?.toList() ??
              [];
          for (final v
              in (t['appendMissingElements'] as Map)['values'] as List) {
            if (!current.any((e) => jsonEncode(e) == jsonEncode(v))) {
              current.add(v);
            }
          }
          _write(next, segments, {
            'arrayValue': {'values': current},
          });
        } else if (t['removeAllFromArray'] != null) {
          final remove = ((t['removeAllFromArray'] as Map)['values'] as List)
              .map(jsonEncode)
              .toSet();
          final current =
              ((_read(next, segments)?['arrayValue'] as Map?)?['values']
                      as List?)
                  ?.where((e) => !remove.contains(jsonEncode(e)))
                  .toList() ??
              [];
          _write(next, segments, {
            'arrayValue': {'values': current},
          });
        }
      }
      staged[name] = next;
    }
    docs
      ..clear()
      ..addAll(staged);
    return _json({'writeResults': []});
  }

  http.Response _query(String parent, Map<String, dynamic> body) {
    final query = body['structuredQuery'] as Map<String, dynamic>;
    final from = (query['from'] as List).single as Map<String, dynamic>;
    final collectionId = from['collectionId'] as String;
    final group = from['allDescendants'] == true;
    final filters = <Map<String, dynamic>>[];
    final where = query['where'] as Map<String, dynamic>?;
    if (where != null) {
      if (where['compositeFilter'] != null) {
        filters.addAll(
          ((where['compositeFilter'] as Map)['filters'] as List)
              .cast<Map<String, dynamic>>(),
        );
      } else {
        filters.add(where);
      }
    }
    var results = docs.entries.where((entry) {
      final segments = entry.key.split('/');
      final docParent = segments.sublist(0, segments.length - 2).join('/');
      if (segments[segments.length - 2] != collectionId) return false;
      if (!group && docParent != parent) return false;
      for (final filter in filters) {
        final f = filter['fieldFilter'] as Map<String, dynamic>;
        final fieldPath = (f['field'] as Map)['fieldPath'] as String;
        final value = jsonEncode(f['value']);
        final actual = fieldPath == '__name__'
            ? jsonEncode({'referenceValue': entry.key})
            : jsonEncode(_read(entry.value, _segments(fieldPath)));
        switch (f['op']) {
          case 'EQUAL':
            if (actual != value) return false;
          case 'IN':
            final options =
                ((f['value'] as Map)['arrayValue'] as Map)['values'] as List;
            if (!options.map(jsonEncode).contains(actual)) return false;
          default:
            throw UnsupportedError('${f['op']}');
        }
      }
      return true;
    }).toList();
    final orders = (query['orderBy'] as List?)?.cast<Map<String, dynamic>>();
    if (orders != null && orders.isNotEmpty) {
      final field = _segments(
        (orders.first['field'] as Map)['fieldPath'] as String,
      );
      final descending = orders.first['direction'] == 'DESCENDING';
      results = results.where((e) => _read(e.value, field) != null).toList()
        ..sort((a, b) {
          final x = '${_read(a.value, field)!.values.first}';
          final y = '${_read(b.value, field)!.values.first}';
          return descending ? y.compareTo(x) : x.compareTo(y);
        });
    }
    final limit = query['limit'] as int?;
    if (limit != null && results.length > limit) {
      results = results.sublist(0, limit);
    }
    return _json([
      for (final e in results)
        {
          'document': {'name': e.key, 'fields': e.value},
          'readTime': '2026-12-10T10:00:00Z',
        },
      if (results.isEmpty) {'readTime': '2026-12-10T10:00:00Z'},
    ]);
  }
}

List<String> _segments(String path) => [
  for (final s in RegExp(r'`((?:[^`\\]|\\.)*)`|([^.]+)').allMatches(path))
    s[1]?.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!) ?? s[2]!,
];

Map<String, dynamic> _deepCopy(Map<String, dynamic> m) =>
    jsonDecode(jsonEncode(m)) as Map<String, dynamic>;

Map<String, dynamic>? _read(Map<String, dynamic> fields, List<String> path) {
  Map<String, dynamic>? current = fields;
  Map<String, dynamic>? value;
  for (var i = 0; i < path.length; i++) {
    value = current?[path[i]] as Map<String, dynamic>?;
    if (value == null) return null;
    if (i < path.length - 1) {
      current = (value['mapValue'] as Map?)?['fields'] as Map<String, dynamic>?;
    }
  }
  return value;
}

void _write(Map<String, dynamic> fields, List<String> path, Object value) {
  var current = fields;
  for (final segment in path.take(path.length - 1)) {
    final existing = current[segment] as Map<String, dynamic>?;
    final map = existing?['mapValue'] as Map<String, dynamic>?;
    if (map == null) {
      final created = <String, dynamic>{};
      current[segment] = {
        'mapValue': {'fields': created},
      };
      current = created;
    } else {
      current = (map['fields'] ??= <String, dynamic>{}) as Map<String, dynamic>;
    }
  }
  current[path.last] = value;
}

void _remove(Map<String, dynamic> fields, List<String> path) {
  var current = fields;
  for (final segment in path.take(path.length - 1)) {
    final map = (current[segment] as Map?)?['mapValue'] as Map?;
    final next = map?['fields'] as Map<String, dynamic>?;
    if (next == null) return;
    current = next;
  }
  current.remove(path.last);
}
