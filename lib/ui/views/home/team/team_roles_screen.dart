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
                          (user) => invitationMatchesMember(invite, user),
                        ),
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
                      introduction: isOwner
                          ? context.tr('team', 'approvePendingRequestsWithThe')
                          : context.tr('team', 'clinicsAndTeamIntro'),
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
                    if (pending.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.lg),
                      AppSection(
                        title: 'Pending approvals (${pending.length})',
                        child: Column(
                          children: pending
                              .map(
                                (invite) => _invitationTile(
                                  context,
                                  invite,
                                  clinicNames,
                                  isOwner,
                                ),
                              )
                              .toList(),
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
                                const Center(child: CircularProgressIndicator())
                              else if (users.isEmpty)
                                AppSection(
                                  child: Center(
                                    child: Text(strings.noTeamMembers),
                                  ),
                                )
                              else
                                ...users.map(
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
                                      invitationDetails: invitations
                                          .where(
                                            (invite) =>
                                                invite.status == 'pending' &&
                                                invitationMatchesMember(
                                                  invite,
                                                  user,
                                                ),
                                          )
                                          .map(
                                            (invite) => _invitationTile(
                                              context,
                                              invite,
                                              clinicNames,
                                              isOwner,
                                              linked: true,
                                              accessActive:
                                                  invitationAccessIsActive(
                                                    invite,
                                                    user,
                                                  ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                        final main = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (clinics.isNotEmpty) ...[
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
                        final side = Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SettingsCard(
                              title: context.tr('team', 'inviteStaffTitle'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    context.tr('team', 'inviteStaffBody'),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: AppSpacing.md),
                                  OutlinedButton.icon(
                                    onPressed: clinics.isEmpty
                                        ? null
                                        : () => _invite(
                                            context,
                                            clinics,
                                            isOwner,
                                            session.activeClinicId,
                                          ),
                                    icon: const Icon(
                                      Icons.person_add_alt_1_outlined,
                                    ),
                                    label: Text(
                                      context.tr('team', 'inviteMember'),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            SettingsCard(
                              title: context.tr('team', 'accessAudit'),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  AppDetail(
                                    label: context.tr('team', 'currentContext'),
                                    value: active == null
                                        ? '—'
                                        : [
                                            active.name,
                                            if (active.code.isNotEmpty)
                                              active.code.toUpperCase(),
                                          ].join(' · '),
                                  ),
                                  const SizedBox(height: AppSpacing.sm),
                                  Text(
                                    context.tr('team', 'switchNote'),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                        if (box.maxWidth < 1000) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              main,
                              const SizedBox(height: AppSpacing.md),
                              side,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: main),
                            const SizedBox(width: AppSpacing.md),
                            SizedBox(width: 300, child: side),
                          ],
                        );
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

  Widget _invitationTile(
    BuildContext context,
    TeamInvitation invite,
    Map<String, String> clinicNames,
    bool isOwner, {
    bool linked = false,
    bool accessActive = false,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: linked
          ? null
          : CircleAvatar(
              child: Text(
                invite.email.isEmpty ? '?' : invite.email[0].toUpperCase(),
              ),
            ),
      title: Text(
        linked
            ? 'Invitation · ${clinicNames[invite.clinicId] ?? invite.clinicId}'
            : invite.email,
      ),
      subtitle: Text(
        [
          if (accessActive)
            context.tr('team', 'clinicAccessAlreadyApprovedInvitation')
          else
            '${(invite.roles.isEmpty ? [invite.role] : invite.roles).map((role) => role.displayName).join(', ')} · Awaiting approval',
          if (!linked) clinicNames[invite.clinicId] ?? invite.clinicId,
          'Email: ${invite.notificationStatus}',
          if (invite.notificationSmsStatus.isNotEmpty)
            'SMS: ${invite.notificationSmsStatus}',
          if (!accessActive && invite.approvalStatus != 'pending')
            'Approval: ${invite.approvalStatus}',
          if (invite.notificationError.isNotEmpty) invite.notificationError,
          if (!accessActive && invite.approvalError.isNotEmpty)
            invite.approvalError,
        ].join('\n'),
      ),
      trailing: isOwner
          ? PopupMenuButton<String>(
              tooltip: context.tr('team', 'manageInvitation'),
              onSelected: (action) {
                if (action == 'approve') {
                  _approveInvite(context, invite);
                } else if (action == 'resend') {
                  _resendInvite(context, invite);
                } else if (action == 'reject') {
                  _deleteInvite(context, invite, accessActive: accessActive);
                }
              },
              itemBuilder: (_) => [
                if (!accessActive)
                  PopupMenuItem(
                    value: 'approve',
                    child: Text(context.tr('team', 'approveMember')),
                  ),
                PopupMenuItem(
                  value: 'resend',
                  child: Text(context.tr('team', 'resendInvitationEmail')),
                ),
                PopupMenuItem(
                  value: 'reject',
                  child: Text(
                    accessActive
                        ? context.tr('team', 'removeInvitationRecord')
                        : context.tr('team', 'rejectRemove'),
                  ),
                ),
              ],
            )
          : Chip(
              label: Text(
                accessActive
                    ? context.tr('team', 'active')
                    : context.tr('team', 'pending'),
              ),
            ),
    );
  }

  Future<void> _invite(
    BuildContext context,
    List<ClinicProfile> clinics,
    bool isOwner,
    String activeClinicId,
  ) async {
    final email = TextEditingController();
    final phone = TextEditingController();
    final roles = <AppRole>{AppRole.doctor};
    var clinicId = clinics.any((clinic) => clinic.id == activeClinicId)
        ? activeClinicId
        : clinics.first.id;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(context.tr('team', 'inviteTeamMember')),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: context.tr('team', 'email'),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'team',
                      'phoneForSmsInvitationOptional',
                    ),
                  ),
                ),
                if (isOwner) ...[
                  const SizedBox(height: AppSpacing.md),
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
                    onChanged: (value) =>
                        setState(() => clinicId = value ?? clinicId),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    context.tr('team', 'clinicRoles'),
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: AppRole.values
                      .where((item) => item != AppRole.platformOwner)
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
              child: Text(context.tr('team', 'createInvitation')),
            ),
          ],
        ),
      ),
    );
    if (saved == true && email.text.trim().contains('@') && context.mounted) {
      await context.read<FirebaseFireStore>().inviteTeamMember(
        email.text,
        roles.first,
        clinicId: clinicId,
        roles: roles.toList(),
        phone: phone.text,
        locale: Localizations.localeOf(context).languageCode,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr('team', 'invitationCreatedASecureAccount'),
            ),
          ),
        );
      }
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
    this.invitationDetails = const [],
  });

  final UserModel user;
  final Map<String, String> clinicNames;
  final List<ClinicProfile> clinics;
  final bool isOwner;
  final String activeClinicId;
  final List<Widget> invitationDetails;

  @override
  Widget build(BuildContext context) {
    final memberships = user.clinicIds.isEmpty
        ? [context.tr('team', 'noClinicAllocated')]
        : user.clinicIds.map(
            (id) =>
                '${clinicNames[id] ?? id} (${(user.clinicRoleLists[id] ?? [user.clinicRoles[id] ?? user.role]).map((role) => AppRole.fromValue(role).displayName).join(', ')})',
          );
    final currentUser = user.id == ClinicAuth.instance.currentUser?.uid;
    final isAdmin = [
      user.role,
      ...user.clinicRoles.values,
      for (final roles in user.clinicRoleLists.values) ...roles,
    ].any((r) => AppRole.fromValue(r) == AppRole.clinicAdmin);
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
                        user.name.isEmpty ? user.email : user.name,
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
                      Text(
                        user.status == 'pending'
                            ? context.tr('team', 'accessAwaitingOwnerApproval')
                            : 'Access: ${user.status}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: user.status == 'pending'
                              ? const Color(0xFF805300)
                              : AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        memberships.join(' • '),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppColors.inkMuted,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      AppStatusPill(
                        isAdmin
                            ? context.tr('team', 'adminGranted')
                            : context.tr('team', 'adminNotGranted'),
                        tone: isAdmin
                            ? AppStatusTone.positive
                            : AppStatusTone.neutral,
                      ),
                    ],
                  ),
                ),
                if (isOwner && user.status == 'pending') ...[
                  IconButton(
                    tooltip: context.tr('team', 'approveRequest'),
                    onPressed: () =>
                        _approveRegistration(context, user, clinics),
                    icon: const Icon(Icons.check_circle_outline),
                  ),
                  IconButton(
                    tooltip: context.tr('team', 'rejectRequest'),
                    onPressed: currentUser
                        ? null
                        : () => _deleteMember(
                            context,
                            user,
                            isOwner: true,
                            clinicId: activeClinicId,
                            pendingRequest: true,
                          ),
                    icon: const Icon(Icons.cancel_outlined),
                  ),
                ],
                if (!(isOwner && user.status == 'pending'))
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
            if (invitationDetails.isNotEmpty) ...[
              const Divider(),
              ...invitationDetails,
            ],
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
          .where((role) => role != AppRole.platformOwner)
          .toSet();
  if (roles.isEmpty) roles = {AppRole.doctor};
  final saved = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text('Edit ${user.name.isEmpty ? user.email : user.name}'),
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
                            .where((role) => role != AppRole.platformOwner)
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
                    .where((item) => item != AppRole.platformOwner)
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

