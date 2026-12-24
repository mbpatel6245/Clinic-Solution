import 'package:flutter/material.dart';

import '../../core/design/app_theme.dart';
import '../../core/design/clinic_brand.dart';

/// The logo with one line on what the app is doing. The same picture covers
/// the app from the tap on "Log out" until the sign-in page is ready.
class StartingScreen extends StatelessWidget {
  const StartingScreen({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ClinicLogo(size: 72),
          const SizedBox(height: AppSpacing.lg),
          const CircularProgressIndicator(),
          const SizedBox(height: AppSpacing.md),
          Semantics(liveRegion: true, child: Text(message)),
        ],
      ),
    ),
  );
}

/// Covers [child] while [signingOut] holds a message. The page below keeps
/// its state, so it is still there if signing out fails.
class SignOutCover extends StatelessWidget {
  const SignOutCover({
    super.key,
    required this.signingOut,
    required this.child,
  });

  final ValueNotifier<String?> signingOut;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: signingOut,
    child: child,
    builder: (context, message, child) => Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: message != null,
          child: ExcludeSemantics(excluding: message != null, child: child),
        ),
        if (message != null) StartingScreen(message: message),
      ],
    ),
  );
}
