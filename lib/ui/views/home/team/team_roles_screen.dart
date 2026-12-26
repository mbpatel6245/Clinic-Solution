import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/auth/app_role.dart';
import '../../../../core/auth/team_directory.dart';
import '../../../../core/design/app_theme.dart';
import '../../../../features/access_requests/presentation/access_request_pages.dart';
import '../../../../features/clinic_settings/presentation/clinic_settings_panels.dart';
import '../../../../data/datasources/enterprise_models.dart';
import '../../../../data/datasources/user_model.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../services/firestore_services.dart';
import '../../../../services/session_controller.dart';
import '../../../widgets/app_design.dart';
import '../../../../l10n/ui_text.dart';

class TeamRolesScreen extends StatelessWidget {
  const TeamRolesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final service = context.read<FirebaseFireStore>();
    final session = context.watch<SessionController>();
    final isOwner = session.role == AppRole.platformOwner;
    final clinicsStream = isOwner
        ? service.streamAllClinics()
        : service.streamClinics(session.clinicIds);
    return StreamBuilder<List<ClinicProfile>>(
      stream: clinicsStream,
      builder: (context, clinicSnapshot) {
        final clinics = clinicSnapshot.data ?? const <ClinicProfile>[];
        final clinicNames = {
          for (final clinic in clinics) clinic.id: clinic.name,
        };
        return StreamBuilder<List<UserModel>>(
          stream: service.streamUsers(allClinics: isOwner),
          builder: (context, userSnapshot) => StreamBuilder<List<TeamInvitation>>(
            stream: service.streamTeamInvitations(allClinics: isOwner),
            builder: (context, inviteSnapshot) {
              final users = userSnapshot.data ?? const <UserModel>[];
              final invitations =
                  inviteSnapshot.data ?? const <TeamInvitation>[];
              final pending = invitations
                  .where(
                    (invite) =>
                        invite.status == 'pending' &&
                        // Not for a clinic that was deleted since.
                        clinicNames.containsKey(invite.clinicId) &&
                        !users.any(
                          (user) => invitationAccessIsActive(invite, user),
                        ),
                  )
                  .toList();
              // New clinics asking to join. Someone who was invited is already
              // in the list above, and is approved there.
              final waiting = [
                if (isOwner)
                  for (final user in users)
                    if (user.status == 'pending' &&
                        !pending.any(
                          (invite) => invitationMatchesMember(invite, user),
                        ))
                      user,
              ];
              final members = users
                  .where(
                    (user) =>
                        isTeamMember(user, clinicNames.keys) &&
                        !waiting.contains(user) &&
                        !(user.status == 'pending' &&
                            pending.any(
                              (invite) => invitationMatchesMember(invite, user),
                            )),
                  )
                  .toList();
              final loading =
                  (userSnapshot.connectionState == ConnectionState.waiting &&
                      !userSnapshot.hasData) ||
                  (clinicSnapshot.connectionState == ConnectionState.waiting &&
                      !clinicSnapshot.hasData);
              return AppPage(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppPageHeading(
                      title: strings.teamAndRoles,
                      introduction: context.tr(
                        'team',
                        isOwner ? 'introOwner' : 'intro',
                      ),
                      actions: [
                        FilledButton.icon(
                          onPressed: clinics.isEmpty
                              ? null
                              : () => _invite(
                                  context,
                                  clinics,
                                  isOwner,
                                  session.activeClinicId,
                                ),
                          icon: const Icon(Icons.person_add_alt_1_outlined),
                          label: Text(context.tr('team', 'inviteMember')),
                        ),
                      ],
                    ),
                    if (pending.isNotEmpty || waiting.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.lg),
                      AppSection(
                        title:
                            '${context.tr('team', waiting.isEmpty ? 'invitedTitle' : 'waitingTitle')} (${pending.length + waiting.length})',
                        tone: AppPanelTone.highlight,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              context.tr(
                                'team',
                                isOwner ? 'waitingOwner' : 'waitingAdmin',
                              ),
                            ),
                            for (final invite in pending)
                              _PendingRow(
                                title: invite.name.isEmpty
                                    ? invite.email
                                    : '${invite.name} · ${invite.email}',
                                lines: [
                                  '${_roleNames(invite)} · ${clinicNames[invite.clinicId] ?? ''}',
                                  _emailState(context, invite),
                                  if (invite.approvalError.isNotEmpty)
                                    context.tr(
                                      'team',
                                      invite.approvalError.startsWith(
                                            'plan-limit',
                                          )
                                          ? 'planFull'
                                          : 'approvalFailed',
                                    ),
                                ],
                                onApprove: isOwner
                                    ? () => _approveInvite(context, invite)
                                    : null,
                                rejectLabel: context.tr(
                                  'team',
                                  'cancelInvitation',
                                ),
                                onReject: () => _deleteInvite(context, invite),
                                onResend: isOwner
                                    ? () => _resendInvite(context, invite)
                                    : null,
                              ),
                            for (final user in waiting)
                              _PendingRow(
                                title: user.name.isEmpty
                                    ? user.email
                                    : '${user.name} · ${user.email}',
                                lines: [
                                  if (user.requestedClinicName.isNotEmpty)
                                    '${context.tr('team', 'wantsClinic')}: ${user.requestedClinicName}',
                                  if (user.phone.isNotEmpty) user.phone,
                                ],
                                onApprove: () => approveClinicRequest(
                                  context,
                                  uid: user.id,
                                  email: user.email,
                                  role: user.role,
                                  requestedClinic: user.requestedClinicName,
                                  clinics: clinicNames,
                                ),
                                rejectLabel: context.tr(
                                  'team',
                                  'rejectRequest',
                                ),
                                onReject: () => _deleteMember(
                                  context,
                                  user,
                                  isOwner: true,
                                  clinicId: session.activeClinicId,
                                  pendingRequest: true,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (!session.isAllClinics &&
                        session.activeClinicId.isNotEmpty &&
                        (isOwner ||
                            session.roles.any(
                              (r) =>
                                  r == AppRole.clinicAdmin ||
                                  r == AppRole.branchManager,
                            )))
                      AccessRequestsSection(
                        key: ValueKey('access-${session.activeClinicId}'),
                        clinicId: session.activeClinicId,
                        clinicName: clinicNames[session.activeClinicId] ?? '',
                      ),
                    const SizedBox(height: AppSpacing.lg),
                    LayoutBuilder(
                      builder: (context, box) {
                        final active = clinics
                            .where((c) => c.id == session.activeClinicId)
                            .firstOrNull;
                        final team = SettingsCard(
                          title: active == null
                              ? context.tr('team', 'teamAssignments')
                              : '${active.name} · ${context.tr('team', 'teamAssignments')}',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (loading)
                                const Center(child: AppSpinner())
                              else if (members.isEmpty)
                                AppSection(
                                  child: Center(
                                    child: Text(strings.noTeamMembers),
                                  ),
                                )
                              else
                                ...members.map(
                                  (user) => Padding(
                                    padding: const EdgeInsets.only(
                                      bottom: AppSpacing.sm,
                                    ),
                                    child: _TeamMemberCard(
                                      user: user,
                                      clinicNames: clinicNames,
                                      clinics: clinics,
                                      isOwner: isOwner,
                                      activeClinicId: session.activeClinicId,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                        final main = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (clinics.length > 1) ...[
                              _ClinicSwitcherCard(
                                clinics: clinics,
                                activeClinicId: session.activeClinicId,
                                onSelect: session.selectClinic,
                              ),
                              const SizedBox(height: AppSpacing.md),
                            ],
                            team,
                            const SizedBox(height: AppSpacing.md),
                            const RoleAccessMatrix(),
                          ],
                        );
                        return main;
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  static String _roleNames(TeamInvitation invite) =>
      (invite.roles.isEmpty ? [invite.role] : invite.roles)
          .map((role) => role.displayName)
          .join(', ');

  static String _emailState(BuildContext context, TeamInvitation invite) =>
      context.tr('team', switch (invite.notificationStatus) {
        'sent' => 'emailSent',
        'failed' || 'skipped' => 'emailFailed',
        _ => 'emailSending',
      });

  Future<void> _invite(
    BuildContext context,
    List<ClinicProfile> clinics,
    bool isOwner,
    String activeClinicId,
  ) async {
    final sent = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _InviteDialog(
        service: context.read<FirebaseFireStore>(),
        clinics: clinics,
        chooseClinic: isOwner,
        clinicId: clinics.any((clinic) => clinic.id == activeClinicId)
            ? activeClinicId
            : clinics.first.id,
      ),
    );
    if (sent == true && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('team', 'inviteSent'))));
    }
  }

  Future<void> _approveInvite(
    BuildContext context,
    TeamInvitation invite,
  ) async {
    try {
      await context.read<FirebaseFireStore>().approveTeamInvitation(invite);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.tr('team', 'approvalStartedTheAccountWill')),
          ),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Bad state: ', '')),
          ),
        );
      }
    }
  }

  Future<void> _deleteInvite(
    BuildContext context,
    TeamInvitation invite, {
    bool accessActive = false,
  }) async {
    final confirmed = await _confirm(
      context,
      accessActive
          ? context.tr('team', 'removeThisInvitationRecordExisting')
          : context.tr('team', 'rejectAndRemoveThisPending'),
    );
    if (confirmed && context.mounted) {
      await context.read<FirebaseFireStore>().deleteTeamInvitation(invite);
    }
  }

  Future<void> _resendInvite(
    BuildContext context,
    TeamInvitation invite,
  ) async {
    await context.read<FirebaseFireStore>().resendTeamInvitation(invite);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('team', 'invitationEmailQueuedForResend')),
        ),
      );
    }
  }
}

