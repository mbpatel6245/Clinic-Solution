import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/store/store.dart';

/// Decides when the clinic data saved on this device may be erased.
///
/// Erasing also drops changes the server has not received, so it happens only
/// after a sign-out where every account that used this device has sent its
/// work. Otherwise the data stays until that person signs in and out again.
abstract final class LocalClinicData {
  static const _unsentKey = 'LOCAL_DATA_UNSENT';
  static const _eraseKey = 'LOCAL_DATA_ERASE';

  /// Call while [uid] is still signed in. True when all work was sent.
  static Future<bool> prepareSignOut(
    String uid, {
    ClinicStore? store,
    Duration wait = const Duration(seconds: 5),
  }) async {
    var sent = false;
    try {
      await (store ?? ClinicStore.instance).waitForPendingWrites().timeout(
        wait,
      );
      sent = true;
    } catch (_) {
      // Offline, slow or refused: treat the work as not sent.
    }
    await _setUnsent(uid, !sent);
    return sent;
  }

  /// [uid]'s session ended without [prepareSignOut], so nobody checked.
  static Future<void> endedUnchecked(String uid) => _setUnsent(uid, true);

  static Future<void> _setUnsent(String uid, bool unsent) async {
    final preferences = await SharedPreferences.getInstance();
    final waiting = {...?preferences.getStringList(_unsentKey)};
    unsent ? waiting.add(uid) : waiting.remove(uid);
    await preferences.setStringList(_unsentKey, waiting.toList());
  }

  /// False while someone's unsent work must be kept.
  static Future<bool> get safeToErase async {
    final preferences = await SharedPreferences.getInstance();
    return (preferences.getStringList(_unsentKey) ?? const []).isEmpty;
  }

  /// Asks for the data to be erased, now or at the next start. Call only
  /// after [safeToErase], once nobody is signed in.
  static Future<void> requestErase() async =>
      (await SharedPreferences.getInstance()).setBool(_eraseKey, true);

  static Future<bool> get eraseDue async =>
      (await SharedPreferences.getInstance()).getBool(_eraseKey) ?? false;

  /// The data is gone, so nothing waits here any more.
  static Future<void> erased() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_eraseKey);
    await preferences.remove(_unsentKey);
  }

  /// Someone signed in and may be adding new work.
  static Future<void> cancelErase() async =>
      (await SharedPreferences.getInstance()).remove(_eraseKey);
}
