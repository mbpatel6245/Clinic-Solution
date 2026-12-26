import 'package:flutter/material.dart';
import '../../../core/design/app_theme.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/platform/scoped_clinic_callable.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../l10n/ui_text.dart';
import '../data/video_consult_repository.dart';
import '../data/video_fee_repository.dart';
import 'video_call.dart';

const _open = {'booked', 'pending', 'confirmed'};

String _errorKey(Object e) {
  if (e is ClinicCallableFailure) {
    if (e.message == 'outside-window') return 'outsideWindow';
    if (e.message == 'payment-required') return 'payFirst';
    // The product owner paused video, or this clinic's monthly share is used.
    if (e.message.startsWith('paid-service-')) return 'paused';
    if (e.message == 'video-disabled' || e.message == 'video-not-configured') {
      return 'notSetUp';
    }
    if (e.code == 'permission-denied') return 'notAllowed';
  }
  return 'failed';
}

void _snack(BuildContext context, String key) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text(context.tr('video', key))));

/// Staff: "Make video visit" on a booked visit.
class VideoSetupButton extends StatefulWidget {
  const VideoSetupButton({
    super.key,
    required this.visit,
    required this.clinicId,
    this.repository,
  });
  final AppointmentModel visit;
  final String clinicId;
  final VideoConsultRepository? repository;

  static bool shows(AppointmentModel v) =>
      clinicVideoEnabled && !v.isVideo && _open.contains(v.status);

  @override
  State<VideoSetupButton> createState() => _VideoSetupButtonState();
}

