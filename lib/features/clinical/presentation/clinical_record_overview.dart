import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../domain/allergy_check.dart';

/// Figma "Doctor · Patient overview": health at a glance, medical history,
/// recent visits and current prescriptions, with allergy and follow-up on
/// the side. Only recorded values are shown; nothing is inferred.
class ClinicalRecordOverview extends StatelessWidget {
  const ClinicalRecordOverview({
    super.key,
    required this.patient,
    required this.visits,
    this.onPreview,
    this.onNewPrescription,
    this.onViewVisits,
    this.upcoming,
  });
  final PatientModel patient;

  /// Already filtered by immutable patient identity and sorted newest first.
  final List<PrescriptionModel> visits;
  final ValueChanged<PrescriptionModel>? onPreview;
  final VoidCallback? onNewPrescription;
  final VoidCallback? onViewVisits;

  /// The patient's next appointment, when the caller knows it.
  final AppointmentModel? upcoming;

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('record', key);
    final locale = Localizations.localeOf(context).toString();
    String date(DateTime? value) =>
        value == null ? '—' : DateFormat('d MMM y', locale).format(value);
    final latest = visits.firstOrNull;
    final latestWithVitals = visits
        .where((v) => v.vitals.trim().isNotEmpty)
        .firstOrNull;
    final vitals = parseVitals(latestWithVitals?.vitals ?? '');
    final diagnoses = <String, DateTime?>{};
    for (final v in visits.reversed) {
      for (final d in v.diagnoses.where((d) => d.trim().isNotEmpty)) {
        diagnoses.putIfAbsent(d.trim(), () => v.visitDate ?? v.createdAt);
      }
    }
    final medicines =
        latest?.medicines.where((m) => !m.isEmpty).toList() ?? const [];

