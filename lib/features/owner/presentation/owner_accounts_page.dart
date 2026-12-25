import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/auth/clinic_auth.dart';
import '../../../core/design/app_theme.dart';
import '../../../core/platform/account_email_requests.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/owner_dashboard_repository.dart';
import 'owner_console.dart';

/// Every account on the platform: find one, suspend or restore it, sign it
/// out everywhere, send a password reset, or delete it.
class OwnerAccountsPage extends StatefulWidget {
  const OwnerAccountsPage({
    super.key,
    required this.console,
    required this.onApprove,
  });
  final OwnerConsole console;

  /// Opens Team & roles, where sign-ups get a clinic and a role.
  final VoidCallback onApprove;
  @override
  State<OwnerAccountsPage> createState() => _OwnerAccountsPageState();
}

class _OwnerAccountsPageState extends State<OwnerAccountsPage> {
  final _query = TextEditingController();
  Timer? _debounce;
  String _status = '', _role = '';
  late Future<Map<String, dynamic>> _accounts = _load();
  late final Stream<List<DeletionRequest>> _deletions = widget
      .console
      .repository
      .deletionRequests()
      .asBroadcastStream();

  Future<Map<String, dynamic>> _load() => widget.console.repository.run(
    'accounts',
    {'query': _query.text.trim(), 'status': _status, 'role': _role},
  );

  void _reload() => setState(() {
    _accounts = _load();
  });

  @override
  void initState() {
    super.initState();
    widget.console.addListener(_reload);
  }

