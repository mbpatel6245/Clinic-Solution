import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../core/auth/clinic_auth.dart';
import '../core/auth/unlock_verifier.dart';
import '../core/platform/push_notifications.dart';
import 'local/secure_data_viewmodel.dart';
import 'local_clinic_data.dart';
import 'session_controller.dart';

/// Erases the clinic data saved on this device and starts the app again at
/// sign-in. Set by the app's bootstrap where data is saved.
Future<void> Function()? eraseSavedClinicData;

/// Signs out because the person asked to, and erases the clinic data saved
/// on this device once all their work has reached the server.
///
/// [onSignedOut] opens the sign-in page. It is told whether changes are still
/// waiting on this device; those are sent the next time this person signs in.
Future<void> endSession(
  BuildContext context, {
  required void Function(bool unsent) onSignedOut,
}) async {
  final session = context.read<SessionController>();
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