    Widget heading(String title, {Widget? badge, Widget? action}) => Row(
      children: [
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppHeading(
                level: 2,
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: AppFontSize.title,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              ?badge,
            ],
          ),
        ),
        if (action != null) Flexible(child: action),
      ],
    );
    Widget link(String label, VoidCallback? onTap) => TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        label,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: AppFontSize.caption),
      ),
    );
    Widget panel(Widget child, {Color? color, Color? border}) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: color ?? Colors.white,
        border: Border.all(color: border ?? AppColors.line),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: child,
    );
    const muted10 = TextStyle(
      color: AppColors.inkMuted,
      fontSize: AppFontSize.micro,
    );

    final glance = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 4,
          children: [
            AppHeading(
              level: 2,
              child: Text(
                t('glance'),
                style: const TextStyle(
                  color: AppColors.ink,
                  fontSize: AppFontSize.title,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              latestWithVitals == null
                  ? t('noVitals')
                  : '${t('lastRecorded')} ${date(latestWithVitals.visitDate ?? latestWithVitals.createdAt)}',
              style: muted10,
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (vitals.isEmpty && latestWithVitals != null)
          panel(Text(latestWithVitals.vitals))
        else if (vitals.isNotEmpty)
          ResponsiveGrid(
            minimumItemWidth: 150,
            spacing: 12,
            children: [
              for (final v in vitals)
                _VitalCard(label: t(v.key), value: v.value, unit: v.unit),
            ],
          ),
      ],
    );

    final history = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(t('medicalHistory')),
          const SizedBox(height: 16),
          if (diagnoses.isEmpty)
            Text(t('noDiagnoses'), style: muted10)
          else
            for (final d in diagnoses.entries.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.key,
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: AppFontSize.label,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${t('firstRecorded')} ${date(d.value)}',
                      style: muted10,
                    ),
                  ],
                ),
              ),
        ],
      ),
    );

    final recent = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(
            t('recentVisits'),
            badge: AppStatusPill(
              '${visits.length} ${t('total')}',
              tone: AppStatusTone.neutral,
            ),
            action: onViewVisits == null
                ? null
                : link('${t('viewAllVisits')} →', onViewVisits),
          ),
          const SizedBox(height: 14),
          if (visits.isEmpty) Text(t('noVisits'), style: muted10),
          for (final (i, v) in visits.take(3).indexed) ...[
            if (i > 0) const Divider(height: 25),
            _VisitRow(
              visit: v,
              locale: locale,
              onPreview: onPreview == null ? null : () => onPreview!(v),
              title: v.diagnoses.where((d) => d.isNotEmpty).join(', ').isEmpty
                  ? (v.complaints.isEmpty ? t('visit') : v.complaints)
                  : v.diagnoses.where((d) => d.isNotEmpty).join(', '),
            ),
          ],
        ],
      ),
    );

    final prescriptions = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(
            t('currentPrescriptions'),
            badge: AppStatusPill(
              '${medicines.length} ${t('active')}',
              tone: AppStatusTone.neutral,
            ),
            action: onNewPrescription == null
                ? null
                : link('+ ${t('newPrescription')}', onNewPrescription),
          ),
          const SizedBox(height: 14),
          if (medicines.isEmpty)
            Text(t('noMedicines'), style: muted10)
          else
            _MedicineTable(
              medicines: medicines,
              prescribed: date(latest?.visitDate ?? latest?.createdAt),
              headings: (
                t('medication'),
                t('dosage'),
                t('instructions'),
                t('prescribed'),
              ),
            ),
        ],
      ),
    );

    final allergies = knownAllergies(patient.allergies);
    final allergy = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.shield_outlined,
                size: 17,
                color: allergies.isEmpty
                    ? AppColors.inkMuted
                    : AppColors.allergy,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  patient.allergies.isEmpty
                      ? t('allergiesNone')
                      : allergies.isEmpty
                      ? '${context.tr('revamp', 'allergies')}: '
                            '${context.tr('revamp', 'noneKnown')}'
                      : t('allergy'),
                  style: TextStyle(
                    color: allergies.isEmpty
                        ? AppColors.inkMuted
                        : AppColors.allergy,
                    fontSize: AppFontSize.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (allergies.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              allergies.join(', '),
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: AppFontSize.body,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
      color: allergies.isEmpty ? Colors.white : AppColors.allergySoft,
      border: allergies.isEmpty ? null : AppColors.allergyLine,
    );

    final followUp = latest?.followUpDate;
    final next = upcoming;
    final appointment = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  next != null ? t('upcomingAppointment') : t('followUp'),
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: AppFontSize.body,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Icon(
                Icons.calendar_month_outlined,
                size: 17,
                color: AppColors.primary,
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (next == null && followUp == null)
            Text(t('noFollowUp'), style: muted10)
          else
            _DateTile(
              date: next?.scheduledAt ?? followUp!,
              locale: locale,
              detail: next == null
                  ? t('followUpAdvised')
                  : [
                      DateFormat.jm(locale).format(next.scheduledAt),
                      if (next.practitionerName.isNotEmpty)
                        next.practitionerName,
                    ].join(' · '),
            ),
        ],
      ),
      color: AppColors.soft,
      border: AppColors.softLine,
    );

    final contact = panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(t('contact')),
          const SizedBox(height: 12),
          for (final (label, value) in [
            (t('phone'), patient.phone),
            (t('email'), patient.email ?? ''),
            (t('address'), patient.address),
          ])
            if (value.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppDetail(label: label, value: value),
              ),
        ],
      ),
    );

    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        glance,
        const SizedBox(height: 20),
        history,
        const SizedBox(height: 20),
        recent,
        const SizedBox(height: 20),
        prescriptions,
        const SizedBox(height: 12),
        Row(
          children: [
            const Icon(
              Icons.verified_user_outlined,
              size: 12,
              color: AppColors.inkMuted,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                t('confidential'),
                style: const TextStyle(
                  color: AppColors.inkMuted,
                  fontSize: AppFontSize.micro,
                ),
              ),
            ),
          ],
        ),
      ],
    );
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        appointment,
        const SizedBox(height: 20),
        allergy,
        const SizedBox(height: 20),
        contact,
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth >= 1000
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: main),
                const SizedBox(width: 24),
                SizedBox(width: 304, child: side),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [side, const SizedBox(height: 20), main],
            ),
    );
  }
}

/// A recorded vital sign read from the free-text vitals of a visit.
class VitalReading {
  const VitalReading(this.key, this.value, this.unit);
  final String key, value, unit;
}

/// Reads common vitals ("BP 128/82, Pulse 76, Wt 78.4 kg") from free text.
/// Anything it does not recognise stays in the visit's original text.
List<VitalReading> parseVitals(String text) {
  final found = <VitalReading>[];
  void match(String key, String unit, List<String> names, String value) {
    final pattern = RegExp(
      '(?:${names.join('|')})\\s*[:=\\-]?\\s*($value)',
      caseSensitive: false,
    );
    final m = pattern.firstMatch(text);
    if (m != null) found.add(VitalReading(key, m.group(1)!, unit));
  }

  match('bloodPressure', 'mmHg', [
    'bp',
    'blood pressure',
  ], r'\d{2,3}\s*/\s*\d{2,3}');
  match('heartRate', 'bpm', ['pulse', 'pr', 'hr', 'heart rate'], r'\d{2,3}');
  match('weight', 'kg', ['weight', 'wt'], r'\d{1,3}(?:\.\d+)?');
  match('spo2', '%', ['spo2', 'sp02', 'oxygen'], r'\d{2,3}');
  match('temperature', '°', ['temp', 'temperature', 't'], r'\d{2,3}(?:\.\d+)?');
  return found.take(4).toList();
}

