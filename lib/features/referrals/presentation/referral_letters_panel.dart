import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../../core/text/doctor_title.dart';
import '../../../core/auth/clinic_auth.dart';
import '../../../core/design/app_theme.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../data/datasources/prescription_print_settings.dart';
import '../../../l10n/ui_text.dart';
import '../../../services/firestore_services.dart';
import '../../../services/session_controller.dart';
import '../../../ui/widgets/app_design.dart';
import '../domain/referral_letter.dart';
import 'referral_letter_pdf.dart';

/// The Referrals tab on a patient's record: letters written for this
/// patient, a button to write a new one, and print for each letter.
class ReferralLettersPanel extends StatefulWidget {
  const ReferralLettersPanel({
    super.key,
    required this.patient,
    this.latestVisit,
  });
  final PatientModel patient;

  /// The latest visit, used to start the summary and medicines.
  final PrescriptionModel? latestVisit;

  @override
  State<ReferralLettersPanel> createState() => _ReferralLettersPanelState();
}

class _ReferralLettersPanelState extends State<ReferralLettersPanel> {
  late final Stream<List<ReferralLetter>> _letters = context
      .read<FirebaseFireStore>()
      .streamReferrals(widget.patient.id);

  void _snack(String key) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.tr('referral', key))));
  }

  Future<void> _write() => writeReferralLetter(
    context,
    patient: widget.patient,
    latestVisit: widget.latestVisit,
  );

  Future<void> _print(ReferralLetter letter) async {
    final service = context.read<FirebaseFireStore>();
    final language = Localizations.localeOf(context).languageCode;
    try {
      final clinic = await service.streamActiveClinic().first;
      final bytes = await ReferralLetterPdf.build(letter, clinic, language);
      await Printing.layoutPdf(
        name: 'referral-${letter.patient.fullName}.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (_) {
      _snack('printError');
    }
  }

  Future<void> _withdraw(ReferralLetter letter) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('referral', 'withdrawTitle')),
        content: Text(context.tr('referral', 'withdrawBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('referral', 'cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('referral', 'withdraw')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context.read<FirebaseFireStore>().withdrawReferral(letter.id);
    } catch (_) {
      _snack('saveError');
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = ClinicAuth.instance.currentUser?.uid ?? '';
    return StreamBuilder<List<ReferralLetter>>(
      stream: _letters,
      builder: (context, snapshot) => ReferralLettersView(
        letters: snapshot.data ?? const [],
        loading: !snapshot.hasData && !snapshot.hasError,
        hasError: snapshot.hasError,
        currentUserId: uid,
        onWrite: _write,
        onPrint: _print,
        onWithdraw: _withdraw,
      ),
    );
  }
}

