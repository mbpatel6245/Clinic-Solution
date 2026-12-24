import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/design/app_theme.dart';
import '../../../core/platform/scoped_clinic_callable.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../../../ui/widgets/review_flow.dart';
import '../data/access_requests_repository.dart';

String accessText(BuildContext context, String key) =>
    context.tr('access', key);

String accessTaskLabel(BuildContext context, String task) =>
    accessText(context, 'task_${accessTasks.contains(task) ? task : 'other'}');

String accessStatusLabel(BuildContext context, String status) =>
    accessText(context, switch (status) {
      'approved' => 'statusApproved',
      'declined' => 'statusDeclined',
      'needs_info' => 'statusNeedsInfo',
      'withdrawn' => 'statusWithdrawn',
      _ => 'statusPending',
    });

String _roles(List<String> roles) => roles.isEmpty
    ? '-'
    : roles.map((r) => AppRole.fromValue(r).displayName).toSet().join(', ');

String _failure(BuildContext context, Object error) {
  final code = error is ClinicCallableFailure ? error.code : '';
  return accessText(context, switch (code) {
    'aborted' => 'errorStale',
    'already-exists' => 'errorOpen',
    'permission-denied' => 'errorNotAllowed',
    'failed-precondition' => 'errorClosed',
    _ => 'errorGeneric',
  });
}

/// Figma 65 "Access review and team lifecycle": an administrator decides a
/// staff member's access request. The decision is recorded and audited; any
/// role change is then made by hand on the Team page.
class AccessReviewPage extends StatefulWidget {
  const AccessReviewPage({
    super.key,
    required this.repository,
    required this.request,
    this.clinicName = '',
  });
  final AccessRequestsRepository repository;
  final AccessRequest request;
  final String clinicName;

  @override
  State<AccessReviewPage> createState() => _AccessReviewPageState();
}

class _AccessReviewPageState extends State<AccessReviewPage> {
  final _note = TextEditingController();
  final Map<String, String> _operations = {};
  String _decision = 'more_info';
  bool _saving = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  String t(String key) => accessText(context, key);

  void _say(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _decide() async {
    if (_note.text.trim().length < 3) {
      _say(t('noteRequired'));
      return;
    }
    // One operation per decision, so a retry after a dropped reply is safe.
    final op = _operations.putIfAbsent(
      '$_decision|${_note.text.trim()}',
      widget.repository.newOperationId,
    );
    setState(() => _saving = true);
    try {
      await widget.repository.decide(
        operationId: op,
        request: widget.request,
        decision: _decision,
        note: _note.text,
      );
      if (!mounted) return;
      _say(t(_decision == 'approve' ? 'approvedNextStep' : 'decisionSaved'));
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) _say(_failure(context, e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final requester = [
      r.requesterName.isEmpty ? t('staffMember') : r.requesterName,
      _roles(r.requesterRoles),
      if (widget.clinicName.isNotEmpty) widget.clinicName,
    ].join(' · ');
    final replies = r.history.where((h) => h['event'] == 'reply').toList();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(),
      body: ReviewFlowPage(
        eyebrow: t('eyebrow'),
        title: t('reviewTitle'),
        subtitle: t('reviewSubtitle'),
        bannerTitle: t('reviewBanner'),
        bannerText: t('reviewBannerText'),
        bannerTone: ReviewTone.warning,
        mainTitle: t('pendingRequest'),
        main: [
          ReviewField(label: t('requester'), value: requester),
          ReviewField(
            label: t('requestedTask'),
            value: '${accessTaskLabel(context, r.task)} · ${r.detail}',
          ),
          for (final reply in replies)
            ReviewField(label: t('requesterReply'), value: '${reply['note']}'),
          ReviewField(
            label: t('decisionDraft'),
            child: Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final d in const ['more_info', 'approve', 'decline'])
                  ChoiceChip(
                    key: ValueKey('access-decision-$d'),
                    label: Text(t('decision_$d')),
                    selected: _decision == d,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() => _decision = d),
                  ),
              ],
            ),
          ),
          ReviewField(
            label: t('currentScope'),
            value: t(
              'currentScopeText',
            ).replaceAll('{roles}', _roles(r.requesterRoles)),
          ),
          ReviewField(
            label: t('reviewReason'),
            child: LabelledField(
              label: t('reviewReason'),
              child: TextField(
                key: const ValueKey('access-note'),
                controller: _note,
                maxLength: 500,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: t('reviewReasonHint'),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              key: const ValueKey('access-decide'),
              onPressed: _saving ? null : _decide,
              child: Text(t('decideAndNotify')),
            ),
          ),
        ],
        sideTitle: t('teamLifecycle'),
        side: [
          ReviewField(
            label: t('invitationManagement'),
            value: t('invitationManagementText'),
          ),
          ReviewField(
            label: t('deactivateAssignment'),
            value: t('deactivateAssignmentText'),
          ),
          ReviewField(
            label: t('safetyBoundary'),
            value: t('safetyBoundaryText'),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(t('back')),
            ),
          ),
        ],
        below: [
          ReviewBanner(title: t('auditEvents'), text: t('auditEventsText')),
        ],
      ),
    );
  }
}