class _VitalCard extends StatelessWidget {
  const _VitalCard({required this.label, required this.value, this.unit = ''});
  final String label, value, unit;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppColors.inkMuted,
              fontSize: AppFontSize.caption,
            ),
          ),
          const SizedBox(height: 10),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: value.replaceAll(' ', ''),
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: AppFontSize.headline,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: ' $unit',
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
}

class _VisitRow extends StatelessWidget {
  const _VisitRow({
    required this.visit,
    required this.locale,
    required this.title,
    this.onPreview,
  });
  final PrescriptionModel visit;
  final String locale, title;
  final VoidCallback? onPreview;
  @override
  Widget build(BuildContext context) {
    final when = visit.visitDate ?? visit.createdAt;
    return InkWell(
      onTap: onPreview,
      child: Row(
        children: [
          Container(
            width: 42,
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.canvas,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  when == null ? '—' : DateFormat('d', locale).format(when),
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: AppFontSize.title,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                Text(
                  when == null
                      ? ''
                      : DateFormat('MMM', locale).format(when).toUpperCase(),
                  style: const TextStyle(
                    color: AppColors.inkMuted,
                    fontSize: AppFontSize.micro,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: AppFontSize.label,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (visit.advice.isNotEmpty || visit.complaints.isNotEmpty)
                  Text(
                    visit.advice.isNotEmpty ? visit.advice : visit.complaints,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: AppFontSize.micro,
                    ),
                  ),
              ],
            ),
          ),
          if (onPreview != null)
            const Icon(
              Icons.chevron_right,
              size: 16,
              color: AppColors.inkMuted,
            ),
        ],
      ),
    );
  }
}

class _MedicineTable extends StatelessWidget {
  const _MedicineTable({
    required this.medicines,
    required this.prescribed,
    required this.headings,
  });
  final List<MedicineLine> medicines;
  final String prescribed;
  final (String, String, String, String) headings;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final narrow = box.maxWidth < 560;
      const head = TextStyle(
        color: AppColors.inkMuted,
        fontSize: AppFontSize.micro,
      );
      Widget name(MedicineLine m) => Row(
        children: [
          const Icon(
            Icons.medication_outlined,
            size: 16,
            color: AppColors.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.name,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: AppFontSize.label,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (m.dosage.isNotEmpty)
                  Text(
                    m.dosage,
                    style: const TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: AppFontSize.micro,
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!narrow)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.canvas,
                borderRadius: BorderRadius.circular(AppRadius.xs),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(headings.$1.toUpperCase(), style: head),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(headings.$2.toUpperCase(), style: head),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(headings.$3.toUpperCase(), style: head),
                  ),
                  SizedBox(
                    width: 94,
                    child: Text(headings.$4.toUpperCase(), style: head),
                  ),
                ],
              ),
            ),
          for (final m in medicines)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: narrow
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        name(m),
                        Padding(
                          padding: const EdgeInsets.only(left: 26, top: 4),
                          child: Text(
                            [
                              m.frequency,
                              m.duration,
                              m.instructions,
                            ].where((v) => v.isNotEmpty).join(' · '),
                            style: const TextStyle(
                              color: AppColors.inkMuted,
                              fontSize: AppFontSize.micro,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(flex: 3, child: name(m)),
                        Expanded(
                          flex: 2,
                          child: Text(
                            [
                              m.frequency,
                              m.duration,
                            ].where((v) => v.isNotEmpty).join(' · '),
                            style: const TextStyle(
                              color: AppColors.ink,
                              fontSize: AppFontSize.caption,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 3,
                          child: Text(
                            m.instructions,
                            style: const TextStyle(
                              color: AppColors.inkMuted,
                              fontSize: AppFontSize.micro,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 94,
                          child: Text(
                            prescribed,
                            style: const TextStyle(
                              color: AppColors.inkMuted,
                              fontSize: AppFontSize.micro,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
        ],
      );
    },
  );
}

class _DateTile extends StatelessWidget {
  const _DateTile({
    required this.date,
    required this.locale,
    required this.detail,
  });
  final DateTime date;
  final String locale, detail;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 52,
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              DateFormat('MMM', locale).format(date).toUpperCase(),
              style: const TextStyle(
                color: AppColors.primary,
                fontSize: AppFontSize.micro,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              DateFormat('dd', locale).format(date),
              style: const TextStyle(
                color: AppColors.primaryDark,
                fontSize: AppFontSize.headline,
                fontWeight: FontWeight.w600,
                height: 1.1,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              DateFormat('EEEE, d MMM', locale).format(date),
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: AppFontSize.body,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              detail,
              style: const TextStyle(
                color: AppColors.primaryDark,
                fontSize: AppFontSize.caption,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
