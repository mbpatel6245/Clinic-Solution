import 'package:flutter/material.dart';

import '../../core/constants/locale_key.dart';
import '../../core/platform/push_notifications.dart';
import '../../l10n/ui_text.dart';
import '../../services/end_session.dart';
import '../navigation/navigation.dart';

/// Ends the session, opens the sign-in page and says so when some work could
/// not be sent and is still kept on this device.
Future<void> signOutToLogin(BuildContext context) {
  final unsentMessage = context.tr('lock', 'unsent');
  return endSession(
    context,
    onSignedOut: (unsent) {
      router.go('/${Constants.navLogin}');
      if (!unsent) return;
      PushNotifications.instance.messengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(unsentMessage),
          duration: const Duration(seconds: 10),
        ),
      );
    },
  );
}
