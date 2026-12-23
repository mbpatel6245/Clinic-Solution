import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../ui/widgets/app_design.dart';
import '../../../ui/widgets/app_notifications_control.dart';
import '../../payments/presentation/payment_widgets.dart';
import '../data/patient_portal_repository.dart';
import 'portal_chat.dart';
import 'request_review_pages.dart';

String portalFieldLabel(BuildContext context, String field) =>
    portalText(context, switch (field) {
      'phone' => 'fieldPhone',
      'email' => 'fieldEmail',
      'address' => 'fieldAddress',
      'first_name' => 'fieldFirstName',
      'last_name' => 'fieldLastName',
      'date_of_birth' => 'fieldDateOfBirth',
      'gender' => 'fieldGender',
      _ => 'fieldClinicalRecord',
    });

String portalStatusLabel(BuildContext context, String status) =>
    portalText(context, switch (status) {
      'approved' => 'statusApproved',
      'declined' => 'statusDeclined',
      'withdrawn' => 'statusWithdrawn',
      'offered' => 'statusOffered',
      'offer_declined' => 'statusOfferDeclined',
      _ => 'statusPending',
    });

String portalRequestTitle(
  BuildContext context,
  PortalRequest r,
) => switch (r.kind) {
  'reschedule' => portalText(context, 'rescheduleRequest'),
  'cancel' => portalText(context, 'cancelRequest'),
  'data_copy' => context.tr('review', 'dataCopyRequest'),
  'billing_review' => context.tr('review', 'billingReviewRequest'),
  _ =>
    '${portalText(context, 'correctionRequest')}: ${portalFieldLabel(context, r.field)}',
};

String _when(BuildContext context, DateTime? value) => value == null
    ? ''
    : DateFormat.yMMMd(
        Localizations.localeOf(context).toString(),
      ).add_jm().format(value);

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Messages entry on the patient's home: unread count and a way in.
class PortalMessagesCard extends StatelessWidget {
  const PortalMessagesCard({
    super.key,
    required this.repository,
    required this.patientId,
    required this.clinicName,
  });
  final PatientPortalRepository repository;
  final String patientId, clinicName;

  @override
  Widget build(BuildContext context) => AppSection(
    title: portalText(context, 'messagesTitle'),
    child: StreamBuilder<PortalConversation?>(
      stream: repository.conversation(patientId),
      builder: (context, snapshot) {
        final unread = snapshot.data?.unreadForPatient ?? 0;
        return ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Badge(
            isLabelVisible: unread > 0,
            label: Text('$unread'),
            child: const Icon(Icons.chat_outlined),
          ),
          title: Text(clinicName),
          subtitle: Text(
            portalText(
              context,
              unread > 0 ? 'newRepliesWaiting' : 'askYourClinic',
            ),
          ),
          trailing: FilledButton.tonal(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PortalChatScreen(
                  repository: repository,
                  patientId: patientId,
                  title: clinicName,
                ),
              ),
            ),
            child: Text(portalText(context, 'openMessages')),
          ),
        );
      },
    ),
  );
}

bool portalVisitChangeable(AppointmentModel visit, DateTime now) =>
    const {'booked', 'pending', 'confirmed'}.contains(visit.status) &&
    visit.arrivalAt == null &&
    visit.scheduledAt.isAfter(now);

/// Ask the clinic to move or cancel a visit. The booking stays as it is
/// until the clinic accepts.
Future<void> showVisitChangeDialog(
  BuildContext context,
  PatientPortalRepository repository,
  AppointmentModel visit,
) => showDialog<void>(
  context: context,
  builder: (_) => _VisitChangeDialog(repository: repository, visit: visit),
);

class _VisitChangeDialog extends StatefulWidget {
  const _VisitChangeDialog({required this.repository, required this.visit});
  final PatientPortalRepository repository;
  final AppointmentModel visit;
  @override
  State<_VisitChangeDialog> createState() => _VisitChangeDialogState();
}

