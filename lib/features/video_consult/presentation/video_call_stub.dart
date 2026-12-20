import 'package:flutter/material.dart';

/// Web build: calls open the 100ms meeting page instead.
bool get nativeVideoSupported => false;

class VideoCallScreen extends StatelessWidget {
  const VideoCallScreen({
    super.key,
    required this.authToken,
    required this.userName,
    required this.isHost,
    this.onEndForAll,
  });
  final String authToken, userName;
  final bool isHost;
  final Future<void> Function()? onEndForAll;
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