class _VideoSetupButtonState extends State<VideoSetupButton> {
  bool _busy = false;
  Future<void> _run() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('video', 'setupTitle')),
        content: Text(context.tr('video', 'setupBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('video', 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('video', 'makeVideo')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await (widget.repository ??
              VideoConsultRepository.forClinic(widget.clinicId))
          .enable(widget.visit.id);
      if (mounted) _snack(context, 'setupDone');
    } catch (e) {
      if (mounted) _snack(context, _errorKey(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: const ValueKey('video-setup'),
    onPressed: _busy ? null : _run,
    icon: const Icon(Icons.videocam_outlined, size: 18),
    label: Text(context.tr('video', 'makeVideo')),
  );
}

/// "Join video visit" for the visit's doctor or its patient.
class VideoJoinButton extends StatefulWidget {
  const VideoJoinButton({
    super.key,
    required this.visit,
    required this.clinicId,
    this.patient = false,
    this.repository,
    this.feeRepository,
    this.now,
  });
  final AppointmentModel visit;
  final String clinicId;
  final bool patient;
  final VideoConsultRepository? repository;
  final VideoFeeRepository? feeRepository;
  final DateTime? now;

  static bool shows(AppointmentModel v) =>
      clinicVideoEnabled &&
      v.isVideo &&
      v.videoReady &&
      _open.contains(v.status);

  @override
  State<VideoJoinButton> createState() => _VideoJoinButtonState();
}

class _VideoJoinButtonState extends State<VideoJoinButton> {
  bool _busy = false;

  VideoConsultRepository get _repo =>
      widget.repository ?? VideoConsultRepository.forClinic(widget.clinicId);

  Future<void> _join() async {
    if (widget.patient) {
      final consent = await showVideoConsent(context);
      if (consent != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final repo = _repo;
      final join = await repo.join(widget.visit.id, consent: widget.patient);
      if (!mounted) return;
      if (nativeVideoSupported) {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            fullscreenDialog: true,
            builder: (_) => VideoCallScreen(
              authToken: join.authToken,
              userName: join.name,
              isHost: join.isHost,
              onEndForAll: join.isHost ? () => repo.end(widget.visit.id) : null,
            ),
          ),
        );
      } else if (join.meetingUrl != null) {
        await launchUrl(
          Uri.parse(join.meetingUrl!),
          webOnlyWindowName: '_blank',
          mode: LaunchMode.externalApplication,
        );
      } else {
        _snack(context, 'notSetUp');
      }
    } catch (e) {
      if (mounted) _snack(context, _errorKey(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Opens Razorpay's page for the visit fee. The Join button appears once
  /// Razorpay confirms the payment to the server.
  Future<void> _pay() async {
    setState(() => _busy = true);
    try {
      final url =
          await (widget.feeRepository ?? VideoFeeRepository(widget.clinicId))
              .payLink(widget.visit.id);
      if (url != null) {
        await launchUrl(
          Uri.parse(url),
          webOnlyWindowName: '_blank',
          mode: LaunchMode.externalApplication,
        );
      }
    } catch (e) {
      if (mounted) _snack(context, _errorKey(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Asks first: an ended visit cannot be joined by video again.
  Future<void> _end() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('video', 'endTitle')),
        content: Text(context.tr('video', 'endFinalBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('video', 'cancel')),
          ),
          FilledButton(
            key: const ValueKey('video-end-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('video', 'endForAll')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await _repo.end(widget.visit.id);
      if (mounted) _snack(context, 'ended');
    } catch (e) {
      if (mounted) _snack(context, _errorKey(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('video', key);
    final now = widget.now ?? DateTime.now();
    final open = videoJoinOpen(
      widget.visit.scheduledAt,
      widget.visit.durationMinutes,
      now,
    );
    final early = now.isBefore(
      widget.visit.scheduledAt.subtract(videoJoinEarly),
    );
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (widget.patient && widget.visit.videoFeeDue)
          FilledButton.icon(
            key: const ValueKey('video-pay'),
            onPressed: _busy ? null : _pay,
            icon: const Icon(Icons.payments_outlined, size: 18),
            label: Text(
              '${t('payToJoin')} ${rupees(widget.visit.videoFeePaise)}',
            ),
          )
        else
          FilledButton.icon(
            key: const ValueKey('video-join'),
            onPressed: _busy || !open ? null : _join,
            icon: const Icon(Icons.videocam, size: 18),
            label: Text(t('join')),
          ),
        if (early)
          Text(
            t('opensSoon'),
            style: const TextStyle(fontSize: AppFontSize.label),
          ),
        // On web and desktop the call runs on the meeting page, so the doctor
        // closes the room here when the visit is over.
        if (!widget.patient && !nativeVideoSupported)
          TextButton(
            key: const ValueKey('video-end'),
            onPressed: _busy ? null : _end,
            child: Text(t('endForAll')),
          ),
      ],
    );
  }
}

/// The patient's consent, asked before every video visit.
Future<bool?> showVideoConsent(BuildContext context) {
  var agreed = false;
  return showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(context.tr('video', 'consentTitle')),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.tr('video', 'consentBody')),
              const SizedBox(height: 12),
              CheckboxListTile(
                key: const ValueKey('video-consent'),
                contentPadding: EdgeInsets.zero,
                value: agreed,
                onChanged: (v) => setState(() => agreed = v ?? false),
                title: Text(context.tr('video', 'consentCheck')),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('video', 'cancel')),
          ),
          FilledButton(
            key: const ValueKey('video-consent-join'),
            onPressed: agreed ? () => Navigator.pop(context, true) : null,
            child: Text(context.tr('video', 'join')),
          ),
        ],
      ),
    ),
  );
}

/// Small "Video" mark next to a video visit in lists.
class VideoBadge extends StatelessWidget {
  const VideoBadge({super.key});

  @override
  Widget build(BuildContext context) => Row(
    key: const ValueKey('video-badge'),
    mainAxisSize: MainAxisSize.min,
    children: [
      const Icon(Icons.videocam_outlined, size: 14, color: AppColors.info),
      const SizedBox(width: 4),
      Text(
        context.tr('video', 'badge'),
        style: const TextStyle(
          color: AppColors.info,
          fontSize: AppFontSize.caption,
        ),
      ),
    ],
  );
}
