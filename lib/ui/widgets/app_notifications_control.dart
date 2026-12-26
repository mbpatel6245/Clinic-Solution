import 'package:flutter/material.dart';

import '../../core/design/app_theme.dart';
import '../../core/platform/push_notifications.dart';
import '../../l10n/ui_text.dart';
import 'app_design.dart';

/// "App notifications" on this device: appointment reminders as phone or
/// browser notifications. The system permission prompt only appears after
/// the person taps "Turn on", never on its own (Apple and Google guidance).
class AppNotificationsControl extends StatefulWidget {
  const AppNotificationsControl({super.key, this.push});

  /// Test seam; defaults to [PushNotifications.instance].
  final PushControls? push;

  @override
  State<AppNotificationsControl> createState() =>
      _AppNotificationsControlState();
}

class _AppNotificationsControlState extends State<AppNotificationsControl> {
  PushControls get _push => widget.push ?? PushNotifications.instance;
  PushState? _state;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _push.state().then((s) {
      if (mounted) setState(() => _state = s);
    });
  }

  String _t(String key) => context.tr('push', key);

  Future<void> _run(Future<PushState> Function() action) async {
    setState(() => _busy = true);
    try {
      final next = await action();
      if (!mounted) return;
      setState(() => _state = next);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            _t(switch (next) {
              PushState.on => 'turnedOn',
              PushState.blocked => 'blockedText',
              _ => 'turnedOff',
            }),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(_t('failed'))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendTest() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger
      ?..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(_t('testSoon'))));
    try {
      await _push.sendTest();
    } catch (_) {
      if (mounted) {
        // Not behind "on its way", which is no longer true.
        messenger
          ?..clearSnackBars()
          ..showSnackBar(SnackBar(content: Text(_t('testFailed'))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final state = _state;
    if (state == null) return const SizedBox(height: AppSpacing.lg);
    if (state == PushState.unsupported) {
      return Text(_t('unsupported'), style: text.bodySmall);
    }
    final on = state == PushState.on;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_t('body'), style: text.bodyMedium),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppStatusPill(
              _t(switch (state) {
                PushState.on => 'statusOn',
                PushState.blocked => 'statusBlocked',
                _ => 'statusOff',
              }),
              tone: on
                  ? AppStatusTone.positive
                  : state == PushState.blocked
                  ? AppStatusTone.warning
                  : AppStatusTone.neutral,
            ),
            if (state == PushState.blocked)
              Text(_t('blockedText'), style: text.bodySmall)
            else if (on) ...[
              OutlinedButton(
                key: const ValueKey('push-turn-off'),
                onPressed: _busy ? null : () => _run(_push.disable),
                child: Text(_t('turnOff')),
              ),
              TextButton(
                key: const ValueKey('push-send-test'),
                onPressed: _busy ? null : _sendTest,
                child: Text(_t('sendTest')),
              ),
            ] else
              FilledButton.icon(
                key: const ValueKey('push-turn-on'),
                onPressed: _busy ? null : () => _run(_push.enable),
                icon: const Icon(Icons.notifications_active_outlined),
                label: Text(_t('turnOn')),
              ),
          ],
        ),
      ],
    );
  }
}
