import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/design/app_theme.dart';
import 'package:hmssdk_flutter/hmssdk_flutter.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../l10n/ui_text.dart';

/// Whether this build can run the call inside the app (Android and iOS).
bool get nativeVideoSupported =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// A one-to-one consult inside the app on Android and iOS, on 100ms.
/// The doctor sees the patient large and themself small, and the other
/// way round. Nothing is recorded.
class VideoCallScreen extends StatefulWidget {
  const VideoCallScreen({
    super.key,
    required this.authToken,
    required this.userName,
    required this.isHost,
    this.onEndForAll,
  });
  final String authToken, userName;
  final bool isHost;

  /// Called when the doctor ends the visit for everyone.
  final Future<void> Function()? onEndForAll;

  @override
  State<VideoCallScreen> createState() => _VideoCallScreenState();
}

class _VideoCallScreenState extends State<VideoCallScreen>
    implements HMSUpdateListener {
  final _sdk = HMSSDK();
  HMSVideoTrack? _local, _remote;
  String _remoteName = '';
  bool _micOn = true, _camOn = true, _joined = false, _leaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final granted = await [Permission.camera, Permission.microphone].request();
    if (granted.values.any((s) => !s.isGranted)) {
      if (mounted) setState(() => _error = 'permission');
      return;
    }
    await _sdk.build();
    _sdk.addUpdateListener(listener: this);
    final result = await _sdk.join(
      config: HMSConfig(authToken: widget.authToken, userName: widget.userName),
    );
    if (result is HMSException && mounted) setState(() => _error = 'join');
  }

  Future<void> _leave({bool endForAll = false}) async {
    if (_leaving) return;
    _leaving = true;
    try {
      await _sdk.leave();
      if (endForAll) await widget.onEndForAll?.call();
    } finally {
      _sdk.removeUpdateListener(listener: this);
      _sdk.destroy();
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    if (!_leaving) {
      _sdk.leave();
      _sdk.removeUpdateListener(listener: this);
      _sdk.destroy();
    }
    super.dispose();
  }

  @override
  void onJoin({required HMSRoom room}) {
    if (mounted) setState(() => _joined = true);
  }

  @override
  void onTrackUpdate({
    required HMSTrack track,
    required HMSTrackUpdate trackUpdate,
    required HMSPeer peer,
  }) {
    if (track.kind != HMSTrackKind.kHMSTrackKindVideo ||
        track is! HMSVideoTrack ||
        track.source != 'REGULAR') {
      return;
    }
    final gone = trackUpdate == HMSTrackUpdate.trackRemoved;
    setState(() {
      if (peer.isLocal) {
        _local = gone ? null : track;
      } else {
        _remote = gone ? null : track;
        if (!gone) _remoteName = peer.name;
      }
    });
  }

  @override
  void onPeerUpdate({required HMSPeer peer, required HMSPeerUpdate update}) {
    if (!peer.isLocal && update == HMSPeerUpdate.peerLeft) {
      setState(() => _remote = null);
    }
  }

  @override
  void onHMSError({required HMSException error}) {
    if (error.isTerminal && mounted) setState(() => _error = 'join');
  }

  @override
  void onRemovedFromRoom({
    required HMSPeerRemovedFromPeer hmsPeerRemovedFromPeer,
  }) {
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  void onRoomUpdate({required HMSRoom room, required HMSRoomUpdate update}) {}
  @override
  void onMessage({required HMSMessage message}) {}
  @override
  void onUpdateSpeakers({required List<HMSSpeaker> updateSpeakers}) {}
  @override
  void onReconnecting() {}
  @override
  void onReconnected() {}
  @override
  void onRoleChangeRequest({required HMSRoleChangeRequest roleChangeRequest}) {}
  @override
  void onChangeTrackStateRequest({
    required HMSTrackChangeRequest hmsTrackChangeRequest,
  }) {}
  @override
  void onAudioDeviceChanged({
    HMSAudioDevice? currentAudioDevice,
    List<HMSAudioDevice>? availableAudioDevice,
  }) {}
  @override
  void onSessionStoreAvailable({HMSSessionStore? hmsSessionStore}) {}
  @override
  void onPeerListUpdate({
    required List<HMSPeer> addedPeers,
    required List<HMSPeer> removedPeers,
  }) {}

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('video', key);
    Widget control(
      IconData icon,
      String tip,
      VoidCallback onTap, {
      Color color = Colors.white24,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: IconButton.filled(
        tooltip: tip,
        style: IconButton.styleFrom(backgroundColor: color),
        iconSize: 28,
        onPressed: onTap,
        icon: Icon(icon, color: Colors.white),
      ),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(
                child: _error != null
                    ? Center(
                        child: Text(
                          t(
                            _error == 'permission'
                                ? 'needPermission'
                                : 'joinError',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white),
                        ),
                      )
                    : _remote == null
                    ? Center(
                        child: Text(
                          t(_joined ? 'waitingOther' : 'connecting'),
                          style: const TextStyle(color: Colors.white70),
                        ),
                      )
                    : HMSVideoView(
                        track: _remote!,
                        scaleType: ScaleType.SCALE_ASPECT_FIT,
                      ),
              ),
              if (_remote != null && _remoteName.isNotEmpty)
                Positioned(
                  left: 16,
                  top: 16,
                  child: Text(
                    _remoteName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: AppFontSize.title,
                    ),
                  ),
                ),
              if (_local != null && _camOn)
                Positioned(
                  right: 16,
                  top: 16,
                  width: 110,
                  height: 160,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    child: HMSVideoView(
                      track: _local!,
                      setMirror: true,
                      scaleType: ScaleType.SCALE_ASPECT_FILL,
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 24,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    control(
                      _micOn ? Icons.mic : Icons.mic_off,
                      t('mic'),
                      () async {
                        await _sdk.toggleMicMuteState();
                        setState(() => _micOn = !_micOn);
                      },
                    ),
                    control(
                      _camOn ? Icons.videocam : Icons.videocam_off,
                      t('camera'),
                      () async {
                        await _sdk.toggleCameraMuteState();
                        setState(() => _camOn = !_camOn);
                      },
                    ),
                    control(
                      Icons.cameraswitch,
                      t('switchCamera'),
                      () => _sdk.switchCamera(),
                    ),
                    control(
                      Icons.call_end,
                      t('leave'),
                      () => widget.isHost ? _askEnd() : _leave(),
                      color: AppColors.danger,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _askEnd() async {
    final end = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('video', 'endTitle')),
        content: Text(context.tr('video', 'endBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('video', 'leaveOnly')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('video', 'endForAll')),
          ),
        ],
      ),
    );
    if (end != null) await _leave(endForAll: end);
  }
}
