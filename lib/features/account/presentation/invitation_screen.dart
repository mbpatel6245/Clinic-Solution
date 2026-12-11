import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/app_theme.dart';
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
/// role, and accept or decline before an administrator grants access.
class InvitationScreen extends StatefulWidget {
  const InvitationScreen({super.key, this.auth, this.call});
  final ClinicAuth? auth;
  final InvitationCall? call;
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
    setState(() => _busy = true);
    try {
      await _call(invite.clinicId, {
        'action': accept ? 'accept' : 'decline',
        'inviteId': invite.id,
      });
      if (!mounted) return;
      setState(
        () => _message = _t(accept ? 'inviteAccepted' : 'inviteDeclined'),
      );
      await _load();
    } catch (_) {
      if (mounted) setState(() => _message = _t('tryAgain'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    await _auth.signOut();
    if (mounted) context.go('/login');
  }

  Widget _invite(ClinicInvitation i) {
    final answered = i.response.isNotEmpty || i.status == 'approved';
    final state = i.status == 'approved'
        ? _t('inviteAccessGranted')
        : i.response == 'accepted'
        ? _t('inviteAwaitingApproval')
        : i.response == 'declined'
        ? _t('inviteDeclined')
        : _t('invitePending');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              i.clinicName.isEmpty ? _t('inviteClinic') : i.clinicName,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('${_t('inviteRole')}: ${i.roles.join(', ')}'),
            Text(state),
            if (!answered) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  FilledButton(
                    onPressed: _busy ? null : () => _answer(i, true),
                    child: Text(_t('inviteAccept')),
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _answer(i, false),
                    child: Text(_t('inviteDecline')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = _auth.currentUser != null;
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: Text(_t('inviteTitle')),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/login'),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_t('inviteIntro')),
                  const SizedBox(height: AppSpacing.md),
                  if (!signedIn) ...[
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: InputDecoration(labelText: _t('inviteEmail')),
                    ),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      autofillHints: const [AutofillHints.password],
                      decoration: InputDecoration(
                        labelText: _t('invitePassword'),
                      ),
                      onSubmitted: (_) => _signIn(),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    FilledButton(
                      onPressed: _busy ? null : _signIn,
                      child: Text(_t('inviteSignIn')),
                    ),
                    TextButton(
                      onPressed: () => context.go('/forgot'),
                      child: Text(_t('inviteSetPassword')),
                    ),
                  ] else if (items == null)
                    const Center(child: CircularProgressIndicator())
                  else if (items.isEmpty)
                    Text(_t('inviteNone'))
                  else
                    for (final i in items) _invite(i),
                  if (_message.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.md),
                      child: Text(_message),
                    ),
                  if (signedIn)
                    TextButton(
                      onPressed: _signOut,
                      child: Text(_t('inviteSignOut')),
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