class _TeamMemberCard extends StatelessWidget {
  const _TeamMemberCard({
    required this.user,
    required this.clinicNames,
    required this.clinics,
    required this.isOwner,
    required this.activeClinicId,
  });

  final UserModel user;
  final Map<String, String> clinicNames;
  final List<ClinicProfile> clinics;
  final bool isOwner;
  final String activeClinicId;

  @override
  Widget build(BuildContext context) {
    final memberships = user.clinicIds.isEmpty
        ? [context.tr('team', 'noClinicAllocated')]
        : user.clinicIds.map(
            (id) =>
                '${clinicNames[id] ?? id} (${(user.clinicRoleLists[id] ?? [user.clinicRoles[id] ?? user.role]).map((role) => AppRole.fromValue(role).displayName).join(', ')})',
          );
    final currentUser = user.id == ClinicAuth.instance.currentUser?.uid;
    return DecoratedBox(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.softLine)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppColors.soft,
                  foregroundColor: AppColors.primary,
                  child: Text(
                    user.name.isEmpty ? '?' : user.name[0].toUpperCase(),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user.name.isEmpty ? user.email : user.shownName,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        user.email,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (user.phone.isNotEmpty) Text(user.phone),
                      if (user.status != 'approved')
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpacing.xs),
                          child: AppStatusPill(
                            context.tr(
                              'team',
                              user.status == 'pending' ? 'pending' : 'noAccess',
                            ),
                            tone: AppStatusTone.warning,
                          ),
                        ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        memberships.join(' • '),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: context.tr('team', 'manageMember'),
                  enabled: !currentUser,
                  onSelected: (action) {
                    if (action == 'details') {
                      _editMember(context, user);
                    } else if (action == 'roles') {
                      _editRole(
                        context,
                        user,
                        clinics,
                        isOwner,
                        activeClinicId,
                      );
                    } else if (action == 'delete') {
                      _deleteMember(
                        context,
                        user,
                        isOwner: isOwner,
                        clinicId: activeClinicId,
                      );
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'details',
                      child: Text(context.tr('team', 'editMemberDetails')),
                    ),
                    PopupMenuItem(
                      value: 'roles',
                      child: Text(context.tr('team', 'manageClinicRoles')),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        isOwner
                            ? context.tr('team', 'deleteMember')
                            : context.tr('team', 'removeFromThisClinic'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _editRole(
  BuildContext context,
  UserModel user,
  List<ClinicProfile> clinics,
  bool isOwner,
  String activeClinicId,
) async {
  if (clinics.isEmpty) return;
  var clinicId = clinics.any((clinic) => clinic.id == activeClinicId)
      ? activeClinicId
      : (user.clinicIds.isNotEmpty ? user.clinicIds.first : clinics.first.id);
  if (!clinics.any((clinic) => clinic.id == clinicId)) {
    clinicId = clinics.first.id;
  }
  var roles =
      (user.clinicRoleLists[clinicId] ??
              [user.clinicRoles[clinicId] ?? user.role])
          .map(AppRole.fromValue)
          .where(isStaffRole)
          .toSet();
  if (roles.isEmpty) roles = {AppRole.doctor};
  final saved = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(
          '${context.tr('team', 'manageClinicRoles')} · ${user.name.isEmpty ? user.email : user.name}',
        ),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isOwner)
                DropdownButtonFormField<String>(
                  initialValue: clinicId,
                  decoration: InputDecoration(
                    labelText: context.tr('team', 'clinic'),
                  ),
                  items: clinics
                      .map(
                        (clinic) => DropdownMenuItem(
                          value: clinic.id,
                          child: Text(clinic.name),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() {
                    clinicId = value ?? clinicId;
                    roles =
                        (user.clinicRoleLists[clinicId] ??
                                [user.clinicRoles[clinicId] ?? user.role])
                            .map(AppRole.fromValue)
                            .where(isStaffRole)
                            .toSet();
                    if (roles.isEmpty) roles = {AppRole.doctor};
                  }),
                ),
              if (isOwner) const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  context.tr('team', 'rolesSelectOneOrMore'),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: AppRole.values
                    .where(isStaffRole)
                    .map(
                      (item) => FilterChip(
                        label: Text(item.displayName),
                        selected: roles.contains(item),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            roles.add(item);
                          } else if (roles.length > 1) {
                            roles.remove(item);
                          }
                        }),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('team', 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('team', 'save')),
          ),
        ],
      ),
    ),
  );
  if (saved == true && context.mounted) {
    await context.read<FirebaseFireStore>().updateUserClinicRoles(
      user.id,
      clinicId,
      roles.toList(),
    );
  }
}