/// Presentation only, so tests and reviews can render it without a store.
class ReferralLettersView extends StatelessWidget {
  const ReferralLettersView({
    super.key,
    required this.letters,
    this.loading = false,
    this.hasError = false,
    this.currentUserId = '',
    this.onWrite,
    this.onPrint,
    this.onWithdraw,
  });
  final List<ReferralLetter> letters;
  final bool loading, hasError;
  final String currentUserId;
  final VoidCallback? onWrite;
  final ValueChanged<ReferralLetter>? onPrint, onWithdraw;

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('referral', key);
    final locale = Localizations.localeOf(context).toString();
    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSection(
            title: t('heading'),
            trailing: onWrite == null
                ? null
                : FilledButton.icon(
                    key: const ValueKey('referral-write'),
                    onPressed: onWrite,
                    icon: const Icon(Icons.outgoing_mail, size: 18),
                    label: Text(t('write')),
                  ),
            child: Text(t('intro')),
          ),
          const SizedBox(height: AppSpacing.md),
          if (loading)
            const AppLoadingBar()
          else if (hasError)
            AppSection(child: Text(t('loadError')))
          else if (letters.isEmpty)
            AppSection(child: Text(t('empty')))
          else
            for (final letter in letters)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: AppSection(
                  title: [
                    letter.toName,
                    if (letter.toSpecialty.isNotEmpty) letter.toSpecialty,
                  ].join(' · '),
                  trailing: Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppStatusPill(
                        letter.withdrawn
                            ? t('withdrawn')
                            : t('urgency_${letter.urgency}'),
                        tone: letter.withdrawn
                            ? AppStatusTone.neutral
                            : letter.urgency == 'urgent'
                            ? AppStatusTone.danger
                            : letter.urgency == 'soon'
                            ? AppStatusTone.warning
                            : AppStatusTone.info,
                      ),
                      if (onPrint != null && !letter.withdrawn)
                        IconButton(
                          tooltip: t('print'),
                          icon: const Icon(Icons.print_outlined),
                          onPressed: () => onPrint!(letter),
                        ),
                      if (onWithdraw != null &&
                          !letter.withdrawn &&
                          letter.authorId == currentUserId)
                        IconButton(
                          tooltip: t('withdraw'),
                          icon: const Icon(Icons.block_outlined),
                          onPressed: () => onWithdraw!(letter),
                        ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (letter.toFacility.isNotEmpty) Text(letter.toFacility),
                      const SizedBox(height: 4),
                      Text(
                        letter.reason,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (letter.createdAt != null)
                            DateFormat.yMMMd(locale).format(letter.createdAt!),
                          if (letter.authorName.isNotEmpty)
                            doctorTitle(letter.authorName),
                        ].join(' · '),
                        style: const TextStyle(
                          color: AppColors.inkMuted,
                          fontSize: AppFontSize.label,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// Opens the referral form for the signed-in doctor and saves the letter.
/// [reason] fills in the reason, which the doctor can still change.
Future<void> writeReferralLetter(
  BuildContext context, {
  required PatientModel patient,
  PrescriptionModel? latestVisit,
  String reason = '',
}) async {
  final service = context.read<FirebaseFireStore>();
  final session = context.read<SessionController>();
  final clinic = service.activeClinicId;
  final uid = ClinicAuth.instance.currentUser?.uid ?? '';
  var settings = const PrescriptionPrintSettings();
  try {
    settings = await service.getPrescriptionPrintSettings();
  } catch (_) {
    // Prefill is a convenience only.
  }
  if (!context.mounted) return;
  final letter = await showReferralForm(
    context,
    patient: patient,
    authorId: uid,
    authorName: session.professionalName,
    qualifications: settings.qualifications,
    registration: settings.registration,
    latestVisit: latestVisit,
    reason: reason,
  );
  if (letter == null) return;
  var message = 'saved';
  try {
    if (service.activeClinicId != clinic) throw StateError('clinic changed');
    await service.createReferral(letter);
  } catch (_) {
    message = 'saveError';
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(context.tr('referral', message))));
}

/// The "Write referral letter" form. Returns the letter, or null if the
/// doctor cancels. Nothing is saved here.
Future<ReferralLetter?> showReferralForm(
  BuildContext context, {
  required PatientModel patient,
  required String authorId,
  required String authorName,
  String qualifications = '',
  String registration = '',
  PrescriptionModel? latestVisit,
  String reason = '',
}) => showDialog<ReferralLetter>(
  context: context,
  builder: (context) => _ReferralForm(
    patient: patient,
    authorId: authorId,
    authorName: authorName,
    qualifications: qualifications,
    registration: registration,
    latestVisit: latestVisit,
    reason: reason,
  ),
);

class _ReferralForm extends StatefulWidget {
  const _ReferralForm({
    required this.patient,
    required this.authorId,
    required this.authorName,
    required this.qualifications,
    required this.registration,
    this.latestVisit,
    this.reason = '',
  });
  final String reason;
  final PatientModel patient;
  final String authorId, authorName, qualifications, registration;
  final PrescriptionModel? latestVisit;
  @override
  State<_ReferralForm> createState() => _ReferralFormState();
}

class _ReferralFormState extends State<_ReferralForm> {
  final _form = GlobalKey<FormState>();
  late final _toName = TextEditingController();
  late final _specialty = TextEditingController();
  late final _facility = TextEditingController();
  late final _contact = TextEditingController();
  late final _reason = TextEditingController(text: widget.reason);
  late final _summary = TextEditingController(
    text: ReferralLetter.summaryFrom(widget.latestVisit),
  );
  late final _medicines = TextEditingController(
    text: ReferralLetter.medicinesFrom(widget.latestVisit),
  );
  late final _investigations = TextEditingController(
    text: widget.latestVisit?.investigation ?? '',
  );
  late final _author = TextEditingController(text: widget.authorName);
  late final _qualifications = TextEditingController(
    text: widget.qualifications,
  );
  late final _registration = TextEditingController(text: widget.registration);
  String _urgency = 'routine';

  @override
  void dispose() {
    for (final c in [
      _toName,
      _specialty,
      _facility,
      _contact,
      _reason,
      _summary,
      _medicines,
      _investigations,
      _author,
      _qualifications,
      _registration,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('referral', key);
    Widget field(
      TextEditingController c,
      String label, {
      int max = 160,
      int lines = 1,
      int min = 0,
      Key? key,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        key: key,
        controller: c,
        minLines: lines,
        maxLines: lines == 1 ? 1 : lines + 4,
        maxLength: max,
        decoration: InputDecoration(labelText: label, counterText: ''),
        validator: (v) {
          final length = (v ?? '').trim().length;
          if (length < min) return t('required');
          if (length > max) return t('tooLong');
          return null;
        },
      ),
    );
    return AlertDialog(
      title: Text('${t('write')} · ${widget.patient.fullName}'),
      content: SizedBox(
        width: 560,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                field(
                  _toName,
                  t('toName'),
                  min: 2,
                  key: const ValueKey('referral-to'),
                ),
                field(_specialty, t('toSpecialty'), max: 120),
                field(_facility, t('toFacility'), max: 200),
                field(_contact, t('toContact'), max: 200),
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: SegmentedButton<String>(
                    segments: [
                      for (final u in referralUrgencies)
                        ButtonSegment(value: u, label: Text(t('urgency_$u'))),
                    ],
                    selected: {_urgency},
                    onSelectionChanged: (v) =>
                        setState(() => _urgency = v.first),
                  ),
                ),
                field(
                  _reason,
                  t('reason'),
                  max: 2000,
                  lines: 3,
                  min: 5,
                  key: const ValueKey('referral-reason'),
                ),
                field(_summary, t('summary'), max: 4000, lines: 3),
                field(_medicines, t('medicines'), max: 2000, lines: 2),
                field(
                  _investigations,
                  t('investigations'),
                  max: 2000,
                  lines: 2,
                ),
                const Divider(),
                field(_author, t('author')),
                field(_qualifications, t('qualifications')),
                field(_registration, t('registration')),
                Text(
                  t('reviewHint'),
                  style: const TextStyle(
                    color: AppColors.inkMuted,
                    fontSize: AppFontSize.label,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('cancel')),
        ),
        FilledButton(
          key: const ValueKey('referral-issue'),
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(
              context,
              ReferralLetter(
                patient: widget.patient,
                toName: _toName.text,
                toSpecialty: _specialty.text,
                toFacility: _facility.text,
                toContact: _contact.text,
                urgency: _urgency,
                reason: _reason.text,
                summary: _summary.text,
                medicines: _medicines.text,
                investigations: _investigations.text,
                authorId: widget.authorId,
                authorName: _author.text,
                qualifications: _qualifications.text,
                registration: _registration.text,
              ),
            );
          },
          child: Text(t('issue')),
        ),
      ],
    );
  }
}
