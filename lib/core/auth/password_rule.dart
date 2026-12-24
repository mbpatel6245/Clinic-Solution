import 'common_passwords.dart';

/// The one rule for a new password, everywhere a person chooses one.
///
/// Follows OWASP ASVS 5.0 (V6.2): length counts, any mix of characters is
/// allowed, and passwords that attackers try first are refused. Signing in
/// never checks this, so older shorter passwords keep working.
abstract final class PasswordRule {
  static const minLength = 8;

  static final Set<String> _common = commonPasswordList
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toSet();

  /// Words anyone would guess for this app.
  static const _ownWords = ['uvilo', 'orbyteza', 'clinic', 'password'];

  static bool accepts(String password, {String email = ''}) {
    if (password.length < minLength) return false;
    final value = password.toLowerCase();
    if (_common.contains(value)) return false;
    if (RegExp(r'^(.)\1*$').hasMatch(value)) return false;
    final address = email.trim().toLowerCase();
    if (address.isNotEmpty &&
        (value == address || value == address.split('@').first)) {
      return false;
    }
    // "Uvilo@2026" is an own word with only digits and signs around it.
    final letters = value.replaceAll(RegExp(r'[\d\W_]+'), '');
    return !_ownWords.contains(letters);
  }
}