class _VisitChangeDialogState extends State<_VisitChangeDialog> {
  bool _cancel = false, _saving = false;
  DateTime? _start;
  final _reason = TextEditingController();
  late final String _operationId = widget.repository.newOperationId();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      initialDate: widget.visit.scheduledAt.isAfter(now)
          ? widget.visit.scheduledAt
          : now,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(widget.visit.scheduledAt),
    );
    if (time == null) return;
    final minute = (time.minute / 5).round() * 5;
    setState(
      () => _start = DateTime(day.year, day.month, day.day, time.hour, minute),
    );
  }

  Future<void> _submit() async {
    if (_reason.text.trim().length < 3) {
      _say(context, portalText(context, 'giveReason'));
      return;
    }
    if (!_cancel && (_start == null || !_start!.isAfter(DateTime.now()))) {
      _say(context, portalText(context, 'chooseNewTime'));
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.repository.requestChange(
        operationId: _operationId,
        appointmentId: widget.visit.id,
        cancel: _cancel,
        reason: _reason.text,
        start: _start,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      _say(context, portalText(context, 'requestSent'));
    } catch (error) {
      if (mounted) _say(context, portalError(context, error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(portalText(context, 'changeVisit')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${portalText(context, 'currentVisit')}: ${_when(context, widget.visit.scheduledAt)}',
          ),
          const SizedBox(height: AppSpacing.md),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                value: false,
                label: Text(portalText(context, 'reschedule')),
                icon: const Icon(Icons.schedule),
              ),
              ButtonSegment(
                value: true,
                label: Text(portalText(context, 'cancelVisit')),
                icon: const Icon(Icons.event_busy_outlined),
              ),
            ],
            selected: {_cancel},
            onSelectionChanged: _saving
                ? null
                : (v) => setState(() => _cancel = v.first),
          ),
          const SizedBox(height: AppSpacing.md),
          if (!_cancel)
            OutlinedButton.icon(
              onPressed: _saving ? null : _pick,
              icon: const Icon(Icons.event),
              label: Text(
                _start == null
                    ? portalText(context, 'chooseNewTime')
                    : _when(context, _start),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _reason,
            maxLength: 500,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: portalText(context, 'reasonLabel'),
            ),
          ),
          Text(
            portalText(context, 'bookingKeptUntilReview'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.of(context).pop(),
        child: Text(portalText(context, 'close')),
      ),
      FilledButton(
        onPressed: _saving ? null : _submit,
        child: Text(portalText(context, 'sendRequest')),
      ),
    ],
  );
}

/// The patient's own requests and their outcome.
class PortalRequestsSection extends StatelessWidget {
  const PortalRequestsSection({
    super.key,
    required this.repository,
    required this.patientId,
  });
  final PatientPortalRepository repository;
  final String patientId;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<PortalRequest>>(
    stream: repository.requestsForPatient(patientId),
    builder: (context, snapshot) {
      final items = snapshot.data ?? const <PortalRequest>[];
      return AppSection(
        title: portalText(context, 'myRequests'),
        child: items.isEmpty
            ? Text(portalText(context, 'noRequests'))
            : Column(
                children: [
                  for (final r in items.take(20))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => PatientRequestPage(
                            repository: repository,
                            request: r,
                          ),
                        ),
                      ),
                      leading: Icon(
                        r.offered
                            ? Icons.event_repeat
                            : r.pending
                            ? Icons.hourglass_top
                            : r.status == 'approved'
                            ? Icons.check_circle_outline
                            : Icons.remove_circle_outline,
                      ),
                      title: Text(portalRequestTitle(context, r)),
                      subtitle: Text(
                        [
                          portalStatusLabel(context, r.status),
                          if (r.offered && r.offeredStart != null)
                            '${reviewText(context, 'offeredTime')}: ${_when(context, r.offeredStart)}'
                          else if (r.proposedStart != null)
                            '${portalText(context, 'requestedTime')}: ${_when(context, r.proposedStart)}',
                          if (r.reviewNote.isNotEmpty) r.reviewNote,
                        ].join(' · '),
                      ),
                      trailing: r.offered
                          ? FilledButton.tonal(
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => PatientRequestPage(
                                    repository: repository,
                                    request: r,
                                  ),
                                ),
                              ),
                              child: Text(reviewText(context, 'reviewOffer')),
                            )
                          : r.pending
                          ? TextButton(
                              onPressed: () async {
                                try {
                                  await repository.withdraw(r.id);
                                } catch (error) {
                                  if (context.mounted) {
                                    _say(context, portalError(context, error));
                                  }
                                }
                              },
                              child: Text(portalText(context, 'withdraw')),
                            )
                          : null,
                    ),
                ],
              ),
      );
    },
  );
}

/// Contact consent and correction requests for one clinic.
class PortalProfileSection extends StatefulWidget {
  const PortalProfileSection({
    super.key,
    required this.repository,
    required this.patientId,
  });
  final PatientPortalRepository repository;
  final String patientId;
  @override
  State<PortalProfileSection> createState() => _PortalProfileSectionState();
}

class _PortalProfileSectionState extends State<PortalProfileSection> {
  late final Stream<PortalConsents> _stream = widget.repository.consents(
    widget.patientId,
  );
  PortalConsents? _draft;
  String? _operationId;
  bool _saving = false;

