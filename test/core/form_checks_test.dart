import 'package:clinic_solution/core/utils/csv.dart';
import 'package:clinic_solution/core/utils/form_checks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('phone numbers', () {
    for (final ok in ['9811122233', '+91 98111 22233', '(022) 2345-6789']) {
      expect(isPhoneNumber(ok), isTrue, reason: ok);
    }
    for (final bad in ['', 'abc', '98765', '12', '+91 abc 12345678']) {
      expect(isPhoneNumber(bad), isFalse, reason: bad);
    }
  });

  test('opening hours', () {
    expect(isOpeningHours('09:00', ' 18:00 '), isTrue);
    expect(isOpeningHours('09:00', '25:99'), isFalse);
    expect(isOpeningHours('18:00', '09:00'), isFalse);
    expect(isOpeningHours('9', '18:00'), isFalse);
  });

  test('exported text is read back unchanged', () {
    const row = ['Asha', '', '12, MG Road\nPune', 'said "hi"', ' 30'];
    expect(parseCsv('a,b,c,d,e\n${csvLine(row)}\n').last, row);
  });

  test('plain text, Windows line ends and blank lines', () {
    expect(parseCsv('first,last\r\n\r\nAsha , Rao\r\n'), [
      ['first', 'last'],
      ['Asha', 'Rao'],
    ]);
    expect(parseCsv('  \n'), isEmpty);
  });
}
