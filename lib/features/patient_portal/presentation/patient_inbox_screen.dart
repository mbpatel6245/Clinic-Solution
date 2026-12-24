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
import 'request_review_pages.dart';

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

/// Records-copy (admin) and billing requests are decided by clinic
/// administrators; accounts staff see billing in the Billing page.
bool portalOfficeQueues(Set<AppRole> roles) => roles.any(
  (r) => const {
    AppRole.platformOwner,
    AppRole.clinicAdmin,
    AppRole.branchManager,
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
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              0,
            ),
            child: AppPageHeading(
              title: portalText(context, 'inboxTitle'),
              introduction: portalText(context, 'inboxIntro'),
            ),
          ),
          const _EmergencyNotice(),
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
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
                _Requests(
                  repository: repository,
                  logisticsOnly: logisticsOnly,
                  office: portalOfficeQueues(session.roles),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmergencyNotice extends StatelessWidget {
  const _EmergencyNotice();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.all(AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.warningSoft,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.warning.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber_rounded, color: AppColors.warning),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  portalText(context, 'emergencyTitle'),
                  style: text.titleSmall,
                ),
                const SizedBox(height: 2),
                Text(
                  portalText(context, 'emergencyBody'),
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Conversations extends StatefulWidget {
  const _Conversations({required this.repository, required this.logisticsOnly});
  final PatientPortalRepository repository;
  final bool logisticsOnly;

  @override
  State<_Conversations> createState() => _ConversationsState();
}

class _ConversationsState extends State<_Conversations> {
  late Stream<List<PortalConversation>> _stream;
  String _query = '';
  bool _unreadOnly = false;
  String? _selected;

  @override
  void initState() {
    super.initState();
    _stream = widget.repository.conversations();
  }

  @override
  void didUpdateWidget(_Conversations oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _stream = widget.repository.conversations();
      _selected = null;
    }
  }

  String _name(PortalConversation c) =>
      c.patientName.isEmpty ? portalText(context, 'patient') : c.patientName;

  void _open(PortalConversation c, bool wide) {
    if (wide) {
      setState(() => _selected = c.patientId);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PortalChatScreen(
          repository: widget.repository,
          patientId: c.patientId,
          title: _name(c),
          staff: true,
          logisticsOnly: widget.logisticsOnly,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<PortalConversation>>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text(portalText(context, 'loadError')));
        }
        if (!snapshot.hasData) {
          return const Center(child: AppSpinner());
        }
        final all = snapshot.data!;
        if (all.isEmpty) {
          return Center(child: Text(portalText(context, 'noConversations')));
        }
        final query = _query.trim().toLowerCase();
        final items = [
          for (final c in all)
            if ((!_unreadOnly || c.unreadForStaff > 0) &&
                (query.isEmpty || _name(c).toLowerCase().contains(query)))
              c,
        ];
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final list = _ConversationList(
              items: items,
              unreadCount: all.where((c) => c.unreadForStaff > 0).length,
              total: all.length,
              unreadOnly: _unreadOnly,
              selected: wide ? _selected : null,
              name: _name,
              onQuery: (v) => setState(() => _query = v),
              onFilter: (v) => setState(() => _unreadOnly = v),
              onOpen: (c) => _open(c, wide),
            );
            if (!wide) return list;
            PortalConversation? current;
            for (final c in all) {
              if (c.patientId == _selected) current = c;
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 360, child: list),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      0,
                      AppSpacing.md,
                      AppSpacing.md,
                      AppSpacing.md,
                    ),
                    child: _ThreadPanel(
                      conversation: current,
                      title: current == null ? '' : _name(current),
                      repository: widget.repository,
                      logisticsOnly: widget.logisticsOnly,
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _ConversationList extends StatelessWidget {
  const _ConversationList({
    required this.items,
    required this.unreadCount,
    required this.total,
    required this.unreadOnly,
    required this.selected,
    required this.name,
    required this.onQuery,
    required this.onFilter,
    required this.onOpen,
  });
  final List<PortalConversation> items;
  final int unreadCount, total;
  final bool unreadOnly;
  final String? selected;
  final String Function(PortalConversation) name;
  final ValueChanged<String> onQuery;
  final ValueChanged<bool> onFilter;
  final ValueChanged<PortalConversation> onOpen;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: [
        AppHeading(
          level: 2,
          child: Text(
            portalText(context, 'assignedTitle'),
            style: text.titleMedium,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        TextField(
          onChanged: onQuery,
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: 20),
            labelText: portalText(context, 'searchPatients'),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            ChoiceChip(
              label: Text('${portalText(context, 'filterAll')} ($total)'),
              selected: !unreadOnly,
              onSelected: (_) => onFilter(false),
            ),
            ChoiceChip(
              label: Text(
                '${portalText(context, 'filterUnread')} ($unreadCount)',
              ),
              selected: unreadOnly,
              onSelected: (_) => onFilter(true),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Text(
              portalText(context, 'noMatches'),
              style: text.bodySmall,
            ),
          ),
        for (final c in items)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: _ConversationTile(
              conversation: c,
              name: name(c),
              selected: c.patientId == selected,
              when: c.lastMessageAt == null
                  ? ''
                  : DateFormat.MMMd(locale).add_jm().format(c.lastMessageAt!),
              onTap: () => onOpen(c),
            ),
          ),
      ],
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.conversation,
    required this.name,
    required this.selected,
    required this.when,
    required this.onTap,
  });
  final PortalConversation conversation;
  final String name, when;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = conversation;
    final text = Theme.of(context).textTheme;
    final unread = c.unreadForStaff > 0;
    return Material(
      color: selected ? AppColors.soft : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: selected ? AppColors.primary : AppColors.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: AppColors.softLine,
                foregroundColor: AppColors.primary,
                child: Text(
                  name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall?.copyWith(
                              fontWeight: unread
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                            ),
                          ),
                        ),
                        if (when.isNotEmpty)
                          Text(
                            when,
                            style: text.bodySmall?.copyWith(
                              color: AppColors.inkMuted,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        AppStatusPill(
                          portalText(
                            context,
                            c.lastFromPatient ? 'awaitingReply' : 'replied',
                          ),
                          tone: c.lastFromPatient
                              ? AppStatusTone.warning
                              : AppStatusTone.positive,
                        ),
                        if (c.hasClinical)
                          AppStatusPill(
                            portalText(context, 'topicClinical'),
                            tone: AppStatusTone.info,
                          ),
                        if (unread)
                          AppStatusPill(
                            '${c.unreadForStaff} ${portalText(context, 'unreadSuffix')}',
                            tone: AppStatusTone.danger,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThreadPanel extends StatelessWidget {
  const _ThreadPanel({
    required this.conversation,
    required this.title,
    required this.repository,
    required this.logisticsOnly,
  });
  final PortalConversation? conversation;
  final String title;
  final PatientPortalRepository repository;
  final bool logisticsOnly;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final c = conversation;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.line),
      ),
      child: c == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.forum_outlined,
                      size: 40,
                      color: AppColors.inkMuted,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      portalText(context, 'pickConversation'),
                      style: text.bodyMedium?.copyWith(
                        color: AppColors.inkMuted,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Row(
                    children: [
                      Expanded(child: Text(title, style: text.titleMedium)),
                      if (c.hasClinical)
                        AppStatusPill(
                          portalText(context, 'topicClinical'),
                          tone: AppStatusTone.info,
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: AppColors.line),
                Expanded(
                  child: PortalChatView(
                    key: ValueKey(c.patientId),
                    repository: repository,
                    patientId: c.patientId,
                    patientName: title,
                    staff: true,
                    logisticsOnly: logisticsOnly,
                  ),
                ),
              ],
            ),
    );
  }
}

class _Requests extends StatelessWidget {
  const _Requests({
    required this.repository,
    required this.logisticsOnly,
    required this.office,
  });
  final PatientPortalRepository repository;
  final bool logisticsOnly, office;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<PortalRequest>>(
    stream: repository.pendingRequests(logisticsOnly: logisticsOnly),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Center(child: Text(portalText(context, 'loadError')));
      }
      if (!snapshot.hasData) {
        return const Center(child: AppSpinner());
      }
      final items = snapshot.data!
          .where((r) => office || (r.scope != 'admin' && r.scope != 'billing'))
          .toList();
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

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.repository, required this.request});
  final PatientPortalRepository repository;
  final PortalRequest request;

  @override
  Widget build(BuildContext context) {
    final r = request;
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
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<bool>(
                  builder: (_) => StaffRequestReviewPage(
                    repository: repository,
                    request: r,
                  ),
                ),
              ),
              child: Text(reviewText(context, 'openReview')),
            ),
          ),
        ],
      ),
    );
  }
}

