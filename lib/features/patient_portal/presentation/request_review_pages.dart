import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/review_flow.dart';
import '../data/patient_portal_repository.dart';
import 'patient_portal_sections.dart';
import 'portal_chat.dart';
import '../../../ui/widgets/app_design.dart';

/// Figma review flows for patient requests:
/// 58 staff reschedule review, 62 clinician correction review (and the
/// simpler cancel and contact correction reviews), 59 the patient's answer to
/// an offered time, 71 when that time was taken meanwhile, and 63 the
/// patient's view of a request and the clinic's response.

String reviewText(BuildContext context, String key) =>
    context.tr('review', key);

String _when(BuildContext context, DateTime? value) => value == null
    ? ''
    : DateFormat.yMMMEd(
        Localizations.localeOf(context).toString(),
      ).add_jm().format(value);

Widget _noteBox(BuildContext context, String label, String text) => ReviewField(
  label: reviewText(context, label),
  value: reviewText(context, text),
);

String _money(BuildContext context, double value) => NumberFormat.currency(
  locale: Localizations.localeOf(context).toString(),
  symbol: '₹',
  decimalDigits: value == value.roundToDouble() ? 0 : 2,
).format(value);

/// A short, readable reference for an invoice id.
String _invoiceLabel(String id) =>
    id.length > 8 ? 'INV-${id.substring(0, 8).toUpperCase()}' : 'INV-$id';

String _billingTypeKey(String type) => switch (type) {
  'refund' => 'billingTypeRefund',
  'correction' => 'billingTypeCorrection',
  _ => 'billingTypeQuestion',
};

Scaffold _shell(BuildContext context, String title, Widget body) =>
    Scaffold(backgroundColor: AppColors.canvas, appBar: AppBar(), body: body);

/// Staff side of a pending request (58, 62 and the simpler reviews).
class StaffRequestReviewPage extends StatefulWidget {
  const StaffRequestReviewPage({
    super.key,
    required this.repository,
    required this.request,
  });
  final PatientPortalRepository repository;
  final PortalRequest request;

  @override
  State<StaffRequestReviewPage> createState() => _StaffRequestReviewPageState();
}

class _StaffRequestReviewPageState extends State<StaffRequestReviewPage> {
  final _note = TextEditingController();
  final _amount = TextEditingController();
  final Map<String, String> _operations = {};
  late DateTime _offer;
  bool _saving = false;

  PortalRequest get _r => widget.request;
  bool get _clinical => _r.kind == 'correction' && _r.scope == 'clinical';
  bool get _dataCopy => _r.kind == 'data_copy';
  bool get _billing => _r.kind == 'billing_review';

  /// Records and billing answers always explain the outcome (server rule).
  bool get _explained => _dataCopy || _billing;

  @override
  void initState() {
    super.initState();
    final base =
        _r.proposedStart ??
        _r.originalStart ??
        DateTime.now().add(const Duration(days: 1));
    _offer = DateTime(base.year, base.month, base.day, base.hour, base.minute);
  }

