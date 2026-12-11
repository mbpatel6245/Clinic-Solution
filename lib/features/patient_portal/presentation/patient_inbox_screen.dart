import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/design/app_theme.dart';
import '../../../services/session_controller.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/patient_portal_repository.dart';
import 'patient_portal_sections.dart';
import 'portal_chat.dart';

/// Reception sees logistics only; clinicians and administrators see all.
bool portalLogisticsOnly(Set<AppRole> roles) => !roles.any(
  (r) => const {
    AppRole.platformOwner,
    AppRole.clinicAdmin,
    AppRole.branchManager,
    AppRole.doctor,
    AppRole.vaccinator,
  }.contains(r),
);

/// Clinic side of the patient portal: conversations and patient requests.
class PatientInboxScreen extends StatefulWidget {
  const PatientInboxScreen({super.key, this.repository});
  final PatientPortalRepository? repository;
  @override
  State<PatientInboxScreen> createState() => _PatientInboxScreenState();
}

class _PatientInboxScreenState extends State<PatientInboxScreen> {
  PatientPortalRepository? _repository;
  String _clinic = '';

  PatientPortalRepository _repo(String clinicId) {
    if (widget.repository != null) return widget.repository!;
    if (_repository == null || _clinic != clinicId) {
      _clinic = clinicId;
      _repository = PatientPortalRepository(clinicId);
    }
    return _repository!;
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<SessionController>();
    final repository = _repo(session.activeClinicId);
    final logisticsOnly = portalLogisticsOnly(session.roles);
    return DefaultTabController(
      length: 2,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TabBar(
            tabs: [
              Tab(text: portalText(context, 'conversations')),
              Tab(text: portalText(context, 'patientRequests')),
            ],
          ),
          if (logisticsOnly)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: Text(
                portalText(context, 'receptionScopeNote'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Expanded(
            child: TabBarView(
              children: [
                _Conversations(
                  repository: repository,
                  logisticsOnly: logisticsOnly,
                ),
                _Requests(repository: repository, logisticsOnly: logisticsOnly),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Conversations extends StatelessWidget {
  const _Conversations({required this.repository, required this.logisticsOnly});
  final PatientPortalRepository repository;
  final bool logisticsOnly;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    return StreamBuilder<List<PortalConversation>>(
      stream: repository.conversations(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text(portalText(context, 'loadError')));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = snapshot.data!;
        if (items.isEmpty) {
          return Center(child: Text(portalText(context, 'noConversations')));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(AppSpacing.md),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.xs),
          itemBuilder: (context, index) {
            final c = items[index];
            final name = c.patientName.isEmpty
                ? portalText(context, 'patient')
                : c.patientName;
            return Card(
              child: ListTile(
                leading: Badge(
                  isLabelVisible: c.unreadForStaff > 0,
                  label: Text('${c.unreadForStaff}'),
                  child: const Icon(Icons.person_outline),
                ),
                title: Text(name),
                subtitle: Text(
                  [
                    if (c.lastMessageAt != null)
                      DateFormat.MMMd(locale).add_jm().format(c.lastMessageAt!),
                    portalText(
                      context,
                      c.lastFromPatient ? 'awaitingReply' : 'replied',
                    ),
                    if (c.hasClinical) portalText(context, 'topicClinical'),
                  ].join(' · '),
                ),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PortalChatScreen(
                      repository: repository,
                      patientId: c.patientId,
                      title: name,
                      staff: true,
                      logisticsOnly: logisticsOnly,
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _Requests extends StatelessWidget {
  const _Requests({required this.repository, required this.logisticsOnly});
  final PatientPortalRepository repository;
  final bool logisticsOnly;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<PortalRequest>>(
    stream: repository.pendingRequests(logisticsOnly: logisticsOnly),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(child: Text(portalText(context, 'loadError')));
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      final items = snapshot.data!;
      if (items.isEmpty) {
        return Center(child: Text(portalText(context, 'noPendingRequests')));
      }
      return ListView.separated(
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, index) =>
            _RequestCard(repository: repository, request: items[index]),
      );
    },
  );
}

class _RequestCard extends StatefulWidget {
  const _RequestCard({required this.repository, required this.request});
  final PatientPortalRepository repository;
  final PortalRequest request;
  @override
  State<_RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends State<_RequestCard> {
  final _note = TextEditingController();
  final Map<bool, String> _operations = {};
  bool _saving = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _decide(bool approve) async {
    if (!approve && _note.text.trim().length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(portalText(context, 'declineNeedsNote'))),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.repository.review(
        operationId: _operations.putIfAbsent(
          approve,
          widget.repository.newOperationId,
        ),
        requestId: widget.request.id,
        approve: approve,
        note: _note.text,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(portalError(context, error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.request;
    final locale = Localizations.localeOf(context).toString();
    String when(DateTime? d) =>
        d == null ? '' : DateFormat.yMMMd(locale).add_jm().format(d);
    return AppSection(
      title: portalRequestTitle(context, r),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            r.patientName.isEmpty
                ? portalText(context, 'patient')
                : r.patientName,
          ),
          if (r.originalStart != null)
            Text(
              '${portalText(context, 'currentVisit')}: ${when(r.originalStart)}',
            ),
          if (r.proposedStart != null)
            Text(
              '${portalText(context, 'requestedTime')}: ${when(r.proposedStart)}',
            ),
          if (r.proposedValue.isNotEmpty)
            Text('${portalText(context, 'newValue')}: ${r.proposedValue}'),
          if (r.reason.isNotEmpty)
            Text('${portalText(context, 'reasonLabel')}: ${r.reason}'),
          if (r.kind == 'correction' && r.scope == 'clinical')
            Text(
              portalText(context, 'clinicalApproveHint'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _note,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: portalText(context, 'noteToPatient'),
            ),
          ),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              FilledButton(
                onPressed: _saving ? null : () => _decide(true),
                child: Text(portalText(context, 'approve')),
              ),
              OutlinedButton(
                onPressed: _saving ? null : () => _decide(false),
                child: Text(portalText(context, 'decline')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
