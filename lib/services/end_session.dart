import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../core/auth/clinic_auth.dart';
import '../core/auth/unlock_verifier.dart';
import '../core/platform/push_notifications.dart';
import '../l10n/ui_text.dart';
import 'local/secure_data_viewmodel.dart';
import 'local_clinic_data.dart';
import 'session_controller.dart';

/// Erases the clinic data saved on this device and starts the app again at
/// sign-in. Set by the app's bootstrap where data is saved.
Future<void> Function()? eraseSavedClinicData;

/// What to show while a sign-out runs, null otherwise. It covers the app from
/// the first tap, because sending the last changes can take a few seconds.
final signingOut = ValueNotifier<String?>(null);

/// Signs out because the person asked to, and erases the clinic data saved
/// on this device once all their work has reached the server.
///
/// [onSignedOut] opens the sign-in page. It is told whether changes are still
/// waiting on this device; those are sent the next time this person signs in.
Future<void> endSession(
  BuildContext context, {
  required void Function(bool unsent) onSignedOut,
}) async {
  if (signingOut.value != null) return;
  final session = context.read<SessionController>();
  signingOut.value = context.tr('lock', 'signingOut');
  try {
    await _endSession(session, onSignedOut);
  } finally {
    signingOut.value = null;
  }
}

Future<void> _endSession(
  SessionController session,
  void Function(bool unsent) onSignedOut,
) async {
  final uid = ClinicAuth.instance.currentUser?.uid;
  final sent = uid == null || await LocalClinicData.prepareSignOut(uid);
  // Decided before signing out: other tabs of this browser then see the
  // session end and, not knowing why, list this person as unsent.
  final erase = await LocalClinicData.safeToErase;
  await session.clear();
  final profile = SecureDataViewModel();
  try {
    await profile.clearData();
  } finally {
    profile.dispose();
  }
  UnlockVerifier.instance.forget();
  await PushNotifications.instance.unregisterBeforeSignOut();
  await ClinicAuth.instance.signOut();
  final eraseNow = eraseSavedClinicData;
  if (erase && eraseNow != null) await LocalClinicData.requestErase();
  onSignedOut(!sent);
  if (erase) await eraseNow?.call();
}
