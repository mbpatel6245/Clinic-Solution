import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/auth/password_rule.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';

String accountText(BuildContext context, String key) =>
    context.tr('account', key);

/// Handles links from Firebase emails (password reset, email verification and
/// undoing an email change) inside the app, so every state has clear copy in
/// the patient's language instead of Firebase's generic page.
class EmailActionScreen extends StatefulWidget {
  const EmailActionScreen({
    super.key,
    required this.code,
    this.mode = '',
    this.auth,
  });
  final String code;

  /// What the link says it is for. Only words the page when the code itself
  /// can no longer be read, such as a verification link opened twice.
  final String mode;
  final ClinicAuth? auth;
  @override
  State<EmailActionScreen> createState() => _EmailActionScreenState();
}

enum _Stage { checking, invalid, expired, resetForm, done, failed }

class _EmailActionScreenState extends State<EmailActionScreen> {
  late final ClinicAuth _auth = widget.auth ?? ClinicAuth.instance;
  final _password = TextEditingController(), _confirm = TextEditingController();
  _Stage _stage = _Stage.checking;
  EmailActionInfo? _info;
  bool _busy = false;
  String _error = '';

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  _Stage _stageFor(Object error) =>
      error is AuthException && error.code == 'expired-action-code'
      ? _Stage.expired
      : error is AuthException && error.code == 'invalid-action-code'
      ? _Stage.invalid
      : _Stage.failed;

  Future<void> _check() async {
    if (widget.code.isEmpty) {
      setState(() => _stage = _Stage.invalid);
      return;
    }
    try {
      final info = await _auth.checkActionCode(widget.code);
      _info = info;
      if (info.kind == EmailActionKind.resetPassword) {
        setState(() => _stage = _Stage.resetForm);
      } else if (info.kind == EmailActionKind.other) {
        setState(() => _stage = _Stage.invalid);
      } else {
        await _auth.applyActionCode(widget.code);
        if (mounted) setState(() => _stage = _Stage.done);
      }
    } catch (error) {
      if (mounted) setState(() => _stage = _stageFor(error));
    }
  }

  Future<void> _reset() async {
    final value = _password.text;
    if (!PasswordRule.accepts(value)) {
      setState(() => _error = accountText(context, 'passwordRule'));
      return;
    }
    if (value != _confirm.text) {
      setState(() => _error = accountText(context, 'passwordsDiffer'));
      return;
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await _auth.confirmPasswordReset(code: widget.code, newPassword: value);
      if (mounted) setState(() => _stage = _Stage.done);
    } catch (error) {
      if (!mounted) return;
      final stage = _stageFor(error);
      setState(() {
        if (stage == _Stage.failed) {
          _error = accountText(
            context,
            error is AuthException && error.code == 'weak-password'
                ? 'passwordRule'
                : 'tryAgain',
          );
        } else {
          _stage = stage;
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _doneKey => switch (_info?.kind) {
    EmailActionKind.resetPassword => 'passwordChanged',
    EmailActionKind.verifyEmail => 'emailVerified',
    EmailActionKind.recoverEmail => 'emailRestored',
    _ => 'done',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget message(
      IconData icon,
      String title,
      String body, {
      Widget? action,
    }) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 56, color: theme.colorScheme.primary),
        const SizedBox(height: AppSpacing.md),
        AppHeading(
          level: 1,
          child: Text(
            title,
            style: theme.textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(body, textAlign: TextAlign.center),
        const SizedBox(height: AppSpacing.lg),
        action ??
            FilledButton(
              onPressed: () => context.go('/login'),
              child: Text(accountText(context, 'goToSignIn')),
            ),
      ],
    );
    final requestNew = OutlinedButton(
      onPressed: () => context.go('/forgot'),
      child: Text(accountText(context, 'requestNewLink')),
    );
    final body = switch (_stage) {
      _Stage.checking => const AppSpinner(),
      _Stage.invalid ||
      _Stage.expired when widget.mode == 'verifyEmail' => message(
        Icons.mark_email_read_outlined,
        accountText(context, 'verifyLinkUsedTitle'),
        accountText(context, 'verifyLinkUsedBody'),
      ),
      _Stage.invalid => message(
        Icons.link_off,
        accountText(context, 'linkInvalidTitle'),
        accountText(context, 'linkInvalidBody'),
        action: requestNew,
      ),
      _Stage.expired => message(
        Icons.timer_off_outlined,
        accountText(context, 'linkExpiredTitle'),
        accountText(context, 'linkExpiredBody'),
        action: requestNew,
      ),
      _Stage.failed => message(
        Icons.cloud_off_outlined,
        accountText(context, 'linkFailedTitle'),
        accountText(context, 'tryAgain'),
        action: FilledButton(
          onPressed: () {
            setState(() => _stage = _Stage.checking);
            _check();
          },
          child: Text(accountText(context, 'retry')),
        ),
      ),
      _Stage.done => message(
        Icons.verified_outlined,
        accountText(context, _doneKey),
        accountText(context, switch (_info?.kind) {
          EmailActionKind.recoverEmail => 'emailRestoredBody',
          EmailActionKind.verifyEmail => 'emailVerifiedBody',
          _ => 'signInNow',
        }),
      ),
      _Stage.resetForm => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppHeading(
            level: 1,
            child: Text(
              accountText(context, 'chooseNewPassword'),
              style: theme.textTheme.titleLarge,
            ),
          ),
          if ((_info?.email ?? '').isNotEmpty) Text(_info!.email),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _password,
            obscureText: true,
            autofillHints: const [AutofillHints.newPassword],
            decoration: InputDecoration(
              labelText: accountText(context, 'newPassword'),
              helperText: accountText(context, 'passwordRule'),
            ),
          ),
          TextField(
            controller: _confirm,
            obscureText: true,
            decoration: InputDecoration(
              labelText: accountText(context, 'confirmPassword'),
            ),
            onSubmitted: (_) => _reset(),
          ),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                _error,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          const SizedBox(height: AppSpacing.md),
          FilledButton(
            onPressed: _busy ? null : _reset,
            child: Text(accountText(context, 'savePassword')),
          ),
        ],
      ),
    };
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: body,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
