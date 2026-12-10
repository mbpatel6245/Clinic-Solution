import 'dart:convert';
import 'dart:typed_data';

import '../store.dart';

/// Converts between app values and Firestore REST `Value` JSON.
///
/// See https://firebase.google.com/docs/firestore/reference/rest/v1/Value
class RestCodec {
  RestCodec({required this.projectId, this.databaseId = '(default)'});

  final String projectId;
  final String databaseId;

  /// `projects/{p}/databases/{d}/documents`
  String get documentsRoot =>
      'projects/$projectId/databases/$databaseId/documents';

  String documentName(String path) => '$documentsRoot/$path';

  /// The app-side path of a REST document name.
  String pathOf(String name) {
    final prefix = '$documentsRoot/';
    if (!name.startsWith(prefix)) {
      throw FormatException('Document from another database: $name');
    }
    return name.substring(prefix.length);
  }

  Map<String, Object?> encodeValue(Object? value) => switch (value) {
    null => {'nullValue': null},
    bool() => {'booleanValue': value},
    int() => {'integerValue': '$value'},
    double() => {'doubleValue': _encodeDouble(value)},
    String() => {'stringValue': value},
    Timestamp() => {'timestampValue': encodeTimestamp(value)},
    DateTime() => {
      'timestampValue': encodeTimestamp(Timestamp.fromDate(value)),
    },
    Uint8List() => {'bytesValue': base64Encode(value)},
    DocumentReference() => {'referenceValue': documentName(value.path)},
    Map() => {
      'mapValue': {'fields': encodeFields(value)},
    },
    Iterable() => {
      'arrayValue': {
        'values': [for (final item in value) encodeValue(item)],
      },
    },
    FieldValue() => throw ArgumentError(
      'FieldValue.${value.kind.name} is only allowed at the top of a write.',
    ),
    _ => throw ArgumentError('Unsupported value type ${value.runtimeType}'),
  };

  Object _encodeDouble(double value) {
    if (value.isNaN) return 'NaN';
    if (value.isInfinite) return value > 0 ? 'Infinity' : '-Infinity';
    return value;
  }

  Map<String, Object?> encodeFields(Map<dynamic, dynamic> data) => {
    for (final entry in data.entries) '${entry.key}': encodeValue(entry.value),
  };

  Object? decodeValue(
    Map<String, dynamic> value,
    DocumentReference Function(String path) reference,
  ) {
    final MapEntry(:key, value: raw) = value.entries.single;
    return switch (key) {
      'nullValue' => null,
      'booleanValue' => raw as bool,
      'integerValue' => int.parse('$raw'),
      'doubleValue' => switch (raw) {
        'NaN' => double.nan,
        'Infinity' => double.infinity,
        '-Infinity' => double.negativeInfinity,
        num() => raw.toDouble(),
        _ => double.parse('$raw'),
      },
      'timestampValue' => decodeTimestamp(raw as String),
      'stringValue' => raw as String,
      'bytesValue' => base64Decode(raw as String),
      'referenceValue' => reference(pathOf(raw as String)),
      'geoPointValue' => Map<String, dynamic>.from(raw as Map),
      'arrayValue' => [
        for (final item in ((raw as Map)['values'] as List? ?? const []))
          decodeValue(item as Map<String, dynamic>, reference),
      ],
      'mapValue' => decodeFields(
        ((raw as Map)['fields'] as Map<String, dynamic>?) ?? const {},
        reference,
      ),
      _ => throw FormatException('Unknown Firestore value type $key'),
    };
  }

  Map<String, dynamic> decodeFields(
    Map<String, dynamic> fields,
    DocumentReference Function(String path) reference,
  ) => {
    for (final entry in fields.entries)
      entry.key: decodeValue(entry.value as Map<String, dynamic>, reference),
  };

  static String encodeTimestamp(Timestamp value) {
    final date = DateTime.fromMillisecondsSinceEpoch(
      value.seconds * 1000,
      isUtc: true,
    );
    final base = date.toIso8601String().substring(0, 19);
    final nanos = value.nanoseconds.toString().padLeft(9, '0');
    return '$base.${nanos}Z';
  }

  static Timestamp decodeTimestamp(String value) {
    final match = RegExp(
      r'^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})(?:\.(\d{1,9}))?(Z|[+-]\d{2}:\d{2})$',
    ).firstMatch(value);
    if (match == null) throw FormatException('Invalid timestamp $value');
    final whole = DateTime.parse('${match[1]}${match[3]}');
    final fraction = (match[2] ?? '').padRight(9, '0');
    return Timestamp(
      whole.millisecondsSinceEpoch ~/ 1000,
      int.parse(fraction.isEmpty ? '0' : fraction),
    );
  }
}

/// Quotes one field name for a REST field path when it is not a plain
/// identifier, per the Firestore field path grammar.
String quoteFieldSegment(String segment) {
  if (RegExp(r'^[A-Za-z_][A-Za-z_0-9]*$').hasMatch(segment)) return segment;
  final escaped = segment.replaceAll(r'\', r'\\').replaceAll('`', r'\`');
  return '`$escaped`';
}

String encodeFieldPath(List<String> segments) =>
    segments.map(quoteFieldSegment).join('.');

/// Splits an app field path such as `roles.clinic-1` into its segments.
List<String> splitFieldPath(String path) {
  if (path == FieldPath.documentId) return const ['__name__'];
  final segments = path.split('.');
  if (segments.any((s) => s.isEmpty)) {
    throw ArgumentError.value(path, 'path', 'Invalid field path');
  }
  return segments;
}