  @override
  void dispose() {
    _note.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  /// [action] is approve, decline or offer.
  Future<void> _decide(String action) async {
    if ((action != 'approve' || _explained) && _note.text.trim().length < 3) {
      _say(reviewText(context, 'needsNote'));
      return;
    }
    final amountText = _amount.text.trim();
    final amount = amountText.isEmpty ? null : double.tryParse(amountText);
    if (_billing &&
        action == 'approve' &&
        amountText.isNotEmpty &&
        (amount == null || amount < 0 || amount > _r.invoicePaid)) {
      _say(reviewText(context, 'amountTooHigh'));
      return;
    }
    if (action == 'offer' && !_offer.isAfter(DateTime.now())) {
      _say(reviewText(context, 'offerInFuture'));
      return;
    }
    setState(() => _saving = true);
    final repo = widget.repository;
    final id = _operations.putIfAbsent(
      '$action-${_offer.toIso8601String()}',
      repo.newOperationId,
    );
    try {
      if (action == 'offer') {
        await repo.offer(
          operationId: id,
          requestId: _r.id,
          start: _offer,
          note: _note.text,
        );
      } else if (_billing) {
        await repo.reviewBilling(
          operationId: id,
          requestId: _r.id,
          approve: action == 'approve',
          note: _note.text,
          amount: action == 'approve' ? amount : null,
        );
      } else {
        await repo.review(
          operationId: id,
          requestId: _r.id,
          approve: action == 'approve',
          note: _note.text,
        );
      }
      if (!mounted) return;
      _say(
        reviewText(context, switch (action) {
          'offer' => 'offerSent',
          'approve' => 'approvedDone',
          _ => 'declinedDone',
        }),
      );
      Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) _say(portalError(context, error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickOffer() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _offer.isBefore(DateTime.now()) ? DateTime.now() : _offer,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_offer),
    );
    if (time == null || !mounted) return;
    // The server takes five-minute marks only.
    final minute = time.minute - time.minute % 5;
    setState(
      () =>
          _offer = DateTime(date.year, date.month, date.day, time.hour, minute),
    );
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => reviewText(context, key);
    final reschedule = _r.kind == 'reschedule';
    final cancel = _r.kind == 'cancel';
    final title = reschedule
        ? t('rescheduleTitle')
        : _dataCopy
        ? t('dataCopyTitle')
        : _billing
        ? t('billingTitle')
        : cancel
        ? t('cancelTitle')
        : _clinical
        ? t('clinicalTitle')
        : t('correctionTitle');
    final patient = _r.patientName.isEmpty
        ? portalText(context, 'patient')
        : _r.patientName;
    final noteField = ReviewField(
      label: t('messageToPatient'),
      child: LabelledField(
        label: t('messageToPatient'),
        child: TextField(
          key: const ValueKey('review-note'),
          controller: _note,
          maxLength: 500,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(
            isDense: true,
            hintText: t(reschedule ? 'offerNoteHint' : 'noteHint'),
          ),
        ),
      ),
    );
    final busy = _saving;
    final actions = Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        if (reschedule) ...[
          FilledButton(
            onPressed: busy ? null : () => _decide('offer'),
            child: Text(t('sendOffer')),
          ),
          OutlinedButton(
            onPressed: busy ? null : () => _decide('approve'),
            child: Text(t('approveRequested')),
          ),
        ] else
          FilledButton(
            onPressed: busy ? null : () => _decide('approve'),
            child: Text(
              t(
                cancel
                    ? 'approveCancel'
                    : _explained
                    ? 'recordDecision'
                    : _clinical
                    ? 'approveClinical'
                    : 'approveCorrection',
              ),
            ),
          ),
        TextButton(
          onPressed: busy ? null : () => _decide('decline'),
          child: Text(t('decline')),
        ),
      ],
    );

