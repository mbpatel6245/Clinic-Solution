import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:clinic_solution/features/data_export/data/clinic_export.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'exports every collection, nested records and pages into one ZIP',
    () async {
      final calls = <Map<String, Object?>>[];
      final exporter = ClinicExporter((input) async {
        calls.add(input);
        if (input['action'] == 'start') {
          return {
            'clinic': {'name': 'Maruti Clinic'},
            'collections': ['patients', 'clinical_artifacts'],
            'exportedAt': '2026-12-18T10:00:00.000Z',
          };
        }
        return switch ((input['collection'], input['after'])) {
          ('patients', null) => {
            'docs': [
              {
                'id': 'p1',
                'data': {'first_name': 'Asha'},
                'subcollections': [],
              },
            ],
            'next': 'p1',
          },
          ('patients', 'p1') => {
            'docs': [
              {
                'id': 'p2',
                'data': {
                  'first_name': '=HYPERLINK("x")',
                  'tags': ['a'],
                },
                'subcollections': [],
              },
            ],
            'next': null,
          },
          ('clinical_artifacts', _) => {
            'docs': [
              {
                'id': 'a1',
                'data': {'kind': 'lab'},
                'subcollections': ['versions'],
              },
            ],
            'next': null,
          },
          ('clinical_artifacts/a1/versions', _) => {
            'docs': [
              {
                'id': '1',
                'data': {'version': 1},
                'subcollections': [],
              },
            ],
            'next': null,
          },
          _ => throw StateError('unexpected $input'),
        };
      });
      final result = await exporter.run(clinicId: 'c1');
      expect(result.fileName, 'uvilo-export-maruti-clinic-2026-12-18');
      expect(result.counts, {
        'patients': 2,
        'clinical_artifacts': 1,
        'clinical_artifacts/a1/versions': 1,
      });
      final zip = ZipDecoder().decodeBytes(result.bytes);
      String file(String name) =>
          utf8.decode(zip.findFile(name)!.content as List<int>);
      expect(jsonDecode(file('patients.json')), hasLength(2));
      expect(jsonDecode(file('clinical_artifacts/a1/versions.json')), [
        {'id': '1', 'version': 1},
      ]);
      expect(zip.findFile('clinical_artifacts/a1/versions.csv'), isNull);
      final csv = file('patients.csv');
      expect(csv.split('\n').first, '"id","first_name","tags"');
      // Spreadsheet formulas are neutralised.
      expect(csv, contains('"\'=HYPERLINK(""x"")"'));
      expect(jsonDecode(file('manifest.json'))['records']['patients'], 2);
      expect(file('README.txt'), contains('patient health information'));
      expect(calls.where((c) => c['action'] == 'page'), hasLength(4));
    },
  );
}
