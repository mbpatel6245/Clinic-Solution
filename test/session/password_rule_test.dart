import 'package:clinic_solution/core/auth/password_rule.dart';
import 'package:clinic_solution/core/auth/unlock_verifier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('length counts and common passwords are refused', () {
    expect(PasswordRule.accepts('Ab1!xyz'), isFalse);
    expect(PasswordRule.accepts('password1'), isFalse);
    expect(PasswordRule.accepts('IloveYou'), isFalse);
    expect(PasswordRule.accepts('zzzzzzzzzz'), isFalse);
    expect(PasswordRule.accepts('Uvilo@2026'), isFalse);
    expect(PasswordRule.accepts('three green mangoes'), isTrue);
    expect(PasswordRule.accepts('मेरा गुप्त शब्द'), isTrue);
  });

  test('the email address is not a password', () {
    const email = 'dr.asha@example.com';
    expect(PasswordRule.accepts('DR.ASHA@example.com', email: email), isFalse);
    expect(PasswordRule.accepts('dr.asha!', email: email), isTrue);
    expect(
      PasswordRule.accepts('drashapatel', email: 'drashapatel@x.in'),
      false,
    );
  });

  test('offline unlock knows one person and stops after five tries', () async {
    final verifier = UnlockVerifier();
    expect(await verifier.matches('u1', 'right one'), isFalse);
    await verifier.remember('u1', 'right one');
    expect(await verifier.matches('u2', 'right one'), isFalse);
    expect(await verifier.matches('u1', 'wrong'), isFalse);
    expect(await verifier.matches('u1', 'right one'), isTrue);
    for (var i = 0; i < 5; i++) {
      expect(await verifier.matches('u1', 'wrong'), isFalse);
    }
    expect(await verifier.matches('u1', 'right one'), isFalse);
    expect(verifier.canCheck('u1'), isFalse);
  });
}