    final main = <Widget>[
      if (_r.originalStart != null)
        ReviewField(
          label: t('originalBooking'),
          value: _when(context, _r.originalStart),
        ),
      if (reschedule)
        ReviewField(
          label: t('patientPreference'),
          value: _when(context, _r.proposedStart),
        ),
      if (_r.kind == 'correction') ...[
        ReviewField(
          label: t('requestField'),
          value: portalFieldLabel(context, _r.field),
        ),
        ReviewField(label: t('requestText'), value: _r.proposedValue),
      ],
      if (_dataCopy) ...[
        ReviewField(label: t('requestType'), value: t('dataCopyType')),
        _noteBox(context, 'identityReview', 'identityReviewText'),
        ReviewField(label: t('requestedScope'), value: _r.proposedValue),
        _noteBox(context, 'fulfilmentRoute', 'fulfilmentRouteText'),
      ],
      if (_billing) ...[
        ReviewField(
          label: t('originalInvoice'),
          value: [
            _invoiceLabel(_r.invoiceId),
            '${t('invoiceTotal')} ${_money(context, _r.invoiceTotal)}',
            '${t('invoicePaid')} ${_money(context, _r.invoicePaid)}',
          ].join(' · '),
        ),
        ReviewField(
          label: t('requestType'),
          value: t(_billingTypeKey(_r.field)),
        ),
      ],
      if (_r.reason.isNotEmpty)
        ReviewField(label: t('reason'), value: _r.reason),
      if (_billing && _r.field != 'question')
        ReviewField(
          label: t('approvedAmount'),
          child: LabelledField(
            label: t('approvedAmount'),
            child: TextField(
              key: const ValueKey('review-amount'),
              controller: _amount,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: t(
                  'approvedAmountHint',
                ).replaceAll('{amount}', _money(context, _r.invoicePaid)),
              ),
            ),
          ),
        ),
      if (reschedule)
        ReviewField(
          label: t('offerTime'),
          child: Row(
            children: [
              Expanded(child: Text(_when(context, _offer))),
              TextButton.icon(
                key: const ValueKey('review-offer-time'),
                onPressed: busy ? null : _pickOffer,
                icon: const Icon(Icons.edit_calendar_outlined, size: 18),
                label: Text(t('change')),
              ),
            ],
          ),
        ),
      noteField,
      const SizedBox(height: AppSpacing.xs),
      actions,
    ];

    final side = <Widget>[
      if (reschedule) ...[
        _noteBox(context, 'availabilityCheck', 'availabilityCheckText'),
        _noteBox(context, 'noSilentReplacement', 'noSilentReplacementText'),
      ] else if (_clinical) ...[
        _noteBox(context, 'authorisation', 'authorisationText'),
        _noteBox(context, 'traceability', 'traceabilityText'),
      ] else if (_dataCopy) ...[
        _noteBox(context, 'noAutoErasure', 'noAutoErasureText'),
        _noteBox(context, 'auditMetadata', 'auditMetadataText'),
      ] else if (_billing) ...[
        _noteBox(context, 'policyReview', 'policyReviewText'),
        _noteBox(context, 'paymentVerification', 'paymentVerificationText'),
        _noteBox(context, 'refundDestination', 'refundDestinationText'),
      ] else ...[
        _noteBox(
          context,
          'whatChanges',
          cancel ? 'cancelChanges' : 'contactChanges',
        ),
      ],
      _noteBox(context, 'declineRule', 'declineRuleText'),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          onPressed: () => Navigator.of(context).maybePop(),
          child: Text(t('back')),
        ),
      ),
    ];

    return _shell(
      context,
      title,
      ReviewFlowPage(
        eyebrow: t(
          _clinical
              ? 'eyebrowDoctor'
              : _dataCopy
              ? 'eyebrowAdmin'
              : 'eyebrowStaff',
        ),
        title: title,
        subtitle: [
          patient,
          if (_r.createdAt != null)
            '${t('received')} ${_when(context, _r.createdAt)}',
        ].join(' · '),
        bannerTitle: t(
          reschedule
              ? 'rescheduleBanner'
              : _dataCopy
              ? 'dataCopyBanner'
              : _billing
              ? 'billingBanner'
              : _clinical
              ? 'clinicalBanner'
              : 'pendingBanner',
        ),
        bannerText: t(
          reschedule
              ? 'rescheduleBannerText'
              : _dataCopy
              ? 'dataCopyBannerText'
              : _billing
              ? 'billingBannerText'
              : _clinical
              ? 'clinicalBannerText'
              : 'pendingBannerText',
        ),
        mainTitle: t(
          reschedule
              ? 'requestAndAvailability'
              : _dataCopy
              ? 'requestProcessing'
              : _billing
              ? 'invoiceAndRequest'
              : 'requestDetails',
        ),
        main: main,
        sideTitle: t(
          _clinical
              ? 'beforeSigning'
              : _dataCopy
              ? 'retentionRequests'
              : _billing
              ? 'noAssumedEntitlement'
              : 'beforeSending',
        ),
        side: side,
      ),
    );
  }
}

