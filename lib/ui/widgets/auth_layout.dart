import 'package:flutter/material.dart';
import '../../core/design/app_theme.dart';
import '../../core/design/clinic_brand.dart';
import 'app_design.dart';

const authTeal = AppColors.primary;
const authInk = AppColors.ink;

/// Shared, scrollable authentication layout for phones, tablets and desktops.
class AuthLayout extends StatelessWidget {
  const AuthLayout({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.canvas,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1000;
          return SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: wide ? 48 : 20,
              vertical: wide ? 40 : 20,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 1300 : 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const _Brand(),
                    SizedBox(height: wide ? 40 : 28),
                    if (wide)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Expanded(flex: 6, child: _WelcomePanel()),
                            const SizedBox(width: 80),
                            Expanded(flex: 5, child: child),
                          ],
                        ),
                      )
                    else
                      child,
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const ClinicLogo(size: 29),
      const SizedBox(width: 9),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              ClinicBrand.name,
              style: TextStyle(
                fontSize: AppFontSize.subheading,
                height: 1.1,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.8,
                color: authInk,
              ),
            ),
            const OrbytezaByline(),
          ],
        ),
      ),
    ],
  );
}

/// Figma sign-in welcome panel: a soft card with the brand mark, the
/// welcome message and the privacy note.
class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel();

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: AppColors.navigation,
      borderRadius: BorderRadius.circular(AppRadius.xl),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 300,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppColors.soft, AppColors.softLine],
            ),
          ),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClinicLogo(size: 96),
              SizedBox(height: 12),
              OrbytezaByline(
                fontSize: AppFontSize.bodyLarge,
                prefixKey: 'productOf',
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AppStatusPill(
                'CONNECTED CARE, EVERY DAY',
                tone: AppStatusTone.positive,
              ),
              const SizedBox(height: 20),
              const Text(
                'A familiar place for\nyour next step.',
                style: TextStyle(
                  color: AppColors.ink,
                  fontSize: AppFontSize.display,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'One platform for your clinic team and your patients. '
                'Sign in to the workspace that\u2019s right for you.',
                style: TextStyle(
                  color: AppColors.inkMuted,
                  fontSize: AppFontSize.title,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: const [
                  Icon(
                    Icons.verified_user_outlined,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'Designed for thoughtful handling of health information',
                      style: TextStyle(
                        color: AppColors.primary,
                        fontSize: AppFontSize.caption,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Why signing in or signing up did not work, next to the button.
class AuthError extends StatelessWidget {
  const AuthError(this.message, {super.key});
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: AppColors.dangerSoft,
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: Text(message, style: const TextStyle(color: AppColors.danger)),
  );
}

class AuthTextField extends StatefulWidget {
  const AuthTextField({
    super.key,
    required this.controller,
    required this.labelText,
    this.hintText = '',
    this.prefixIcon,
    this.validator,
    this.keyboardType = TextInputType.text,
    this.isPassword = false,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final String labelText;
  final String hintText;
  final IconData? prefixIcon;
  final String? Function(String?)? validator;
  final TextInputType keyboardType;
  final bool isPassword;

  /// Sends the form when Enter is pressed. Without it, Enter moves on.
  final VoidCallback? onSubmitted;

  @override
  State<AuthTextField> createState() => _AuthTextFieldState();
}

class _AuthTextFieldState extends State<AuthTextField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: widget.controller,
    keyboardType: widget.keyboardType,
    validator: widget.validator,
    obscureText: widget.isPassword && !_visible,
    autocorrect:
        !widget.isPassword && widget.keyboardType != TextInputType.emailAddress,
    enableSuggestions: !widget.isPassword,
    textInputAction: widget.onSubmitted == null
        ? TextInputAction.next
        : TextInputAction.done,
    onFieldSubmitted: widget.onSubmitted == null
        ? null
        : (_) => widget.onSubmitted!(),
    style: const TextStyle(fontSize: AppFontSize.title, color: authInk),
    decoration: InputDecoration(
      labelText: widget.labelText,
      hintText: widget.hintText.isEmpty ? null : widget.hintText,
      prefixIcon: widget.prefixIcon == null ? null : Icon(widget.prefixIcon),
      suffixIcon: widget.isPassword
          ? IconButton(
              tooltip: _visible ? 'Hide password' : 'Show password',
              onPressed: () => setState(() => _visible = !_visible),
              icon: Icon(
                _visible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            )
          : null,
    ),
  );
}

class AuthButton extends StatelessWidget {
  const AuthButton({super.key, required this.text, required this.onPressed});
  final String text;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      ),
      onPressed: onPressed,
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: AppFontSize.title,
        ),
      ),
    ),
  );
}
