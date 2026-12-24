import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/design/app_theme.dart';
import '../../../core/design/clinic_brand.dart';
import '../../clinic_settings/presentation/clinic_settings_panels.dart';
import '../../../ui/widgets/app_design.dart';
import '../../../core/platform/scoped_clinic_callable.dart';
import 'email_action_screen.dart';

class ClinicInvitation {
  const ClinicInvitation({
    required this.id,
    required this.clinicId,
    required this.clinicName,
    required this.roles,
    required this.status,
    required this.response,
  });
  factory ClinicInvitation.fromMap(Map<String, dynamic> m) => ClinicInvitation(
    id: '${m['id']}',
    clinicId: '${m['clinicId']}',
    clinicName: '${m['clinicName'] ?? ''}',
    roles: [for (final r in m['roles'] as List? ?? const []) '$r'],
    status: '${m['status'] ?? 'pending'}',
    response: '${m['response'] ?? ''}',
  );
  final String id, clinicId, clinicName, status, response;
  final List<String> roles;
}

typedef InvitationCall =
    Future<Map<String, dynamic>> Function(
      String clinicId,
      Map<String, Object?> input,
    );

Future<Map<String, dynamic>> _defaultCall(
  String clinicId,
  Map<String, Object?> input,
) async {
  final transport = ScopedClinicCallable(clinicId);
  try {
    return await transport.call('invitationCommand', input);
  } finally {
    transport.close();
  }
}

/// Invited staff sign in here to see which clinic invited them, in which
/// role, and accept or decline. Accepting opens the clinic at once.
class InvitationScreen extends StatefulWidget {
  const InvitationScreen({super.key, this.auth, this.call, this.onSignOut});
  final ClinicAuth? auth;
  final InvitationCall? call;

  /// Ends the whole session. Without it, only the sign-in is ended.
  final Future<void> Function(BuildContext context)? onSignOut;
  @override
  State<InvitationScreen> createState() => _InvitationScreenState();
}

class _InvitationScreenState extends State<InvitationScreen> {
  late final ClinicAuth _auth = widget.auth ?? ClinicAuth.instance;
  late final InvitationCall _call = widget.call ?? _defaultCall;
  final _email = TextEditingController(), _password = TextEditingController();
  List<ClinicInvitation>? _items;
  bool _busy = false;
  String _message = '';

  @override
  void initState() {
    super.initState();
    if (_auth.currentUser != null) _load();
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  String _t(String key) => accountText(context, key);

  Future<void> _signIn() async {
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      await _auth.signInWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      );
      await _load();
    } catch (_) {
      if (mounted) setState(() => _message = _t('inviteSignInFailed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final result = await _call('', {'action': 'list'});
      if (!mounted) return;
      setState(
        () => _items = [
          for (final m in result['invitations'] as List? ?? const [])
            ClinicInvitation.fromMap(Map<String, dynamic>.from(m as Map)),
        ],
      );
    } catch (_) {
      if (mounted) setState(() => _message = _t('tryAgain'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _answer(ClinicInvitation invite, bool accept) async {
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      final result = await _call(invite.clinicId, {
        'action': accept ? 'accept' : 'decline',
        'inviteId': invite.id,
      });
      if (!mounted) return;
      if (result['reason'] == 'plan-limit') {
        setState(() => _message = _t('invitePlanFull'));
      }
      await _load();
    } on ClinicCallableFailure catch (error) {
      if (!mounted) return;
      setState(
        () => _message = _t(switch (error.details['reason']) {
          'verify-email' => 'inviteVerifyEmail',
          null => 'tryAgain',
          _ => 'inviteRefused',
        }),
      );
    } catch (_) {
      if (mounted) setState(() => _message = _t('tryAgain'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    final signOut = widget.onSignOut;
    if (signOut != null) return signOut(context);
    await _auth.signOut();
    if (mounted) context.go('/login');
  }

  Widget _invite(ClinicInvitation i) {
    final theme = Theme.of(context);
    final approved = i.status == 'approved';
    // Accepted, but the clinic could not be opened yet: they can try again.
    final waiting = !approved && i.response == 'accepted';
    final state = approved
        ? _t('inviteAccessGranted')
        : waiting
        ? _t('inviteNotOpen')
        : i.response == 'declined'
        ? _t('inviteDeclined')
        : _t('invitePending');
    final tone = approved
        ? AppStatusTone.positive
        : i.response == 'declined'
        ? AppStatusTone.neutral
        : AppStatusTone.info;
    final roles = i.roles
        .map((r) => AppRole.fromValue(r).displayName)
        .join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: SettingsCard(
        title: i.clinicName.isEmpty ? _t('inviteClinic') : i.clinicName,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: AppStatusPill(state, tone: tone),
            ),
            const SizedBox(height: AppSpacing.md),
            AppDetail(label: _t('inviteRole'), value: roles),
            const SizedBox(height: AppSpacing.sm),
            Text(_t('inviteScopeNote'), style: theme.textTheme.bodySmall),
            if (approved) ...[
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  onPressed: () => context.go('/home'),
                  child: Text(_t('inviteOpen')),
                ),
              ),
            ] else if (i.response != 'declined') ...[
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  if (!waiting)
                    OutlinedButton(
                      onPressed: _busy ? null : () => _answer(i, false),
                      child: Text(_t('inviteDecline')),
                    ),
                  FilledButton(
                    onPressed: _busy ? null : () => _answer(i, true),
                    child: Text(_t(waiting ? 'inviteRetry' : 'inviteAccept')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _signInCard() => SettingsCard(
    title: _t('inviteVerifyTitle'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: InputDecoration(
            labelText: _t('inviteEmail'),
            floatingLabelBehavior: FloatingLabelBehavior.always,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _password,
          obscureText: true,
          autofillHints: const [AutofillHints.password],
          decoration: InputDecoration(
            labelText: _t('invitePassword'),
            floatingLabelBehavior: FloatingLabelBehavior.always,
          ),
          onSubmitted: (_) => _signIn(),
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton(
              onPressed: _busy ? null : _signIn,
              child: Text(_t('inviteSignIn')),
            ),
            TextButton(
              onPressed: () => context.go('/forgot'),
              child: Text(_t('inviteSetPassword')),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _aside() {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          title: _t('inviteHowTitle'),
          color: AppColors.soft,
          child: Text(_t('inviteIntro'), style: theme.textTheme.bodySmall),
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.soft,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _t('inviteNotYoursTitle'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(_t('inviteNotYoursBody'), style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = _auth.currentUser != null;
    final items = _items;
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!signedIn)
          _signInCard()
        else if (items == null)
          const Center(child: AppSpinner())
        else if (items.isEmpty)
          SettingsCard(title: _t('inviteTitle'), child: Text(_t('inviteNone')))
        else
          for (final i in items) _invite(i),
        if (_message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Text(_message),
          ),
        if (signedIn)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _signOut,
              child: Text(_t('inviteSignOut')),
            ),
          ),
      ],
    );
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.md,
              ),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.softLine)),
              ),
              child: Row(
                children: [
                  const ClinicLogo(size: 28),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'Uvilo',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: () => context.go('/login'),
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: Text(_t('inviteBack')),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1000),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final wide = box.maxWidth >= 820;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AppPageHeading(
                              title: _t('inviteTitle'),
                              introduction: _t('inviteLead'),
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            if (wide)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(width: 300, child: _aside()),
                                  const SizedBox(width: AppSpacing.lg),
                                  Expanded(child: main),
                                ],
                              )
                            else ...[
                              main,
                              const SizedBox(height: AppSpacing.lg),
                              _aside(),
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
