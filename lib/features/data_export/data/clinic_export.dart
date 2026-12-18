import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../../core/platform/scoped_clinic_callable.dart';

typedef ClinicExportCommand =
    Future<Map<String, dynamic>> Function(Map<String, Object?> input);

/// Progress while the export runs: records fetched so far and the
/// collection being read.
class ClinicExportProgress {
  const ClinicExportProgress(this.records, this.collection);
  final int records;
  final String collection;
}

/// The finished export: a ZIP file and what it holds.
class ClinicExportResult {
  const ClinicExportResult({
    required this.bytes,
    required this.fileName,
    required this.counts,
  });
  final Uint8List bytes;
  final String fileName;

  /// Records per collection path.
  final Map<String, int> counts;
  int get total => counts.values.fold(0, (a, b) => a + b);
}

/// Downloads every record of the active clinic, page by page, and packs it
/// into one ZIP: a JSON file per collection, a CSV beside each top-level
/// collection for spreadsheets, and a manifest. Everything happens on this
/// device; the server keeps no copy.
class ClinicExporter {
  ClinicExporter(this._command);

  /// Calls the clinicDataExport function for [clinicId].
  factory ClinicExporter.forClinic(String clinicId) {
    ScopedClinicCallable? transport;
    return ClinicExporter((input) {
      transport ??= ScopedClinicCallable(clinicId);
      return transport!.call('clinicDataExport', input);
    });
  }

  final ClinicExportCommand _command;

  /// Stops runaway exports on a broken server reply.
  static const maxPages = 20000;

  Future<ClinicExportResult> run({
    required String clinicId,
    void Function(ClinicExportProgress)? onProgress,
  }) async {
    final start = await _command({'action': 'start'});
    final clinic = Map<String, dynamic>.from(start['clinic'] as Map? ?? {});
    final exportedAt = '${start['exportedAt'] ?? DateTime.now().toUtc()}';
    final queue = Queue<String>.of([
      for (final c in (start['collections'] as List? ?? const [])) '$c',
    ]);
    final archive = Archive();
    final counts = <String, int>{};
    var records = 0, pages = 0;
    const encoder = JsonEncoder.withIndent('  ');
    void add(String name, String text) {
      final bytes = utf8.encode(text);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    while (queue.isNotEmpty) {
      final path = queue.removeFirst();
      final rows = <Map<String, dynamic>>[];
      Object? after;
      do {
        if (++pages > maxPages) throw StateError('Export is too large');
        onProgress?.call(ClinicExportProgress(records, path));
        final page = await _command({
          'action': 'page',
          'collection': path,
          'after': after,
        });
        for (final raw in (page['docs'] as List? ?? const [])) {
          final doc = Map<String, dynamic>.from(raw as Map);
          final id = '${doc['id']}';
          rows.add({
            'id': id,
            ...Map<String, dynamic>.from(doc['data'] as Map? ?? {}),
          });
          for (final sub in (doc['subcollections'] as List? ?? const [])) {
            queue.add('$path/$id/$sub');
          }
        }
        records += (page['docs'] as List? ?? const []).length;
        after = page['next'];
      } while (after != null);
      counts[path] = rows.length;
      add('$path.json', encoder.convert(rows));
      if (!path.contains('/')) add('$path.csv', toCsv(rows));
    }
    final name = _slug('${clinic['name'] ?? clinicId}');
    final day = exportedAt.length >= 10
        ? exportedAt.substring(0, 10)
        : exportedAt;
    add('clinic.json', encoder.convert({'id': clinicId, ...clinic}));
    add(
      'manifest.json',
      encoder.convert({
        'format': 'uvilo-clinic-export',
        'version': 1,
        'clinic_id': clinicId,
        'clinic_name': clinic['name'] ?? '',
        'exported_at': exportedAt,
        'records': counts,
      }),
    );
    add('README.txt', _readme);
    onProgress?.call(ClinicExportProgress(records, ''));
    final zip = ZipEncoder().encodeBytes(archive);
    return ClinicExportResult(
      bytes: Uint8List.fromList(zip),
      fileName: 'uvilo-export-$name-$day',
      counts: counts,
    );
  }

  /// One row per record; nested values are written as JSON text.
  static String toCsv(List<Map<String, dynamic>> rows) {
    final columns = <String>['id'];
    for (final row in rows) {
      for (final key in row.keys) {
        if (!columns.contains(key)) columns.add(key);
      }
    }
    String cell(Object? v) {
      final text = v == null
          ? ''
          : v is String
          ? v
          : v is num || v is bool
          ? '$v'
          : jsonEncode(v);
      // Spreadsheet apps run cells that start with these as formulas.
      final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(text) ? "'$text" : text;
      return '"${safe.replaceAll('"', '""')}"';
    }

    final out = StringBuffer()..writeln(columns.map(cell).join(','));
    for (final row in rows) {
      out.writeln(columns.map((c) => cell(row[c])).join(','));
    }
    return out.toString();
  }

  static String _slug(String value) {
    final slug = value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return slug.isEmpty ? 'clinic' : slug;
  }

  static const _readme = '''Uvilo clinic data export

This file holds every record your clinic keeps in Uvilo, as it was when you
exported it.

- manifest.json: when the export was made and how many records each part has.
- clinic.json: your clinic profile and settings.
- <name>.json: all records of one kind, such as patients.json or
  appointments.json. Each record keeps its id. Dates are in UTC (ISO 8601).
- <name>.csv: the same records for Excel or Google Sheets. Nested details are
  kept as JSON text in their cell.
- Folders such as clinical_artifacts/<id>/versions.json hold records that
  belong to one parent record.

Technical retry receipts and any setting that looks like a password or key are
left out.

This export contains patient health information. Store it safely, share it
only with people who are allowed to see it, and delete copies you no longer
need.
''';
}