/// Gives a sign-up its clinic and role. [clinics] maps ids to names. True
/// when it was approved; the server then emails the person.
Future<bool> approveClinicRequest(
  BuildContext context, {
  required String uid,
  required String email,
  required String role,
  required String requestedClinic,
  required Map<String, String> clinics,
}) async {
  const createValue = '__create_clinic__';
  var clinicId = createValue;
  var approvedRole = AppRole.fromValue(role);
  final clinicName = TextEditingController(text: requestedClinic);
  final approved = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(context.tr('team', 'approveEnterpriseRequest')),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(alignment: Alignment.centerLeft, child: Text(email)),
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String>(
                initialValue: clinicId,
                decoration: InputDecoration(
                  labelText: context.tr('team', 'clinicAllocation'),
                ),
                items: [
                  DropdownMenuItem(
                    value: createValue,
                    child: Text(context.tr('team', 'createRequestedClinic')),
                  ),
                  for (final clinic in clinics.entries)
                    DropdownMenuItem(
                      value: clinic.key,
                      child: Text(clinic.value),
                    ),
                ],
                onChanged: (value) =>
                    setState(() => clinicId = value ?? clinicId),
              ),
              if (clinicId == createValue) ...[
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: clinicName,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: context.tr('team', 'clinicName'),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<AppRole>(
                initialValue: approvedRole,
                decoration: InputDecoration(
                  labelText: context.tr('team', 'approvedRole'),
                ),
                items: const [AppRole.clinicAdmin, AppRole.doctor]
                    .map(
                      (item) => DropdownMenuItem(
                        value: item,
                        child: Text(item.displayName),
                      ),
                    )
                    .toList(),
                onChanged: (value) =>
                    setState(() => approvedRole = value ?? approvedRole),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('team', 'cancel')),
          ),
          FilledButton(
            onPressed: clinicId == createValue && clinicName.text.trim().isEmpty
                ? null
                : () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('team', 'approveActivate')),
          ),
        ],
      ),
    ),
  );
  if (approved != true || !context.mounted) return false;
  final service = context.read<FirebaseFireStore>();
  final messenger = ScaffoldMessenger.of(context);
  final done = context.tr('team', 'requestApprovedAndClinicActivated');
  final taken = context.tr('console', 'nameTaken');
  final failed = context.tr('console', 'err_generic');
  try {
    final targetClinicId = clinicId == createValue
        ? await service.createClinicForApproval(clinicName.text)
        : clinicId;
    await service.approveUserForClinic(uid, targetClinicId, approvedRole);
  } catch (error) {
    final nameTaken =
        error is StateError &&
        error.message == FirebaseFireStore.clinicNameTaken;
    messenger.showSnackBar(SnackBar(content: Text(nameTaken ? taken : failed)));
    return false;
  }
  messenger.showSnackBar(SnackBar(content: Text(done)));
  return true;
}

