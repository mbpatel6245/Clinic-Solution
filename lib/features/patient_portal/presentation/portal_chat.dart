import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../data/patient_portal_repository.dart';
import 'clinical_handoff_page.dart';
import '../../../ui/widgets/app_design.dart';

String portalText(BuildContext context, String key) =>
    context.tr('portal', key);

/// Plain-language reason for a failed portal command.
String portalError(BuildContext context, Object error) {
  if (error is! PortalFailure) return portalText(context, 'genericError');
  if (error.uncertain ||
      const {
        'unavailable',
        'unknown',
        'deadline-exceeded',
      }.contains(error.code)) {
    return portalText(context, 'offlineRetry');
  }
  return portalText(context, switch (error.code) {
    'resource-exhausted' => 'tooManyMessages',
    'permission-denied' || 'unauthenticated' => 'notAllowed',
    'already-exists' => 'alreadyHandled',
    'failed-precondition' => 'cannotChangeNow',
    'not-found' => 'notFound',
    'invalid-argument' => 'checkDetails',
    _ => 'genericError',
  });
}

String portalTopicLabel(BuildContext context, String topic) =>
    portalText(context, switch (topic) {
      'appointment' => 'topicAppointment',
      'billing' => 'topicBilling',
      'clinical' => 'topicClinical',
      _ => 'topicGeneral',
    });

/// Full-screen conversation between one patient and their clinic.
class PortalChatScreen extends StatelessWidget {
  const PortalChatScreen({
    super.key,
    required this.repository,
    required this.patientId,
    required this.title,
    this.staff = false,
    this.logisticsOnly = false,
  });
  final PatientPortalRepository repository;
  final String patientId, title;
  final bool staff, logisticsOnly;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: PortalChatView(
            repository: repository,
            patientId: patientId,
            patientName: title,
            staff: staff,
            logisticsOnly: logisticsOnly,
          ),
        ),
      ),
    ),
  );
}

class PortalChatView extends StatefulWidget {
  const PortalChatView({
    super.key,
    required this.repository,
    required this.patientId,
    this.patientName = '',
    this.staff = false,
    this.logisticsOnly = false,
  });
  final PatientPortalRepository repository;
  final String patientId, patientName;
  final bool staff, logisticsOnly;

  @override
  State<PortalChatView> createState() => _PortalChatViewState();
}

class _PortalChatViewState extends State<PortalChatView> {
  final _text = TextEditingController();
  late final Stream<List<PortalMessage>> _messages = widget.repository.messages(
    widget.patientId,
    logisticsOnly: widget.logisticsOnly,
  );
  late String _topic = widget.logisticsOnly ? 'appointment' : 'general';
  // One ID per composed message, kept across retries so a lost reply never
  // sends the message twice.
  String? _operationId;
  String _pendingText = '';
  bool _sending = false;
  int _seen = -1;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _markRead(int count) {
    // Before the first message there is no conversation to mark.
    if (count == 0 || count == _seen) return;
    _seen = count;
    unawaited(
      widget.repository
          .markRead(patientId: widget.staff ? widget.patientId : null)
          .catchError((Object _) {}),
    );
  }

  Future<void> _routeToDoctor(PortalMessage message) =>
      Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => ClinicalHandoffPage(
            repository: widget.repository,
            patientId: widget.patientId,
            patientName: widget.patientName.isEmpty
                ? portalText(context, 'patient')
                : widget.patientName,
            message: message,
          ),
        ),
      );

  Future<void> _send() async {
    final body = _text.text.trim();
    if (_sending || body.isEmpty) return;
    if (body != _pendingText) {
      _pendingText = body;
      _operationId = widget.repository.newOperationId();
    }
    setState(() => _sending = true);
    try {
      await widget.repository.sendMessage(
        operationId: _operationId!,
        topic: _topic,
        text: body,
        patientId: widget.staff ? widget.patientId : null,
      );
      _text.clear();
      _operationId = null;
      _pendingText = '';
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(portalError(context, error))));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final scheme = Theme.of(context).colorScheme;
    final topics = widget.logisticsOnly ? logisticsTopics : portalTopics;
    return Column(
      children: [
        if (!widget.staff)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              0,
            ),
            child: Text(
              portalText(context, 'notForEmergencies'),
              style: TextStyle(color: scheme.error),
            ),
          ),
        Expanded(
          child: StreamBuilder<List<PortalMessage>>(
            stream: _messages,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(child: Text(portalText(context, 'loadError')));
              }
              if (!snapshot.hasData) {
                return const Center(child: AppSpinner());
              }
              final items = snapshot.data!;
              _markRead(items.length);
              if (items.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Text(
                      portalText(
                        context,
                        widget.staff ? 'noMessagesStaff' : 'noMessagesYet',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }
              return ListView.builder(
                reverse: true,
                padding: const EdgeInsets.all(AppSpacing.md),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final m = items[items.length - 1 - index];
                  final mine = m.fromPatient != widget.staff;
                  return Align(
                    alignment: mine
                        ? AlignmentDirectional.centerEnd
                        : AlignmentDirectional.centerStart,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Card(
                        color: mine
                            ? scheme.primaryContainer
                            : scheme.surfaceContainerHighest,
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.sm + 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SelectionArea(child: Text(m.text)),
                              if (!widget.logisticsOnly &&
                                  m.handoffNote.isNotEmpty) ...[
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  '${portalText(context, 'handoffFrom')}'
                                  '${m.routedByName.isEmpty ? '' : ' ${m.routedByName}'}: '
                                  '${m.handoffNote}',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(fontStyle: FontStyle.italic),
                                ),
                              ],
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                [
                                  if (m.senderName.isNotEmpty) m.senderName,
                                  portalTopicLabel(context, m.topic),
                                  m.sentAt == null
                                      ? portalText(context, 'sending')
                                      : DateFormat.MMMd(
                                          locale,
                                        ).add_jm().format(m.sentAt!),
                                ].join(' · '),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              // Figma 61: a clinical question in a logistics
                              // thread goes to the clinicians, never answered
                              // by the front desk.
                              if (widget.staff &&
                                  m.fromPatient &&
                                  m.topic != 'clinical')
                                TextButton.icon(
                                  key: ValueKey('route-${m.id}'),
                                  onPressed: () => _routeToDoctor(m),
                                  icon: const Icon(
                                    Icons.medical_services_outlined,
                                    size: 16,
                                  ),
                                  label: Text(
                                    portalText(context, 'handoffRoute'),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              LabelledField(
                label: context.tr('a11y', 'topic'),
                child: DropdownButton<String>(
                  value: _topic,
                  items: [
                    for (final t in topics)
                      DropdownMenuItem(
                        value: t,
                        child: Text(portalTopicLabel(context, t)),
                      ),
                  ],
                  onChanged: _sending
                      ? null
                      : (v) => setState(() => _topic = v ?? _topic),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 220, maxWidth: 600),
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 2000,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    labelText: portalText(context, 'writeMessage'),
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: _sending ? null : _send,
                icon: _sending
                    ? const SizedBox.square(
                        dimension: 16,
                        child: AppSpinner(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_outlined),
                label: Text(portalText(context, 'send')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