  @override
  void dispose() {
    widget.console.removeListener(_reload);
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _act(String action, String uid, String who) async {
    String t(String key) => ownerText(context, key);
    final suspend = action == 'suspend';
    final sure = await confirmOwnerAction(
      context,
      title: t('${action}AccountTitle').replaceAll('{name}', who),
      body: t('${action}AccountBody'),
      action: t(action),
      field: suspend ? t('reason') : null,
      danger: action == 'delete',
    );
    if (sure == null || !mounted) return;
    final repo = widget.console.repository;
    final ok = await runOwnerAction(
      context,
      () => switch (action) {
        'suspend' || 'restore' => repo.run('setAccountSuspended', {
          'uid': uid,
          'suspended': suspend,
          'reason': sure.text,
        }),
        'signOut' => repo.run('signOutAccount', {'uid': uid}),
        _ => repo.run('deleteAccount', {'uid': uid}),
      },
      done: action == 'delete' ? 'accountDeleted' : 'saved',
    );
    if (ok && mounted) widget.console.refresh();
  }

  Future<void> _resetPassword(String email) =>
      runOwnerAction(context, () async {
        final locale = Localizations.localeOf(context).languageCode;
        final sent = await ServerAccountEmails.standard().passwordReset(
          email,
          locale,
        );
        if (sent == 'firebase') {
          await ClinicAuth.instance.sendPasswordResetEmail(email: email);
        }
      }, done: 'resetSent');

  @override
  Widget build(BuildContext context) {
    String t(String key) => ownerText(context, key);
    return OwnerPage(
      console: widget.console,
      title: t('accountsTitle'),
      intro: t('accountsIntro'),
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _deletionRequests(t),
          AppSection(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('owner-account-search'),
                  controller: _query,
                  decoration: InputDecoration(
                    labelText: t('searchAccounts'),
                    prefixIcon: const Icon(Icons.search),
                  ),
                  onChanged: (_) {
                    _debounce?.cancel();
                    _debounce = Timer(
                      const Duration(milliseconds: 400),
                      _reload,
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final status in const [
                      '',
                      'pending',
                      'approved',
                      'suspended',
                    ])
                      ChoiceChip(
                        label: Text(
                          t(status.isEmpty ? 'allStatuses' : 'status_$status'),
                        ),
                        selected: _status == status && _role.isEmpty,
                        onSelected: (_) {
                          _status = status;
                          _role = '';
                          _reload();
                        },
                      ),
                    ChoiceChip(
                      label: Text(t('patientAccounts')),
                      selected: _role == 'patient',
                      onSelected: (_) {
                        _status = '';
                        _role = 'patient';
                        _reload();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                FutureBuilder<OwnerStats>(
                  future: widget.console.stats,
                  builder: (context, stats) => OwnerLoader(
                    future: _accounts,
                    onRetry: _reload,
                    builder: (context, data) => _list(data, {
                      for (final c in stats.data?.clinics ?? const [])
                        c.id: c.name,
                    }),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(Map<String, dynamic> data, Map<String, String> clinics) {
    final rows = (data['accounts'] as List? ?? const []).cast<Map>();
    final total = (data['total'] as num?)?.toInt() ?? rows.length;
    if (rows.isEmpty) return Text(ownerText(context, 'noAccounts'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          ownerText(
            context,
            'shownOf',
          ).replaceAll('{n}', '${rows.length}').replaceAll('{total}', '$total'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (data['incomplete'] == true) Text(ownerText(context, 'searchLimit')),
        for (final a in rows) ...[
          const Divider(height: AppSpacing.lg),
          _account(a, clinics),
        ],
      ],
    );
  }

  Widget _account(Map a, Map<String, String> clinics) {
    String t(String key) => ownerText(context, key);
    final uid = '${a['uid']}', email = '${a['email']}';
    final name = '${a['name']}'.isEmpty ? email : '${a['name']}';
    final status = '${a['status']}';
    final role = AppRole.fromValue('${a['role']}');
    final owner = role == AppRole.platformOwner;
    // The roles held in the clinics; older servers send only `role`.
    final roles = {
      for (final r in a['roles'] as List? ?? [a['role']])
        AppRole.fromValue('$r').displayName,
    };
    final signIn = DateTime.tryParse('${a['last_sign_in']}');
    final clinicNames = [
      for (final id in a['clinic_ids'] as List? ?? const [])
        clinics['$id'] ?? '$id',
    ];
    return Row(
      key: ValueKey('account-$uid'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  if (status != 'approved')
                    AppStatusPill(
                      const {'pending', 'suspended'}.contains(status)
                          ? t('status_$status')
                          : status,
                      tone: status == 'suspended'
                          ? AppStatusTone.danger
                          : AppStatusTone.warning,
                    ),
                ],
              ),
              Text(
                [
                  roles.join(', '),
                  if (email.isNotEmpty && email != name) email,
                  if ('${a['phone']}'.isNotEmpty) '${a['phone']}',
                ].join(' · '),
              ),
              Text(
                [
                  if (clinicNames.isNotEmpty) clinicNames.join(', '),
                  if (status == 'pending' &&
                      '${a['requested_clinic'] ?? ''}'.isNotEmpty)
                    '${t('requestedClinic')}: ${a['requested_clinic']}',
                  signIn == null
                      ? t('neverSignedIn')
                      : '${t('lastSignIn')} ${ownerDate(signIn)}',
                  if (a['email_verified'] == false) t('emailUnverified'),
                ].join(' · '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        if (status == 'pending')
          TextButton(onPressed: widget.onApprove, child: Text(t('review'))),
        if (!owner)
          PopupMenuButton<String>(
            key: ValueKey('account-menu-$uid'),
            onSelected: (v) =>
                v == 'reset' ? _resetPassword(email) : _act(v, uid, name),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: status == 'suspended' ? 'restore' : 'suspend',
                child: Text(t(status == 'suspended' ? 'restore' : 'suspend')),
              ),
              if (email.isNotEmpty)
                PopupMenuItem(value: 'reset', child: Text(t('sendReset'))),
              PopupMenuItem(value: 'signOut', child: Text(t('signOut'))),
              PopupMenuItem(value: 'delete', child: Text(t('delete'))),
            ],
          ),
      ],
    );
  }

  Widget _deletionRequests(String Function(String) t) =>
      StreamBuilder<List<DeletionRequest>>(
        stream: _deletions,
        builder: (context, snap) {
          final items = snap.data ?? const <DeletionRequest>[];
          if (items.isEmpty) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: AppSection(
              title: t('deletionRequests'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(t('deletionHint')),
                  for (final r in items)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(r.email.isEmpty ? r.uid : r.email),
                      subtitle: Text(
                        [
                          AppRole.fromValue(r.role).displayName,
                          ownerDate(r.requestedAt),
                          if (r.reason.isNotEmpty) r.reason,
                        ].join(' · '),
                      ),
                      trailing: OutlinedButton(
                        key: ValueKey('owner-delete-${r.uid}'),
                        onPressed: () => _act(
                          'delete',
                          r.uid,
                          r.email.isEmpty ? r.uid : r.email,
                        ),
                        child: Text(t('delete')),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      );
}
