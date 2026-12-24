import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/platform/scoped_clinic_callable.dart';
import '../../../core/utils/locale_provider.dart';
import '../../../l10n/app_languages.dart';
import '../../../ui/widgets/app_design.dart';
import '../../../ui/widgets/app_notifications_control.dart';
import '../../../l10n/ui_text.dart';
import 'email_action_screen.dart';
import 'privacy_screen.dart';
import '../../../core/platform/account_email_requests.dart';
import '../../../services/auth_services.dart';

typedef AccountSecurityCall =
    Future<Map<String, dynamic>> Function(Map<String, Object?> input);

Future<Map<String, dynamic>> _defaultCall(Map<String, Object?> input) async {
  final transport = ScopedClinicCallable('');
  try {
    return await transport.call('accountSecurityCommand', input);
  } finally {
    transport.close();
  }
}

/// Password, email verification and "sign out on all devices" for the
/// signed-in person. Both sensitive actions ask for the current password
/// first, so an unlocked device left open cannot change them.
class AccountSecurityScreen extends StatefulWidget {
  const AccountSecurityScreen({
    super.key,
    this.auth,
    this.call,
    this.onSignedOut,
    this.emails,
    this.extraSide = const [],
  });

  /// Extra cards for the side column, such as a staff member's access
  /// requests (Figma 65).
  final List<Widget> extraSide;
  final ClinicAuth? auth;
  final AccountSecurityCall? call;

  /// Who sends the verification email; defaults to Uvilo's server.
  final AccountEmailRequests? emails;

  /// Clears local data after every session was ended. Defaults to signing
  /// out here and opening the sign-in page.
  final Future<void> Function(BuildContext context)? onSignedOut;

  @override
  State<AccountSecurityScreen> createState() => _AccountSecurityScreenState();
}

bool _strong(String v) =>
    v.length >= 8 &&
    RegExp(r'[A-Za-z]').hasMatch(v) &&
    RegExp(r'\d').hasMatch(v);

class _AccountSecurityScreenState extends State<AccountSecurityScreen> {
  late final ClinicAuth _auth = widget.auth ?? ClinicAuth.instance;
  late final AccountSecurityCall _call = widget.call ?? _defaultCall;
  final _current = TextEditingController(),
      _next = TextEditingController(),
      _confirm = TextEditingController();
  bool _busy = false;
  String _message = '';

  String _t(String key) => accountText(context, key);

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  /// Signs in again with the current password so the next action counts as
  /// a recent sign-in. Returns false and explains when the password is wrong.
  Future<bool> _confirmIdentity(String password) async {
    final email = _auth.currentUser?.email ?? '';
    try {
      await _auth.signInWithEmailAndPassword(email: email, password: password);
      return true;
    } catch (_) {
      if (mounted) setState(() => _message = _t('securityWrongPassword'));
      return false;
    }
  }