Future<void> _editMember(BuildContext context, UserModel user) async {
  final name = TextEditingController(text: user.name);
  final phone = TextEditingController(text: user.phone);
  final saved = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(context.tr('team', 'memberDetails')),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: InputDecoration(
                labelText: context.tr('team', 'name'),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: context.tr('team', 'phone'),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: Text('${context.tr('team', 'email')}: ${user.email}'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(context.tr('team', 'cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(context.tr('team', 'save')),
        ),
      ],
    ),
  );
  if (saved == true && context.mounted) {
    await context.read<FirebaseFireStore>().updateMemberDetails(
      user.id,
      name: name.text,
      phone: phone.text,
    );
  }
}

Future<void> _deleteMember(
  BuildContext context,
  UserModel user, {
  required bool isOwner,
  required String clinicId,
  bool pendingRequest = false,
}) async {
  final who = user.name.isEmpty ? user.email : user.name;
  final confirmed = await _confirm(
    context,
    pendingRequest
        ? '$who\n\n${context.tr('team', 'rejectAsk')}'
        : isOwner
        ? '$who\n\n${context.tr('team', 'deleteAsk')}'
        : '$who\n\n${context.tr('team', 'removeAsk')}',
  );
  if (confirmed && context.mounted) {
    final service = context.read<FirebaseFireStore>();
    if (isOwner) {
      await service.deleteUser(user.id);
    } else {
      await service.removeUserFromClinic(user.id, clinicId);
    }
  }
}