/// Pending access requests on the Team page (administrators only).
class AccessRequestsSection extends StatefulWidget {
  const AccessRequestsSection({
    super.key,
    required this.clinicId,
    this.clinicName = '',
    this.repository,
  });
  final String clinicId, clinicName;
  final AccessRequestsRepository? repository;

  @override
  State<AccessRequestsSection> createState() => _AccessRequestsSectionState();
}

class _AccessRequestsSectionState extends State<AccessRequestsSection> {
  late final AccessRequestsRepository _repo =
      widget.repository ?? AccessRequestsRepository(widget.clinicId);
  late final Stream<List<AccessRequest>> _pending = _repo.pending();

  @override
  Widget build(BuildContext context) => StreamBuilder<List<AccessRequest>>(
    stream: _pending,
    builder: (context, snapshot) {
      final items = snapshot.data ?? const <AccessRequest>[];
      if (items.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.lg),
        child: AppSection(
          title: '${accessText(context, 'pendingRequests')} (${items.length})',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final r in items)
                ListTile(
                  key: ValueKey('access-request-${r.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${r.requesterName.isEmpty ? accessText(context, 'staffMember') : r.requesterName} · ${accessTaskLabel(context, r.task)}',
                  ),
                  subtitle: Text(
                    r.detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<bool>(
                        builder: (_) => AccessReviewPage(
                          repository: _repo,
                          request: r,
                          clinicName: widget.clinicName,
                        ),
                      ),
                    ),
                    child: Text(accessText(context, 'review')),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// A staff member's own access requests, on their preferences page:
/// ask for more access, answer a question, or withdraw.
class MyAccessRequestsCard extends StatefulWidget {
  const MyAccessRequestsCard({
    super.key,
    required this.clinicId,
    required this.uid,
    this.repository,
  });
  final String clinicId, uid;
  final AccessRequestsRepository? repository;

  @override
  State<MyAccessRequestsCard> createState() => _MyAccessRequestsCardState();
}

class _MyAccessRequestsCardState extends State<MyAccessRequestsCard> {
  late final AccessRequestsRepository _repo =
      widget.repository ?? AccessRequestsRepository(widget.clinicId);
  late final Stream<List<AccessRequest>> _mine = _repo.mine(widget.uid);
  final _reply = TextEditingController();
  String? _replyOp;
  bool _saving = false;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  String t(String key) => accessText(context, key);

  Future<void> _guard(Future<void> Function() action) async {
    setState(() => _saving = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_failure(context, e))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    return StreamBuilder<List<AccessRequest>>(
      stream: _mine,
      builder: (context, snapshot) {
        final items = snapshot.data ?? const <AccessRequest>[];
        final latest = items.isEmpty ? null : items.first;
        final open = latest != null && latest.open;
        return AppSection(
          title: t('myAccessTitle'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t('myAccessIntro'), style: text.bodySmall),
              if (latest != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  '${accessTaskLabel(context, latest.task)} · ${accessStatusLabel(context, latest.status)}'
                  '${latest.createdAt == null ? '' : ' · ${DateFormat.yMMMd(locale).format(latest.createdAt!)}'}',
                  key: const ValueKey('my-access-status'),
                  style: text.titleSmall,
                ),
                if (latest.reviewNote.isNotEmpty)
                  Text(
                    '${t('adminNote')}: ${latest.reviewNote}',
                    style: text.bodySmall,
                  ),
                if (latest.status == 'approved')
                  Text(t('approvedForYou'), style: text.bodySmall),
                if (latest.status == 'needs_info') ...[
                  const SizedBox(height: AppSpacing.xs),
                  TextField(
                    key: const ValueKey('access-reply'),
                    controller: _reply,
                    maxLength: 500,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: t('yourAnswer'),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton(
                      onPressed: _saving
                          ? null
                          : () => _guard(() async {
                              if (_reply.text.trim().length < 3) return;
                              _replyOp ??= _repo.newOperationId();
                              await _repo.reply(
                                operationId: _replyOp!,
                                requestId: latest.id,
                                detail: _reply.text,
                              );
                              _reply.clear();
                              _replyOp = null;
                            }),
                      child: Text(t('sendAnswer')),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                children: [
                  if (!open)
                    OutlinedButton.icon(
                      key: const ValueKey('request-access'),
                      onPressed: _saving
                          ? null
                          : () => showAccessRequestDialog(
                              context,
                              repository: _repo,
                            ),
                      icon: const Icon(Icons.key_outlined, size: 18),
                      label: Text(t('requestAccess')),
                    ),
                  if (open)
                    TextButton(
                      onPressed: _saving
                          ? null
                          : () => _guard(() => _repo.withdraw(latest.id)),
                      child: Text(t('withdraw')),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The staff member's request: which task, and why their role falls short.
Future<bool> showAccessRequestDialog(
  BuildContext context, {
  required AccessRequestsRepository repository,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _AccessRequestDialog(repository: repository),
    ) ??
    false;

class _AccessRequestDialog extends StatefulWidget {
  const _AccessRequestDialog({required this.repository});
  final AccessRequestsRepository repository;

  @override
  State<_AccessRequestDialog> createState() => _AccessRequestDialogState();
}

class _AccessRequestDialogState extends State<_AccessRequestDialog> {
  final _detail = TextEditingController();
  late final String _op = widget.repository.newOperationId();
  String _task = accessTasks.first;
  bool _saving = false;
  String _error = '';

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  String t(String key) => accessText(context, key);

  Future<void> _send() async {
    if (_detail.text.trim().length < 10) {
      setState(() => _error = t('detailTooShort'));
      return;
    }
    setState(() {
      _saving = true;
      _error = '';
    });
    try {
      await widget.repository.request(
        operationId: _op,
        task: _task,
        detail: _detail.text,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _failure(context, e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(t('requestAccess')),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t('requestIntro'), style: text.bodySmall),
              const SizedBox(height: AppSpacing.md),
              Text(t('requestedTask'), style: text.labelMedium),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final task in accessTasks)
                    ChoiceChip(
                      key: ValueKey('access-task-$task'),
                      label: Text(accessTaskLabel(context, task)),
                      selected: _task == task,
                      onSelected: (_) => setState(() => _task = task),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const ValueKey('access-detail'),
                controller: _detail,
                maxLength: 500,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: t('whyNeeded'),
                  hintText: t('whyNeededHint'),
                ),
              ),
              if (_error.isNotEmpty)
                Text(
                  _error,
                  style: text.bodySmall?.copyWith(color: AppColors.danger),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(t('cancel')),
        ),
        FilledButton(
          key: const ValueKey('access-send'),
          onPressed: _saving ? null : _send,
          child: Text(t('send')),
        ),
      ],
    );
  }
}
