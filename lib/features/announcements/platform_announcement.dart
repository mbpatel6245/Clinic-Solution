import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/design/app_theme.dart';
import '../../core/store/store.dart';
import '../../l10n/ui_text.dart';

/// A notice from Uvilo to every clinic, kept in
/// platform_settings/announcement and written by the owner's server action.
@immutable
class PlatformAnnouncement {
  const PlatformAnnouncement({
    required this.id,
    required this.message,
    this.active = true,
    this.important = false,
    this.includePatients = false,
    this.until,
  });

  static PlatformAnnouncement? fromMap(Map<String, dynamic>? m) {
    final message = '${m?['message'] ?? ''}'.trim();
    if (m == null || message.isEmpty) return null;
    final until = m['until'];
    return PlatformAnnouncement(
      id: '${m['id'] ?? ''}',
      message: message,
      active: m['active'] == true,
      important: m['important'] == true,
      includePatients: m['include_patients'] == true,
      until: until is num
          ? DateTime.fromMillisecondsSinceEpoch(until.toInt() * 1000)
          : null,
    );
  }

  static Stream<PlatformAnnouncement?> watch([ClinicStore? store]) {
    try {
      return (store ?? ClinicStore.instance)
          .collection('platform_settings')
          .doc('announcement')
          .snapshots()
          .map((d) => fromMap(d.data()));
    } catch (error) {
      return Stream.error(error);
    }
  }

  final String id, message;
  final bool active, important, includePatients;
  final DateTime? until;

  bool isLive(DateTime now) => active && (until == null || until!.isAfter(now));
}

/// Shows the current notice above the workspace until the person closes it.
class PlatformAnnouncementBanner extends StatefulWidget {
  const PlatformAnnouncementBanner({
    super.key,
    required this.patient,
    this.stream,
  });
  final bool patient;
  final Stream<PlatformAnnouncement?>? stream;
  @override
  State<PlatformAnnouncementBanner> createState() =>
      _PlatformAnnouncementBannerState();
}

class _PlatformAnnouncementBannerState
    extends State<PlatformAnnouncementBanner> {
  static const _key = 'ANNOUNCEMENT_CLOSED';
  late final _stream = widget.stream ?? PlatformAnnouncement.watch();
  String? _closed;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _closed = p.getString(_key) ?? '');
    });
  }

  Future<void> _close(String id) async {
    setState(() => _closed = id);
    await (await SharedPreferences.getInstance()).setString(_key, id);
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<PlatformAnnouncement?>(
    stream: _stream,
    builder: (context, snap) {
      final a = snap.data;
      if (a == null ||
          _closed == null ||
          _closed == a.id ||
          !a.isLive(DateTime.now()) ||
          (widget.patient && !a.includePatients)) {
        return const SizedBox.shrink();
      }
      final color = a.important ? AppColors.warning : AppColors.info;
      return Material(
        key: const Key('platform-announcement'),
        color: a.important ? AppColors.warningSoft : AppColors.infoSoft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            children: [
              Icon(
                a.important
                    ? Icons.warning_amber_outlined
                    : Icons.campaign_outlined,
                color: color,
                size: 20,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  child: Text(a.message, style: TextStyle(color: color)),
                ),
              ),
              IconButton(
                tooltip: context.tr('announcement', 'close'),
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => _close(a.id),
              ),
            ],
          ),
        ),
      );
    },
  );
}