  Future<void> _save() async {
    final draft = _draft;
    if (draft == null) return;
    _operationId ??= widget.repository.newOperationId();
    setState(() => _saving = true);
    try {
      await widget.repository.updateConsent(_operationId!, draft);
      _operationId = null;
      if (mounted) {
        setState(() => _draft = null);
        _say(context, portalText(context, 'consentSaved'));
      }
    } catch (error) {
      if (mounted) _say(context, portalError(context, error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<PortalConsents>(
    stream: _stream,
    builder: (context, snapshot) {
      final saved = snapshot.data ?? const PortalConsents();
      final value = _draft ?? saved;
      void change(PortalConsents next) => setState(() {
        _draft = next;
        _operationId = null;
      });
      Widget toggle(String key, bool on, PortalConsents Function(bool) next) =>
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(portalText(context, key)),
            value: on,
            // Changing one before the saved choices arrive would save the
            // others as off.
            onChanged: _saving || !snapshot.hasData
                ? null
                : (v) => change(next(v)),
          );
      return AppSection(
        title: portalText(context, 'profileAndConsent'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(portalText(context, 'consentHint')),
            const SizedBox(height: AppSpacing.sm),
            Text(
              context.tr('push', 'title'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const AppNotificationsControl(),
            const SizedBox(height: AppSpacing.sm),
            if (snapshot.hasError) Text(portalError(context, snapshot.error!)),
            toggle('consentSms', value.sms, (v) => value.copyWith(sms: v)),
            toggle(
              'consentWhatsapp',
              value.whatsapp,
              (v) => value.copyWith(whatsapp: v),
            ),
            toggle(
              'consentEmail',
              value.email,
              (v) => value.copyWith(email: v),
            ),
            toggle(
              'consentShareRecords',
              value.shareRecords,
              (v) => value.copyWith(shareRecords: v),
            ),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                FilledButton(
                  onPressed: _draft == null || _saving ? null : _save,
                  child: Text(portalText(context, 'saveConsent')),
                ),
                OutlinedButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) =>
                        _CorrectionDialog(repository: widget.repository),
                  ),
                  icon: const Icon(Icons.edit_note),
                  label: Text(portalText(context, 'requestCorrection')),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class _CorrectionDialog extends StatefulWidget {
  const _CorrectionDialog({required this.repository});
  final PatientPortalRepository repository;
  @override
  State<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends State<_CorrectionDialog> {
  String _field = 'phone';
  final _value = TextEditingController(), _reason = TextEditingController();
  late final String _operationId = widget.repository.newOperationId();
  bool _saving = false;

  @override
  void dispose() {
    _value.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_value.text.trim().isEmpty) {
      _say(context, portalText(context, 'checkDetails'));
      return;
    }
    setState(() => _saving = true);
    try {
      await widget.repository.requestCorrection(
        operationId: _operationId,
        field: _field,
        proposedValue: _value.text,
        reason: _reason.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      _say(context, portalText(context, 'requestSent'));
    } catch (error) {
      if (mounted) _say(context, portalError(context, error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(portalText(context, 'requestCorrection')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _field,
            decoration: InputDecoration(
              labelText: portalText(context, 'whatNeedsCorrecting'),
            ),
            items: [
              for (final f in portalCorrectionFields)
                DropdownMenuItem(
                  value: f,
                  child: Text(portalFieldLabel(context, f)),
                ),
            ],
            onChanged: _saving
                ? null
                : (v) => setState(() => _field = v ?? _field),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _value,
            maxLength: 1000,
            maxLines: _field == 'clinical_record' ? 4 : 1,
            decoration: InputDecoration(
              labelText: portalText(
                context,
                _field == 'clinical_record' ? 'describeCorrection' : 'newValue',
              ),
            ),
          ),
          TextField(
            controller: _reason,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: portalText(context, 'reasonOptional'),
            ),
          ),
          Text(
            portalText(
              context,
              _field == 'clinical_record'
                  ? 'clinicalCorrectionHint'
                  : 'contactCorrectionHint',
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.of(context).pop(),
        child: Text(portalText(context, 'close')),
      ),
      FilledButton(
        onPressed: _saving ? null : _submit,
        child: Text(portalText(context, 'sendRequest')),
      ),
    ],
  );
}

/// Messages, requests and consent for the patient's selected clinic.
class PatientPortalClinicSections extends StatefulWidget {
  const PatientPortalClinicSections({
    super.key,
    required this.clinicId,
    required this.clinicName,
    required this.patientId,
  });
  final String clinicId, clinicName, patientId;
  @override
  State<PatientPortalClinicSections> createState() =>
      _PatientPortalClinicSectionsState();
}

class _PatientPortalClinicSectionsState
    extends State<PatientPortalClinicSections> {
  late final repository = PatientPortalRepository(widget.clinicId);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PortalMessagesCard(
        repository: repository,
        patientId: widget.patientId,
        clinicName: widget.clinicName,
      ),
      const SizedBox(height: AppSpacing.lg),
      PortalRequestsSection(
        repository: repository,
        patientId: widget.patientId,
      ),
      const SizedBox(height: AppSpacing.lg),
      PortalProfileSection(repository: repository, patientId: widget.patientId),
      const SizedBox(height: AppSpacing.lg),
      PortalInvoicesSection(
        clinicId: widget.clinicId,
        patientId: widget.patientId,
      ),
    ],
  );
}

/// "Change" action for one of the patient's own upcoming visits.
class PortalVisitChangeButton extends StatelessWidget {
  const PortalVisitChangeButton({super.key, required this.visit});
  final AppointmentModel visit;
  @override
  Widget build(BuildContext context) {
    if (visit.clinicId.isEmpty ||
        !portalVisitChangeable(visit, DateTime.now())) {
      return const SizedBox.shrink();
    }
    return TextButton(
      onPressed: () => showVisitChangeDialog(
        context,
        PatientPortalRepository(visit.clinicId),
        visit,
      ),
      child: Text(portalText(context, 'changeVisit')),
    );
  }
}