  Future<void> _changePassword() async {
    final next = _next.text;
    if (!_strong(next)) {
      return setState(() => _message = _t('passwordRule'));
    }
    if (next != _confirm.text) {
      return setState(() => _message = _t('passwordsDiffer'));
    }
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      if (!await _confirmIdentity(_current.text)) return;
      await _auth.currentUser!.updatePassword(next);
      _current.clear();
      _next.clear();
      _confirm.clear();
      if (mounted) setState(() => _message = _t('passwordChanged'));
    } catch (_) {
      if (mounted) setState(() => _message = _t('tryAgain'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyEmail() async {
    setState(() => _busy = true);
    try {
      await AuthService(
        auth: _auth,
        emails: widget.emails,
      ).sendEmailVerification(
        locale: Localizations.localeOf(context).languageCode,
      );
      if (mounted) setState(() => _message = _t('securityVerificationSent'));
    } catch (_) {
      if (mounted) setState(() => _message = _t('tryAgain'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOutEverywhere() async {
    final secret = await showDialog<String>(
      context: context,
      builder: (_) => _PasswordConfirmDialog(
        text: _t,
        title: 'securitySignOutAll',
        body: 'securitySignOutAllBody',
        confirm: 'securitySignOutAllConfirm',
      ),
    );
    if (secret == null || !mounted) return;
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      if (!await _confirmIdentity(secret)) return;
      await _call({'action': 'signOutEverywhere'});
      if (!mounted) return;
      final done = widget.onSignedOut;
      if (done != null) {
        await done(context);
      } else {
        await _auth.signOut();
        if (mounted) context.go('/login');
      }
    } catch (_) {
      if (mounted) setState(() => _message = _t('tryAgain'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _requestDeletion() async {
    final secret = await showDialog<String>(
      context: context,
      builder: (_) => _PasswordConfirmDialog(
        text: _t,
        title: 'deleteAccount',
        body: 'deleteAccountBody',
        confirm: 'deleteAccountConfirm',
      ),
    );
    if (secret == null || !mounted) return;
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      if (!await _confirmIdentity(secret)) return;
      await _call({'action': 'requestDeletion'});
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(_t('deleteRequestedTitle')),
          content: Text(_t('deleteRequestedBody')),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(_t('done')),
            ),
          ],
        ),
      );
      if (!mounted) return;
      final done = widget.onSignedOut;
      if (done != null) {
        await done(context);
      } else {
        await _auth.signOut();
        if (mounted) context.go('/login');
      }
    } catch (_) {
      if (mounted) setState(() => _message = _t('tryAgain'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  LocaleProvider? _localeProvider(BuildContext context) {
    try {
      return Provider.of<LocaleProvider>(context);
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _auth.currentUser;
    final text = Theme.of(context).textTheme;
    final locale = _localeProvider(context);
    Widget card(String title, List<Widget> children, {Color? color}) =>
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: color ?? AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppHeading(
                level: 2,
                child: Text(
                  title,
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              ...children,
            ],
          ),
        );
    final main = <Widget>[
      if (locale != null)
        card(_t('prefsLanguageTitle'), [
          DropdownButtonFormField<String>(
            initialValue: AppLanguages.normalize(locale.locale.languageCode),
            decoration: InputDecoration(labelText: _t('prefsLanguageTitle')),
            items: [
              for (final language in AppLanguages.all)
                DropdownMenuItem(
                  value: language.code,
                  child: Text(language.nativeName),
                ),
            ],
            onChanged: (code) {
              if (code != null) locale.setLocale(Locale(code));
            },
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(_t('prefsLanguageBody'), style: text.bodySmall),
        ]),
      card(_t('securityEmail'), [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(user?.email ?? '', style: text.bodyMedium),
                  const SizedBox(height: AppSpacing.xs),
                  AppStatusPill(
                    user?.emailVerified == true
                        ? _t('emailVerified')
                        : _t('securityEmailNotVerified'),
                    tone: user?.emailVerified == true
                        ? AppStatusTone.positive
                        : AppStatusTone.warning,
                  ),
                ],
              ),
            ),
            if (user != null && !user.emailVerified)
              OutlinedButton(
                onPressed: _busy ? null : _verifyEmail,
                child: Text(_t('securitySendVerification')),
              ),
          ],
        ),
      ]),
      card(_t('securityPassword'), [
        TextField(
          controller: _current,
          obscureText: true,
          autofillHints: const [AutofillHints.password],
          decoration: InputDecoration(labelText: _t('securityCurrentPassword')),
        ),
        const SizedBox(height: AppSpacing.sm),
        ResponsiveGrid(
          minimumItemWidth: 220,
          children: [
            TextField(
              controller: _next,
              obscureText: true,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(
                labelText: _t('newPassword'),
                helperText: _t('passwordRule'),
              ),
            ),
            TextField(
              controller: _confirm,
              obscureText: true,
              decoration: InputDecoration(labelText: _t('confirmPassword')),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: _busy ? null : _changePassword,
            child: Text(_t('savePassword')),
          ),
        ),
      ]),
      card(_t('securitySessions'), [
        Text(_t('securitySessionsBody'), style: text.bodySmall),
        const SizedBox(height: AppSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _signOutEverywhere,
            icon: const Icon(Icons.devices_other_outlined),
            label: Text(_t('securitySignOutAll')),
          ),
        ),
      ]),
      card(_t('deleteAccount'), [
        Text(_t('deleteAccountIntro'), style: text.bodySmall),
        const SizedBox(height: AppSpacing.sm),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _requestDeletion,
            icon: const Icon(Icons.person_remove_outlined),
            label: Text(_t('deleteAccount')),
          ),
        ),
      ]),
      if (_message.isNotEmpty) Text(_message),
    ];
    final side = <Widget>[
      card(context.tr('push', 'title'), const [AppNotificationsControl()]),
      card(_t('prefsSharedTitle'), [
        Text(_t('prefsSharedBody'), style: text.bodySmall),
      ], color: AppColors.soft),
      card(_t('prefsPoliciesTitle'), const [LegalLinks()]),
      ...widget.extraSide,
    ];
    Widget column(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, w) in children.indexed) ...[
          if (i > 0) const SizedBox(height: AppSpacing.md),
          w,
        ],
      ],
    );
    return Scaffold(
      appBar: AppBar(title: Text(_t('securityTitle'))),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: appPanelPadding(context),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppPageHeading(
                    title: _t('prefsTitle'),
                    introduction: _t('prefsIntro'),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  LayoutBuilder(
                    builder: (context, c) => c.maxWidth < 860
                        ? column([...main, ...side])
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: column(main)),
                              const SizedBox(width: AppSpacing.md),
                              SizedBox(width: 320, child: column(side)),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Owns its password field so the controller lives exactly as long as the
/// dialog, including its closing animation.
class _PasswordConfirmDialog extends StatefulWidget {
  const _PasswordConfirmDialog({
    required this.text,
    required this.title,
    required this.body,
    required this.confirm,
  });
  final String Function(String key) text;
  final String title, body, confirm;
  @override
  State<_PasswordConfirmDialog> createState() => _PasswordConfirmDialogState();
}

class _PasswordConfirmDialogState extends State<_PasswordConfirmDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.text;
    return AlertDialog(
      scrollable: true,
      title: Text(t(widget.title)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(t(widget.body)),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: InputDecoration(
              labelText: t('securityCurrentPassword'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('securityCancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _password.text),
          child: Text(t(widget.confirm)),
        ),
      ],
    );
  }
}
