import 'package:clinic_solution/core/text/doctor_title.dart';
import 'package:clinic_solution/data/datasources/user_model.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('adds Dr. once, however the name was typed', () {
    const cases = {
      'Asha Mehta': 'Dr. Asha Mehta',
      'Dr. Asha Mehta': 'Dr. Asha Mehta',
      'Dr Asha Mehta': 'Dr. Asha Mehta',
      'dr.asha': 'Dr. asha',
      'DR. MEHTA': 'Dr. MEHTA',
      'Doctor Mehta': 'Dr. Mehta',
      'Mr. Rakesh Shah': 'Dr. Rakesh Shah',
      'MS Shah': 'Dr. MS Shah',
      'Drashti Shah': 'Dr. Drashti Shah',
      'Prof. Rao': 'Prof. Rao',
      'डॉ. मेहता': 'डॉ. मेहता',
      'ડૉ. મહેતા': 'ડૉ. મહેતા',
      'ડોલી શાહ': 'Dr. ડોલી શાહ',
      'asha@example.com': 'asha@example.com',
      '  ': '',
    };
    for (final MapEntry(key: typed, value: shown) in cases.entries) {
      expect(doctorTitle(typed), shown, reason: typed);
      expect(doctorTitle(shown), shown, reason: 'twice: $typed');
    }
  });

  test('greets a doctor by name, not as "Dr."', () {
    expect(greetingName('Dr. Asha Mehta'), 'Dr. Asha');
    expect(greetingName('Priya Nair'), 'Priya');
    expect(greetingName('Dr'), 'Dr');
  });

  test('titles team members who are doctors only', () {
    UserModel user(String role) => UserModel(
      id: 'u',
      name: 'Asha Mehta',
      email: 'a@example.com',
      phone: '',
      role: role,
      createdAt: Timestamp.now(),
    );
    expect(user('doctor').shownName, 'Dr. Asha Mehta');
    expect(user('receptionist').shownName, 'Asha Mehta');
    expect(user('').shownName, 'Asha Mehta');
  });
}