Future<void> _approveRegistration(
  BuildContext context,
  UserModel user,
  List<ClinicProfile> clinics,
) async {
  const createValue = '__create_clinic__';
  var clinicId = createValue;
  var role = AppRole.fromValue(user.role);
  final clinicName = TextEditingController(text: user.requestedClinicName);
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
              Align(alignment: Alignment.centerLeft, child: Text(user.email)),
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
                  ...clinics.map(
                    (clinic) => DropdownMenuItem(
                      value: clinic.id,
                      child: Text(clinic.name),
                    ),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => clinicId = value ?? clinicId),
              ),
              if (clinicId == createValue) ...[
                const SizedBox(height: AppSpacing.md),
                TextField(
                  controller: clinicName,
                  decoration: InputDecoration(
                    labelText: context.tr('team', 'clinicName'),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<AppRole>(
                initialValue: role,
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
                onChanged: (value) => setState(() => role = value ?? role),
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
  if (approved != true || !context.mounted) return;
  final service = context.read<FirebaseFireStore>();
  final targetClinicId = clinicId == createValue
      ? await service.createClinicForApproval(clinicName.text)
      : clinicId;
  await service.approveUserForClinic(user.id, targetClinicId, role);
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.tr('team', 'requestApprovedAndClinicActivated')),
      ),
    );
  }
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
              child: Text('Login email: ${user.email}'),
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
  final confirmed = await _confirm(
    context,
    pendingRequest
        ? 'Reject ${user.name.isEmpty ? user.email : user.name} and permanently remove this access request?'
        : isOwner
        ? 'Delete ${user.name.isEmpty ? user.email : user.name}? This removes platform access.'
        : 'Remove ${user.name.isEmpty ? user.email : user.name} from this clinic?',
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