Future<bool> _confirm(BuildContext context, String message) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('team', 'pleaseConfirm')),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('team', 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('team', 'confirm')),
          ),
        ],
      ),
    ) ??
    false;

/// Figma 28 "Clinic switcher and locations".
class _ClinicSwitcherCard extends StatelessWidget {
  const _ClinicSwitcherCard({
    required this.clinics,
    required this.activeClinicId,
    required this.onSelect,
  });
  final List<ClinicProfile> clinics;
  final String activeClinicId;
  final Future<void> Function(String clinicId) onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = [...clinics]
      ..sort(
        (a, b) => (b.id == activeClinicId ? 1 : 0).compareTo(
          a.id == activeClinicId ? 1 : 0,
        ),
      );
    return SettingsCard(
      title: context.tr('team', 'clinicSwitcher'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final clinic in shown.take(6))
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: clinic.id == activeClinicId
                      ? AppColors.soft
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                  border: Border.all(
                    color: clinic.id == activeClinicId
                        ? AppColors.primary
                        : AppColors.line,
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            clinic.name,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (clinic.code.isNotEmpty ||
                              clinic.address.isNotEmpty ||
                              clinic.isBranch)
                            Text(
                              [
                                if (clinic.isBranch)
                                  context
                                      .tr('branches', 'branchOfShort')
                                      .replaceAll(
                                        '{main}',
                                        clinic.parentClinicName,
                                      ),
                                if (clinic.code.isNotEmpty)
                                  clinic.code.toUpperCase(),
                                if (clinic.address.isNotEmpty) clinic.address,
                              ].join(' · '),
                              style: theme.textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    if (clinic.id == activeClinicId)
                      Text(
                        '${context.tr('team', 'currentClinic')} ✓',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: AppColors.primary,
                        ),
                      )
                    else
                      OutlinedButton(
                        onPressed: () => onSelect(clinic.id),
                        child: Text(context.tr('team', 'switchClinic')),
                      ),
                  ],
                ),
              ),
            ),
          Text(
            context.tr('team', 'switchNote'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Someone waiting for access, with buttons that say what they do.
class _PendingRow extends StatelessWidget {
  const _PendingRow({
    required this.title,
    required this.lines,
    required this.onReject,
    required this.rejectLabel,
    this.onApprove,
    this.onResend,
  });
  final String title, rejectLabel;
  final List<String> lines;
  final VoidCallback onReject;
  final VoidCallback? onApprove, onResend;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.sm,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: text.titleSmall),
              for (final line in lines) Text(line, style: text.bodySmall),
            ],
          ),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              if (onApprove != null)
                FilledButton(
                  onPressed: onApprove,
                  child: Text(context.tr('team', 'approve')),
                ),
              if (onResend != null)
                OutlinedButton(
                  onPressed: onResend,
                  child: Text(context.tr('team', 'resendInvitationEmail')),
                ),
              TextButton(onPressed: onReject, child: Text(rejectLabel)),
            ],
          ),
        ],
      ),
    );
  }
}

