import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Holds the signed-in account's basic profile in memory only.
///
/// Earlier versions wrote the UID, email, name, photo URL and phone number to
/// unencrypted shared preferences. Nothing reads those values back, so they are
/// no longer persisted, and any copies left by older versions are removed.
class SecureDataViewModel extends ChangeNotifier {
  @visibleForTesting
  static const legacyKeys = [
    'UID',
    'EMAIL',
    'DISPLAY_NAME',
    'PHOTO_URL',
    'PHONE_NUMBER',
  ];

  String _email = '';
  String _displayName = '';

  Future<List<String?>> getProfile() async => [_email, _displayName];

  Future<void> saveData(
    String uid,
    String email,
    String displayName,
    String photoURL,
    String phoneNumber,
  ) async {
    _email = email;
    _displayName = displayName;
    await _removeLegacyCopies();
    notifyListeners();
  }

  Future<void> clearData() async {
    _email = '';
    _displayName = '';
    await _removeLegacyCopies();
    notifyListeners();
  }

  Future<void> _removeLegacyCopies() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in legacyKeys) {
      await prefs.remove(key);
    }
  }
}
