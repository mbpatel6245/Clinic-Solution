import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/text/doctor_title.dart';
import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/allergy_check.dart';
import 'clinical_components.dart';

/// A patient-facing summary of an in-memory snapshot. Private notes never enter
/// this widget. Review acknowledgements belong to this route and are not signed
/// record metadata. Firebase persistence remains with the existing editor.
class PrescriptionReview extends StatefulWidget {
  const PrescriptionReview({
    super.key,
    required this.record,
    required this.clinicName,
    this.signing = false,
    this.signed = false,
    this.busy = false,
    this.onConfirm,
    this.actions,
    this.notice,
  });
  final PrescriptionModel record;
  final String clinicName;
  final bool signing, signed, busy;
  final VoidCallback? onConfirm;
  final Widget? actions, notice;
  @override
  State<PrescriptionReview> createState() => _PrescriptionReviewState();
}

class _PrescriptionReviewState extends State<PrescriptionReview> {
  final _checked = <int>{};
  @override
  Widget build(BuildContext context) {
    final l = ClinicalLabels.of(context), s = AppLocalizations.of(context)!;
    String x(String key) => context.tr('rx', key);
    final r = widget.record;
    final locale = Localizations.localeOf(context).toString();
    String date(DateTime? value) => value == null
        ? l('noData')
        : DateFormat('d MMM y', locale).format(value);
    const label = TextStyle(
      color: AppColors.inkMuted,
      fontSize: AppFontSize.micro,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.3,
    );
    const value = TextStyle(
      color: AppColors.ink,
      fontSize: AppFontSize.label,
      fontWeight: FontWeight.w500,
      height: 1.4,
    );
    Widget field(String title, String body) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title.toUpperCase(), style: label),
        const SizedBox(height: 5),
        Text(body.trim().isEmpty ? l('noData') : body, style: value),
      ],
    );
    Widget row(List<Widget> children) => Wrap(
      spacing: 32,
      runSpacing: 16,
      children: [
        for (final child in children)
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 150, maxWidth: 260),
            child: child,
          ),
      ],
    );
    final clinician = doctorTitle(
      r.clinicalPrintContext['clinician_name']?.toString() ?? '',
    );
    final medicines = r.medicines.where((m) => !m.isEmpty).toList();
    final allergyMatches = widget.signed
        ? const <AllergyMatch>[]
        : checkAllergies(r.patient.allergies, medicines.map((m) => m.name));
    // Signing a medicine that touches an allergy needs one more tick.
    final checks = [
      l('identity'),
      l('medication'),
      l('plan'),
      if (widget.signing) l('signAck'),
      if (widget.signing && allergyMatches.isNotEmpty)
        context.tr('allergy', 'checked'),
    ];
    final summary = Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: AppColors.line),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 24,
              runSpacing: 12,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppHeading(
                      level: 1,
                      child: Text(
                        r.clinicalPrintContext['name']?.toString() ??
                            widget.clinicName,
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: AppFontSize.pageCompact,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (r.clinicalPrintContext['address']
                            ?.toString()
                            .isNotEmpty ==
                        true)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          r.clinicalPrintContext['address'].toString(),
                          style: const TextStyle(
                            color: AppColors.inkMuted,
                            fontSize: AppFontSize.micro,
                          ),
                        ),
                      ),
                  ],
                ),
                if (clinician.isNotEmpty)
                  Text(
                    clinician,
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: AppFontSize.body,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            const Divider(height: 40),
            row([
              field(
                x('patient'),
                [
                  r.patient.fullName,
                  if (r.patient.age != null) '${r.patient.age}',
                ].join(' · '),
              ),
              field(x('patientId'), r.patient.id),
              field(x('prescribedOn'), date(r.visitDate ?? r.createdAt)),
            ]),
            const SizedBox(height: 20),
            field(x('clinicalAssessment'), r.diagnoses.join(' · ')),
            if (r.complaints.trim().isNotEmpty) ...[
              const SizedBox(height: 16),
              field(s.chiefComplaints, r.complaints),
            ],
            if (r.vitals.trim().isNotEmpty) ...[
              const SizedBox(height: 16),
              field(s.vitals, r.vitals),
            ],
            if (r.investigation.trim().isNotEmpty) ...[
              const SizedBox(height: 16),
              field(s.investigation, r.investigation),
            ],
            const SizedBox(height: 20),
            ClinicalAllergyBanner(allergies: r.patient.allergies),
            if (allergyMatches.isNotEmpty) ...[
              const SizedBox(height: 12),
              ClinicalAllergyWarning(matches: allergyMatches),
            ],
            const SizedBox(height: 20),
            if (medicines.isEmpty)
              Text(l('noData'), style: value)
            else
              _MedicineTable(
                medicines: medicines,
                headings: (
                  x('medication'),
                  x('strength'),
                  x('dose'),
                  x('instructions'),
                ),
              ),
            const Divider(height: 36),
            field(x('adviceFollowUp'), r.advice),
            const SizedBox(height: 16),
            row([
              field(
                x('nextAppointment'),
                r.followUpDate == null ? '' : date(r.followUpDate),
              ),
              field(
                x('clinic'),
                r.clinicalPrintContext['name']?.toString() ?? widget.clinicName,
              ),
            ]),
            const Divider(height: 36),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (clinician.isNotEmpty)
                    Text(
                      clinician,
                      style: const TextStyle(
                        color: AppColors.primary,
                        fontSize: AppFontSize.bodyLarge,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  Text(
                    widget.signed ? x('signedOff') : x('awaitingSignoff'),
                    style: const TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: AppFontSize.micro,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final review = ClinicalCard(
      title: l(
        widget.signing
            ? 'finalReview'
            : widget.signed
            ? 'signedRecord'
            : 'review',
      ),
      icon: '4_18896_imgCircleCheck.svg',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppStatusPill(
              widget.signed
                  ? '${l('signedRecord')} · ${r.clinicalVersion}'
                  : l('draft'),
              tone: widget.signed
                  ? AppStatusTone.positive
                  : AppStatusTone.warning,
            ),
          ),
          const SizedBox(height: 12),
          if (!widget.signed)
            for (var i = 0; i < checks.length; i++)
              CheckboxListTile(
                key: ValueKey('clinical-review-$i'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                visualDensity: VisualDensity.compact,
                title: Text(
                  checks[i],
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: AppFontSize.label,
                  ),
                ),
                value: _checked.contains(i),
                onChanged: (value) => setState(() {
                  if (value == true) {
                    _checked.add(i);
                  } else {
                    _checked.remove(i);
                  }
                }),
              ),
          const SizedBox(height: 12),
          Text(
            l(widget.signing || widget.signed ? 'signHint' : 'saveHint'),
            style: const TextStyle(
              color: AppColors.inkMuted,
              fontSize: AppFontSize.caption,
            ),
          ),
          const SizedBox(height: 20),
          if (widget.notice != null) widget.notice!,
          if (!widget.signed && r.isBlank) ...[
            Text(
              x('emptyRecord'),
              key: const ValueKey('clinical-review-empty'),
              style: const TextStyle(color: AppColors.danger),
            ),
            const SizedBox(height: 8),
          ],
          if (!widget.signed)
            FilledButton.icon(
              key: const ValueKey('clinical-review-confirm'),
              onPressed:
                  !widget.busy && !r.isBlank && _checked.length == checks.length
                  ? widget.onConfirm ?? () => Navigator.pop(context, true)
                  : null,
              icon: const Icon(Icons.save_outlined),
              label: Text(widget.signing ? l('sign') : s.savePrescription),
            ),
          if (!widget.signed)
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(s.cancel),
            ),
          // Below the buttons, so that Sign does not move up and leave Cancel
          // under the finger when the last box is ticked.
          if (!widget.signed && !widget.busy && _checked.length < checks.length)
            Text(
              l('tickAll'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (widget.actions != null) widget.actions!,
        ],
      ),
    );
    return Theme(
      data: Theme.of(context),
      child: Scaffold(
        // The page heading names the screen, as in Figma.
        appBar: AppBar(),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1250),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppPageHeading(
                    title: l(
                      widget.signing
                          ? 'finalReview'
                          : widget.signed
                          ? 'signedRecord'
                          : 'review',
                    ),
                    introduction: [
                      if (r.diagnoses.isNotEmpty) r.diagnoses.join(' & '),
                      date(r.visitDate ?? r.createdAt),
                    ].join(' · '),
                  ),
                  const SizedBox(height: 20),
                  ClinicalPatientBanner(
                    patient: r.patient,
                    practitioner: clinician,
                    status: widget.signed
                        ? x('signedStatus')
                        : x('readyForReview'),
                  ),
                  const SizedBox(height: 20),
                  LayoutBuilder(
                    builder: (context, constraints) =>
                        constraints.maxWidth >= 1000
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: summary),
                              const SizedBox(width: 20),
                              SizedBox(width: 290, child: review),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              summary,
                              const SizedBox(height: 20),
                              review,
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MedicineTable extends StatelessWidget {
  const _MedicineTable({required this.medicines, required this.headings});
  final List<MedicineLine> medicines;
  final (String, String, String, String) headings;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const head = TextStyle(
        color: AppColors.inkMuted,
        fontSize: AppFontSize.micro,
      );
      const cell = TextStyle(
        color: AppColors.inkMuted,
        fontSize: AppFontSize.caption,
      );
      const name = TextStyle(
        color: AppColors.ink,
        fontSize: AppFontSize.label,
        fontWeight: FontWeight.w500,
      );
      if (box.maxWidth < 560) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final m in medicines)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: AppColors.line)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.name, style: name),
                    const SizedBox(height: 4),
                    Text(
                      [
                        m.dosage,
                        m.frequency,
                        m.duration,
                        m.instructions,
                      ].where((v) => v.isNotEmpty).join(' · '),
                      style: cell,
                    ),
                  ],
                ),
              ),
          ],
        );
      }
      Widget line(List<Widget> cells) => Row(
        children: [
          Expanded(flex: 3, child: cells[0]),
          Expanded(flex: 2, child: cells[1]),
          Expanded(flex: 3, child: cells[2]),
          Expanded(flex: 3, child: cells[3]),
        ],
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.canvas,
              borderRadius: BorderRadius.circular(AppRadius.xs),
            ),
            child: line([
              Text(headings.$1.toUpperCase(), style: head),
              Text(headings.$2.toUpperCase(), style: head),
              Text(headings.$3.toUpperCase(), style: head),
              Text(headings.$4.toUpperCase(), style: head),
            ]),
          ),
          for (final m in medicines)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.line)),
              ),
              child: line([
                Text(m.name, style: name),
                Text(m.dosage, style: cell),
                Text(
                  [
                    m.frequency,
                    m.duration,
                  ].where((v) => v.isNotEmpty).join(' · '),
                  style: cell,
                ),
                Text(m.instructions, style: cell),
              ]),
            ),
        ],
      );
    },
  );
}
