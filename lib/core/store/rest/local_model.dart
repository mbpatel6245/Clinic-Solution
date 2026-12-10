import 'dart:convert';
import 'dart:typed_data';

import '../store.dart';
import 'rest_codec.dart';

/// How a queued write changes one document.
enum MutationType { set, merge, update, delete }

/// One document write, kept in the outbox until the server accepts it.
class Mutation {
  Mutation(this.path, this.type, [Map<String, Object?>? data])
    : data = data ?? const {};

  final String path;
  final MutationType type;

  /// For [MutationType.update], keys are field paths such as `roles.c1`.
  final Map<String, Object?> data;
}

/// Firestore equality: 1 == 1.0, and maps/lists compare by content.
bool storeValuesEqual(Object? a, Object? b) {
  if (a is num && b is num) return a == b;
  if (a is DocumentReference && b is DocumentReference) return a.path == b.path;
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && storeValuesEqual(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!storeValuesEqual(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Uint8List && b is Uint8List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
  return a == b;
}

int _typeRank(Object? value) => switch (value) {
  null => 0,
  bool() => 1,
  num() => 2,
  Timestamp() || DateTime() => 3,
  String() => 4,
  Uint8List() => 5,
  DocumentReference() => 6,
  List() => 8,
  Map() => 9,
  _ => 10,
};

/// Orders values the way Firestore orders mixed types.
int compareStoreValues(Object? a, Object? b) {
  final rank = _typeRank(a).compareTo(_typeRank(b));
  if (rank != 0) return rank;
  return switch ((a, b)) {
    (bool x, bool y) => x == y ? 0 : (x ? 1 : -1),
    (num x, num y) => x.compareTo(y),
    (Timestamp x, Timestamp y) => x.compareTo(y),
    (DateTime x, DateTime y) => x.compareTo(y),
    (Timestamp x, DateTime y) => x.compareTo(Timestamp.fromDate(y)),
    (DateTime x, Timestamp y) => Timestamp.fromDate(x).compareTo(y),
    (String x, String y) => x.compareTo(y),
    (DocumentReference x, DocumentReference y) => x.path.compareTo(y.path),
    (List x, List y) => _compareLists(x, y),
    _ => 0,
  };
}

int _compareLists(List a, List b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    final c = compareStoreValues(a[i], b[i]);
    if (c != 0) return c;
  }
  return a.length.compareTo(b.length);
}

/// Reads a dotted field path from document data. Returns [_missing] when
/// any segment is absent.
Object? readField(Map<String, dynamic> data, List<String> segments) {
  Object? current = data;
  for (final segment in segments) {
    if (current is Map && current.containsKey(segment)) {
      current = current[segment];
    } else {
      return missingField;
    }
  }
  return current;
}

/// Marks a field that does not exist, as opposed to one holding null.
const Object missingField = _Missing();

class _Missing {
  const _Missing();
}

Map<String, dynamic> _deepCopy(Map data) => {
  for (final entry in data.entries) '${entry.key}': _copyValue(entry.value),
};

Object? _copyValue(Object? value) => switch (value) {
  Map() => _deepCopy(value),
  List() => value.map(_copyValue).toList(),
  _ => value,
};

void _writeField(
  Map<String, dynamic> data,
  List<String> segments,
  Object? value,
) {
  var current = data;
  for (final segment in segments.take(segments.length - 1)) {
    final next = current[segment];
    if (next is Map<String, dynamic>) {
      current = next;
    } else {
      final created = <String, dynamic>{};
      current[segment] = created;
      current = created;
    }
  }
  current[segments.last] = value;
}

void _removeField(Map<String, dynamic> data, List<String> segments) {
  var current = data;
  for (final segment in segments.take(segments.length - 1)) {
    final next = current[segment];
    if (next is! Map<String, dynamic>) return;
    current = next;
  }
  current.remove(segments.last);
}

/// A field-level instruction pulled out of write data.
class FieldTransform {
  FieldTransform(this.segments, this.value);
  final List<String> segments;
  final FieldValue value;
}

/// Splits write data into plain values and [FieldValue] instructions.
({Map<String, dynamic> plain, List<FieldTransform> transforms}) splitTransforms(
  Map<String, Object?> data, {
  List<String> prefix = const [],
}) {
  final plain = <String, dynamic>{};
  final transforms = <FieldTransform>[];
  for (final entry in data.entries) {
    final segments = [...prefix, entry.key];
    final value = entry.value;
    if (value is FieldValue) {
      transforms.add(FieldTransform(segments, value));
    } else if (value is Map) {
      final nested = splitTransforms(
        value.cast<String, Object?>(),
        prefix: segments,
      );
      transforms.addAll(nested.transforms);
      // Keep an emptied map only when it had no instructions; a map that
      // held only instructions must not overwrite the stored map.
      if (nested.plain.isNotEmpty || value.isEmpty) {
        plain[entry.key] = nested.plain;
      }
    } else {
      plain[entry.key] = _copyValue(value);
    }
  }
  return (plain: plain, transforms: transforms);
}

/// Leaf field paths of [data]: what a merge set overwrites.
List<List<String>> leafPaths(Map data, [List<String> prefix = const []]) => [
  for (final entry in data.entries)
    if (entry.value is Map && (entry.value as Map).isNotEmpty)
      ...leafPaths(entry.value as Map, [...prefix, '${entry.key}'])
    else
      [...prefix, '${entry.key}'],
];

void _applyTransforms(
  Map<String, dynamic> data,
  List<FieldTransform> transforms,
  Timestamp now,
) {
  for (final transform in transforms) {
    final current = readField(data, transform.segments);
    final operand = transform.value.operand;
    switch (transform.value.kind) {
      case FieldValueKind.serverTimestamp:
        _writeField(data, transform.segments, now);
      case FieldValueKind.increment:
        final base = current is num ? current : 0;
        final by = operand! as num;
        _writeField(
          data,
          transform.segments,
          base is int && by is int ? base + by : base.toDouble() + by,
        );
      case FieldValueKind.arrayUnion:
        final list = current is List ? [...current] : <Object?>[];
        for (final item in operand! as List) {
          if (!list.any((e) => storeValuesEqual(e, item))) list.add(item);
        }
        _writeField(data, transform.segments, list);
      case FieldValueKind.arrayRemove:
        final list = current is List ? [...current] : <Object?>[];
        list.removeWhere(
          (e) => (operand! as List).any((item) => storeValuesEqual(e, item)),
        );
        _writeField(data, transform.segments, list);
      case FieldValueKind.delete:
        _removeField(data, transform.segments);
    }
  }
}

/// Applies [mutation] to a local copy of a document, as the server would.
/// Returns null when the document is deleted or, for an update, missing.
Map<String, dynamic>? applyMutation(
  Map<String, dynamic>? current,
  Mutation mutation,
  Timestamp now,
) {
  switch (mutation.type) {
    case MutationType.delete:
      return null;
    case MutationType.set:
      final split = splitTransforms(mutation.data);
      final next = split.plain;
      _applyTransforms(next, split.transforms, now);
      return next;
    case MutationType.merge:
      final split = splitTransforms(mutation.data);
      final next = current == null ? <String, dynamic>{} : _deepCopy(current);
      for (final path in leafPaths(split.plain)) {
        _writeField(next, path, _copyValue(readField(split.plain, path)));
      }
      _applyTransforms(next, split.transforms, now);
      return next;
    case MutationType.update:
      if (current == null) return null;
      final next = _deepCopy(current);
      final transforms = <FieldTransform>[];
      for (final entry in mutation.data.entries) {
        final segments = splitFieldPath(entry.key);
        final value = entry.value;
        if (value is FieldValue) {
          transforms.add(FieldTransform(segments, value));
        } else if (value is Map) {
          final split = splitTransforms(
            value.cast<String, Object?>(),
            prefix: segments,
          );
          _writeField(next, segments, split.plain);
          transforms.addAll(split.transforms);
        } else {
          _writeField(next, segments, _copyValue(value));
        }
      }
      _applyTransforms(next, transforms, now);
      return next;
  }
}

/// Builds the REST `Write` for [mutation].
Map<String, Object?> encodeWrite(RestCodec codec, Mutation mutation) {
  final name = codec.documentName(mutation.path);
  if (mutation.type == MutationType.delete) return {'delete': name};

  final fields = <String, dynamic>{};
  final mask = <List<String>>[];
  final transforms = <FieldTransform>[];

  switch (mutation.type) {
    case MutationType.set:
      final split = splitTransforms(mutation.data);
      if (split.transforms.any((t) => t.value.kind == FieldValueKind.delete)) {
        throw ArgumentError('FieldValue.delete needs merge or update.');
      }
      fields.addAll(split.plain);
      transforms.addAll(split.transforms);
    case MutationType.merge:
      final split = splitTransforms(mutation.data);
      fields.addAll(split.plain);
      mask.addAll(leafPaths(split.plain));
      for (final t in split.transforms) {
        if (t.value.kind == FieldValueKind.delete) {
          mask.add(t.segments);
        } else {
          transforms.add(t);
        }
      }
    case MutationType.update:
      for (final entry in mutation.data.entries) {
        final segments = splitFieldPath(entry.key);
        final value = entry.value;
        if (value is FieldValue) {
          if (value.kind == FieldValueKind.delete) {
            mask.add(segments);
          } else {
            transforms.add(FieldTransform(segments, value));
          }
        } else if (value is Map) {
          final split = splitTransforms(
            value.cast<String, Object?>(),
            prefix: segments,
          );
          _writeField(fields, segments, split.plain);
          mask.add(segments);
          transforms.addAll(split.transforms);
        } else {
          _writeField(fields, segments, value);
          mask.add(segments);
        }
      }
    case MutationType.delete:
      break;
  }

  return {
    'update': {'name': name, 'fields': codec.encodeFields(fields)},
    if (mutation.type != MutationType.set)
      'updateMask': {'fieldPaths': mask.map(encodeFieldPath).toList()},
    if (transforms.isNotEmpty)
      'updateTransforms': [
        for (final t in transforms) _encodeTransform(codec, t),
      ],
    if (mutation.type == MutationType.update)
      'currentDocument': {'exists': true},
  };
}

Map<String, Object?> _encodeTransform(RestCodec codec, FieldTransform t) {
  final path = encodeFieldPath(t.segments);
  final operand = t.value.operand;
  return switch (t.value.kind) {
    FieldValueKind.serverTimestamp => {
      'fieldPath': path,
      'setToServerValue': 'REQUEST_TIME',
    },
    FieldValueKind.increment => {
      'fieldPath': path,
      'increment': codec.encodeValue(operand),
    },
    FieldValueKind.arrayUnion => {
      'fieldPath': path,
      'appendMissingElements': {
        'values': [for (final v in operand! as List) codec.encodeValue(v)],
      },
    },
    FieldValueKind.arrayRemove => {
      'fieldPath': path,
      'removeAllFromArray': {
        'values': [for (final v in operand! as List) codec.encodeValue(v)],
      },
    },
    FieldValueKind.delete => throw StateError('Deletes are masks'),
  };
}

// ---- outbox serialisation -------------------------------------------------

/// Encodes a mutation for durable storage, keeping [FieldValue]s.
String encodeMutation(RestCodec codec, Mutation mutation) => jsonEncode({
  'path': mutation.path,
  'type': mutation.type.name,
  'data': _encodeStored(codec, mutation.data),
});

Object? _encodeStored(RestCodec codec, Object? value) => switch (value) {
  FieldValue() => {
    r'$fieldValue': value.kind.name,
    if (value.operand is num) 'by': codec.encodeValue(value.operand),
    if (value.operand is List)
      'values': [for (final v in value.operand! as List) codec.encodeValue(v)],
  },
  Map() => {
    r'$map': {
      for (final e in value.entries) '${e.key}': _encodeStored(codec, e.value),
    },
  },
  _ => codec.encodeValue(value),
};

Mutation decodeMutation(
  RestCodec codec,
  String stored,
  DocumentReference Function(String path) reference,
) {
  final json = jsonDecode(stored) as Map<String, dynamic>;
  final data = _decodeStored(codec, json['data'], reference);
  return Mutation(
    json['path'] as String,
    MutationType.values.byName(json['type'] as String),
    (data as Map).cast<String, Object?>(),
  );
}

Object? _decodeStored(
  RestCodec codec,
  Object? value,
  DocumentReference Function(String path) reference,
) {
  final map = value! as Map<String, dynamic>;
  if (map.containsKey(r'$fieldValue')) {
    final kind = FieldValueKind.values.byName(map[r'$fieldValue'] as String);
    List<Object?> values() => [
      for (final v in map['values'] as List)
        codec.decodeValue(v as Map<String, dynamic>, reference),
    ];
    return switch (kind) {
      FieldValueKind.serverTimestamp => FieldValue.serverTimestamp(),
      FieldValueKind.increment => FieldValue.increment(
        codec.decodeValue(map['by'] as Map<String, dynamic>, reference)! as num,
      ),
      FieldValueKind.arrayUnion => FieldValue.arrayUnion(values()),
      FieldValueKind.arrayRemove => FieldValue.arrayRemove(values()),
      FieldValueKind.delete => FieldValue.delete(),
    };
  }
  if (map.containsKey(r'$map')) {
    return {
      for (final e in (map[r'$map'] as Map<String, dynamic>).entries)
        e.key: _decodeStored(codec, e.value, reference),
    };
  }
  return codec.decodeValue(map, reference);
}

// ---- local query evaluation ----------------------------------------------

/// Whether a document at [path] belongs to the collection the query reads.
bool queryCovers(QuerySpec spec, String path) {
  final segments = path.split('/');
  if (segments.length.isOdd) return false;
  if (spec.collectionGroup) {
    return segments[segments.length - 2] == spec.collectionPath;
  }
  return segments.sublist(0, segments.length - 1).join('/') ==
      spec.collectionPath;
}

/// Runs [spec] over locally known documents, as the server would.
List<MapEntry<String, Map<String, dynamic>>> evaluateQuery(
  QuerySpec spec,
  Iterable<MapEntry<String, Map<String, dynamic>>> documents,
) {
  Object? valueOf(MapEntry<String, Map<String, dynamic>> doc, String field) =>
      field == FieldPath.documentId
      ? doc.key.split('/').last
      : readField(doc.value, splitFieldPath(field));

  Object? idOf(Object? value) => value is DocumentReference ? value.id : value;

  final matches = documents.where((doc) {
    if (!queryCovers(spec, doc.key)) return false;
    for (final filter in spec.filters) {
      final value = valueOf(doc, filter.field);
      if (identical(value, missingField)) return false;
      final isId = filter.field == FieldPath.documentId;
      final ok = switch (filter.op) {
        FilterOperator.isEqualTo => storeValuesEqual(
          value,
          isId ? idOf(filter.value) : filter.value,
        ),
        FilterOperator.arrayContains =>
          value is List && value.any((e) => storeValuesEqual(e, filter.value)),
        FilterOperator.whereIn => (filter.value! as List).any(
          (candidate) =>
              storeValuesEqual(value, isId ? idOf(candidate) : candidate),
        ),
      };
      if (!ok) return false;
    }
    // Firestore leaves out documents missing an ordered field.
    return spec.orders.every(
      (order) => !identical(valueOf(doc, order.field), missingField),
    );
  }).toList();

  matches.sort((a, b) {
    for (final order in spec.orders) {
      final c = compareStoreValues(
        valueOf(a, order.field),
        valueOf(b, order.field),
      );
      if (c != 0) return order.descending ? -c : c;
    }
    return a.key.compareTo(b.key);
  });
  final limit = spec.limit;
  return limit == null || matches.length <= limit
      ? matches
      : matches.sublist(0, limit);
}
