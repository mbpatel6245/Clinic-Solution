import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/auth/clinic_auth.dart';
import '../../l10n/ui_text.dart';

/// Remembers that this person agreed to send clinical text or reports to
/// Google's Vertex AI. App Review guideline 5.1.2(i) asks apps to say
/// clearly when personal data goes to a third-party AI and to get explicit
/// permission first; the clinic's own "AI assistance" switch is not the
/// clinician's permission.
abstract class AiSharingConsent {
  static AiSharingConsent instance = _PreferencesConsent();

  Future<bool> granted();
  Future<void> grant();

  /// For tests.
  factory AiSharingConsent.memory({bool granted = false}) =>
      _MemoryConsent(value: granted);
}

class _MemoryConsent implements AiSharingConsent {
  _MemoryConsent({this.value = false});
  bool value;
  @override
  Future<bool> granted() async => value;
  @override
  Future<void> grant() async => value = true;
}

class _PreferencesConsent implements AiSharingConsent {
  String get _key =>
      'ai_sharing_consent_v1_${ClinicAuth.instance.currentUser?.uid ?? ''}';
  @override
  Future<bool> granted() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_key) ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> grant() async {
    try {
      await (await SharedPreferences.getInstance()).setBool(_key, true);
    } catch (_) {}
  }
}

/// Asks once per person before the first AI request. Returns whether the
/// request may go ahead.
Future<bool> ensureAiSharingConsent(BuildContext context) async {
  final consent = AiSharingConsent.instance;
  if (await consent.granted()) return true;
  if (!context.mounted) return false;
  String t(String key) => context.tr('aiAssist', key);
  final yes = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(t('shareTitle')),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(child: Text(t('shareBody'))),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(t('shareDecline')),
        ),
        FilledButton(
          key: const ValueKey('ai-share-allow'),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(t('shareAllow')),
        ),
      ],
    ),
  );
  if (yes != true) return false;
  await consent.grant();
  return true;
}
