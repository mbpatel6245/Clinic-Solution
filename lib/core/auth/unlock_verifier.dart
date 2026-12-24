import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/helpers.dart';
import 'package:flutter/foundation.dart';

/// Lets a locked screen open without internet, for the person who signed in
/// since the app started.
///
/// Holds a salted hash of their password in memory only. It is gone once the
/// app closes, and five wrong tries discard it.
class UnlockVerifier {
  static final UnlockVerifier instance = UnlockVerifier();

  static const _maxTries = 5;
  String? _uid;
  List<int>? _salt, _hash;
  int _tries = 0;

  Future<void> remember(String uid, String password) async {
    forget();
    final random = Random.secure();
    final salt = [for (var i = 0; i < 16; i++) random.nextInt(256)];
    final hash = await compute(_derive, (password, salt));
    _uid = uid;
    _salt = salt;
    _hash = hash;
  }

  bool canCheck(String uid) => _uid == uid && _hash != null;

  Future<bool> matches(String uid, String password) async {
    final salt = _salt, expected = _hash;
    if (!canCheck(uid) || salt == null || expected == null) return false;
    if (++_tries > _maxTries) {
      forget();
      return false;
    }
    final given = await compute(_derive, (password, salt));
    if (!constantTimeBytesEquality.equals(given, expected)) return false;
    _tries = 0;
    return true;
  }

  void forget() {
    _uid = null;
    _salt = null;
    _hash = null;
    _tries = 0;
  }
}

Future<List<int>> _derive((String, List<int>) input) async {
  final key = await Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 100000,
    bits: 256,
  ).deriveKey(secretKey: SecretKey(utf8.encode(input.$1)), nonce: input.$2);
  return key.extractBytes();
}