/// Figma 66: the billing review queue, shown on the Billing page to clinic
/// administrators and accounts staff.
class BillingRequestsSection extends StatefulWidget {
  const BillingRequestsSection({
    super.key,
    required this.clinicId,
    this.repository,
  });
  final String clinicId;
  final PatientPortalRepository? repository;

  @override
  State<BillingRequestsSection> createState() => _BillingRequestsSectionState();
}

class _BillingRequestsSectionState extends State<BillingRequestsSection> {
  late final PatientPortalRepository _repo =
      widget.repository ?? PatientPortalRepository(widget.clinicId);
  late final Stream<List<PortalRequest>> _pending = _repo.pendingRequests(
    scope: 'billing',
  );

  @override
  Widget build(BuildContext context) => StreamBuilder<List<PortalRequest>>(
    stream: _pending,
    builder: (context, snapshot) {
      final items = snapshot.data ?? const <PortalRequest>[];
      if (items.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        child: AppSection(
          title: reviewText(context, 'billingTitle'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final r in items)
                ListTile(
                  key: ValueKey('billing-request-${r.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    r.patientName.isEmpty
                        ? portalText(context, 'patient')
                        : r.patientName,
                  ),
                  subtitle: Text(
                    r.reason,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<bool>(
                        builder: (_) => StaffRequestReviewPage(
                          repository: _repo,
                          request: r,
                        ),
                      ),
                    ),
                    child: Text(reviewText(context, 'openReview')),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