class _InviteDialog extends StatefulWidget {
  const _InviteDialog({
    required this.service,
    required this.clinics,
    required this.clinicId,
    required this.chooseClinic,
  });
  final FirebaseFireStore service;
  final List<ClinicProfile> clinics;
  final String clinicId;
  final bool chooseClinic;

  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(),
      _email = TextEditingController(),
      _phone = TextEditingController();
  final _roles = <AppRole>{};
  late String _clinicId = widget.clinicId;
  bool _busy = false, _checked = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _checked = true);
    if (!_form.currentState!.validate() || _roles.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.service.inviteTeamMember(
        _email.text,
        _roles.first,
        name: _name.text,
        clinicId: _clinicId,
        roles: _roles.toList(),
        phone: _phone.text,
        locale: Localizations.localeOf(context).languageCode,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error is StateError
            ? error.message.replaceFirst('team.', '')
            : 'inviteFailed';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('team', key);
    final text = Theme.of(context).textTheme;
    Widget problem(String key) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Text(
        t(key),
        style: text.bodySmall?.copyWith(color: AppColors.danger),
      ),
    );
    return AlertDialog(
      title: Text(t('inviteTeamMember')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t('inviteHow'), style: text.bodyMedium),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _name,
                  enabled: !_busy,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: t('fullName')),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? t('needName') : null,
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _email,
                  enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(labelText: t('email')),
                  validator: (v) =>
                      RegExp(
                        r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                      ).hasMatch(v?.trim() ?? '')
                      ? null
                      : t('needEmail'),
                ),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _phone,
                  enabled: !_busy,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: t('phoneForSmsInvitationOptional'),
                  ),
                ),
                if (widget.chooseClinic) ...[
                  const SizedBox(height: AppSpacing.md),
                  DropdownButtonFormField<String>(
                    initialValue: _clinicId,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: t('clinic')),
                    items: [
                      for (final clinic in widget.clinics)
                        DropdownMenuItem(
                          value: clinic.id,
                          child: Text(clinic.name),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) =>
                              setState(() => _clinicId = value ?? _clinicId),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Text(t('clinicRoles'), style: text.titleSmall),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final role in AppRole.values.where(isStaffRole))
                      FilterChip(
                        label: Text(role.displayName),
                        selected: _roles.contains(role),
                        onSelected: _busy
                            ? null
                            : (selected) => setState(
                                () => selected
                                    ? _roles.add(role)
                                    : _roles.remove(role),
                              ),
                      ),
                  ],
                ),
                if (_checked && _roles.isEmpty) problem('needRole'),
                if (_error != null) problem(_error!),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: Text(t('cancel')),
        ),
        FilledButton(
          onPressed: _busy ? null : _send,
          child: Text(t(_busy ? 'sending' : 'sendInvitation')),
        ),
      ],
    );
  }
}