/// The patient's view of one request: answer an offer (59, or 71 if the
/// offered time was taken meanwhile) or read the clinic's response (63).
class PatientRequestPage extends StatefulWidget {
  const PatientRequestPage({
    super.key,
    required this.repository,
    required this.request,
  });
  final PatientPortalRepository repository;
  final PortalRequest request;

  @override
  State<PatientRequestPage> createState() => _PatientRequestPageState();
}

class _PatientRequestPageState extends State<PatientRequestPage> {
  final Map<bool, String> _operations = {};
  bool _reviewed = false, _saving = false, _unavailable = false;
  String? _done;

  PortalRequest get _r => widget.request;

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _respond(bool accept) async {
    setState(() => _saving = true);
    try {
      await widget.repository.respondOffer(
        operationId: _operations.putIfAbsent(
          accept,
          widget.repository.newOperationId,
        ),
        requestId: _r.id,
        accept: accept,
      );
      if (mounted) {
        setState(() => _done = accept ? 'approved' : 'offer_declined');
      }
    } on PortalFailure catch (error) {
      if (!mounted) return;
      if (accept && error.code == 'already-exists') {
        setState(() => _unavailable = true);
      } else {
        _say(portalError(context, error));
      }
    } catch (error) {
      if (mounted) _say(portalError(context, error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _withdraw() async {
    setState(() => _saving = true);
    try {
      await widget.repository.withdraw(_r.id);
      if (mounted) setState(() => _done = 'withdrawn');
    } catch (error) {
      if (mounted) _say(portalError(context, error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _back(String label) => Align(
    alignment: Alignment.centerLeft,
    child: OutlinedButton(
      onPressed: () => Navigator.of(context).maybePop(),
      child: Text(reviewText(context, label)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final status = _done ?? _r.status;
    final offerOpen = status == 'offered';
    return offerOpen ? _offerPage() : _outcomePage(status);
  }

  /// Figma 59, or 71 once the offered time turns out to be taken.
  Widget _offerPage() {
    String t(String key) => reviewText(context, key);
    final title = t(_unavailable ? 'unavailableTitle' : 'offerTitle');
    return _shell(
      context,
      title,
      ReviewFlowPage(
        eyebrow: t('eyebrowPatient'),
        title: title,
        subtitle: portalRequestTitle(context, _r),
        bannerTitle: t(_unavailable ? 'unavailableBanner' : 'offerBanner'),
        bannerText: t(
          _unavailable ? 'unavailableBannerText' : 'offerBannerText',
        ),
        bannerTone: _unavailable ? ReviewTone.warning : ReviewTone.info,
        mainTitle: t(_unavailable ? 'chooseAnother' : 'yourOptions'),
        main: [
          ReviewField(
            label: t('currentVisit'),
            value: _when(context, _r.originalStart),
          ),
          ReviewField(
            label: t(_unavailable ? 'unavailableSelection' : 'offeredTime'),
            value: _when(context, _r.offeredStart),
          ),
          if (_r.reviewNote.isNotEmpty)
            ReviewField(label: t('clinicMessage'), value: _r.reviewNote),
          if (_unavailable)
            _noteBox(context, 'nextStep', 'unavailableNext')
          else ...[
            ReviewField(
              label: t('yourDecision'),
              child: Material(
                type: MaterialType.transparency,
                child: CheckboxListTile(
                  key: const ValueKey('offer-reviewed'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _reviewed,
                  onChanged: (v) => setState(() => _reviewed = v ?? false),
                  title: Text(t('offerReviewed')),
                ),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                onPressed: _reviewed && !_saving ? () => _respond(true) : null,
                child: Text(t('acceptOffer')),
              ),
            ),
          ],
        ],
        sideTitle: t('keepVisit'),
        side: [
          _noteBox(context, 'declineOffer', 'declineOfferText'),
          _noteBox(context, 'anotherTime', 'anotherTimeText'),
          _noteBox(context, 'costInfo', 'costInfoText'),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              key: const ValueKey('offer-decline'),
              onPressed: _saving ? null : () => _respond(false),
              child: Text(t('keepOriginal')),
            ),
          ),
        ],
      ),
    );
  }

  /// Figma 63: what the patient asked and what the clinic answered.
  Widget _outcomePage(String status) {
    String t(String key) => reviewText(context, key);
    final pending = status == 'pending';
    final asked = [
      portalRequestTitle(context, _r),
      if (_r.proposedStart != null) _when(context, _r.proposedStart),
      if (_r.proposedValue.isNotEmpty) _r.proposedValue,
    ].join(' · ');
    final billing = _r.kind == 'billing_review';
    final (bannerTitle, tone) = switch (status) {
      'approved' when billing => ('billingApproved', ReviewTone.positive),
      'declined' when billing => ('billingDeclined', ReviewTone.warning),
      'pending' when billing => ('billingPending', ReviewTone.info),
      'approved' => ('outcomeApproved', ReviewTone.positive),
      'declined' => ('outcomeDeclined', ReviewTone.warning),
      'offer_declined' => ('outcomeOfferDeclined', ReviewTone.info),
      'withdrawn' => ('outcomeWithdrawn', ReviewTone.info),
      _ => ('outcomePending', ReviewTone.info),
    };
    final history = [
      '${t('historySubmitted')} ${_when(context, _r.createdAt)}',
      if (_r.offeredStart != null) t('historyOffered'),
      portalStatusLabel(context, status),
    ].join(' → ');
    return _shell(
      context,
      t('outcomeTitle'),
      ReviewFlowPage(
        eyebrow: t('eyebrowPatient'),
        title: t('outcomeTitle'),
        subtitle: portalRequestTitle(context, _r),
        bannerTitle: t(bannerTitle),
        bannerText: t('${bannerTitle}Text'),
        bannerTone: tone,
        mainTitle: portalRequestTitle(context, _r),
        main: [
          ReviewField(label: t('youAsked'), value: asked),
          if (billing) ...[
            ReviewField(
              label: t('originalInvoice'),
              value: [
                _invoiceLabel(_r.invoiceId),
                '${t('invoiceTotal')} ${_money(context, _r.invoiceTotal)}',
                '${t('invoicePaid')} ${_money(context, _r.invoicePaid)}',
              ].join(' · '),
            ),
            ReviewField(
              label: t('requestType'),
              value: t(_billingTypeKey(_r.field)),
            ),
            if (status == 'approved' && _r.approvedAmount != null)
              ReviewField(
                label: t('approvedAmount'),
                value:
                    '${_money(context, _r.approvedAmount!)} · ${t('notYetRefunded')}',
              ),
          ],
          if (_r.reason.isNotEmpty)
            ReviewField(label: t('reason'), value: _r.reason),
          if (_r.offeredStart != null)
            ReviewField(
              label: t('offeredTime'),
              value: _when(context, _r.offeredStart),
            ),
          ReviewField(
            label: t('clinicResponse'),
            value: _r.reviewNote.isEmpty && pending
                ? t('noResponseYet')
                : _r.reviewNote,
          ),
          ReviewField(
            label: t('outcome'),
            value: portalStatusLabel(context, status),
          ),
          ReviewField(label: t('history'), value: history),
          if (pending)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: _saving ? null : _withdraw,
                child: Text(portalText(context, 'withdraw')),
              ),
            ),
        ],
        sideTitle: t('needHelp'),
        side: [
          if (billing)
            _noteBox(context, 'refundTiming', 'refundTimingText')
          else
            _noteBox(context, 'furtherQuestions', 'furtherQuestionsText'),
          _noteBox(context, 'privacy', 'privacyText'),
          _back('back'),
        ],
      ),
    );
  }
}
