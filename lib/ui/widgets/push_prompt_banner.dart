import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/design/app_theme.dart';
import '../../core/platform/push_notifications.dart';
import '../../l10n/ui_text.dart';

/// Offers app notifications above the workspace until the person answers.
///
/// Shown only where this device can receive them and has not been asked yet.
/// The system permission prompt still opens only after "Turn on" is tapped.
class PushPromptBanner extends StatefulWidget {
  const PushPromptBanner({super.key, required this.patient, this.push});

  final bool patient;

  /// Test seam; defaults to [PushNotifications.instance].
  final PushControls? push;

  @override
  State<PushPromptBanner> createState() => _PushPromptBannerState();
}

class _PushPromptBannerState extends State<PushPromptBanner> {
  static const _closedKey = 'PUSH_PROMPT_CLOSED';
  PushControls get _push => widget.push ?? PushNotifications.instance;
  bool _show = false, _busy = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    if (await _push.state() != PushState.notAsked) return;
    final prefs = await SharedPreferences.getInstance();
    if (mounted && prefs.getBool(_closedKey) != true) {
      setState(() => _show = true);
    }
  }

  Future<void> _close() async {
    setState(() => _show = false);
    await (await SharedPreferences.getInstance()).setBool(_closedKey, true);
  }

  Future<void> _turnOn() async {
    setState(() => _busy = true);
    var message = 'failed';
    try {
      final next = await _push.enable();
      message = switch (next) {
        PushState.on => 'turnedOn',
        PushState.blocked => 'blockedText',
        _ => '',
      };
      // Dismissing the system prompt is no answer: keep offering.
      if (mounted && next != PushState.notAsked) setState(() => _show = false);
    } catch (error) {
      debugPrint('Could not turn on app notifications: $error');
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (message.isEmpty) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(context.tr('push', message))));
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    return Material(
      key: const Key('push-prompt'),
      color: AppColors.infoSoft,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: Row(
          children: [
            const Icon(
              Icons.notifications_active_outlined,
              color: AppColors.info,
              size: 20,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Text(
                  context.tr(
                    'push',
                    widget.patient ? 'promptPatient' : 'promptStaff',
                  ),
                  style: const TextStyle(color: AppColors.info),
                ),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : _turnOn,
              child: Text(context.tr('push', 'turnOn')),
            ),
            IconButton(
              tooltip: context.tr('announcement', 'close'),
              icon: const Icon(Icons.close, size: 18),
              onPressed: _close,
            ),
          ],
        ),
      ),
    );
  }
}
