import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/design/app_theme.dart';
import '../../../core/design/revamp_labels.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../data/datasources/patient_intake.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../../front_desk/presentation/front_desk_components.dart';
import '../../video_consult/presentation/video_buttons.dart';

/// Figma 19 · Doctor — My day. The doctor's own appointments for today,
/// the next checked-in patient and links to their clinical follow-ups.
class DoctorMyDay extends StatelessWidget {
  const DoctorMyDay({
    super.key,
    required this.appointments,
    required this.clinic,
    required this.available,
    required this.onOpen,
    this.doctorId = '',
    this.displayName = '',
    this.onStartConsultation,
    this.unavailable = const {},
    this.now,
  });

  final List<AppointmentModel> appointments;
  final ClinicProfile clinic;
  final Set<AppFeature> available;
  final ValueChanged<AppFeature> onOpen;

  /// Only this doctor's appointments are listed; unassigned ones too.
  final String doctorId;
  final String displayName;
  final ValueChanged<AppointmentModel>? onStartConsultation;
  final Set<String> unavailable;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('doctor', key);
    final status = RevampLabels.of(context);
    final day = now ?? DateTime.now();
    final rows = deskDay(appointments, clinic, day)
        .where(
          (a) =>
              doctorId.isEmpty ||
              a.practitionerId.isEmpty ||
              a.practitionerId == doctorId,
        )
        .where((a) => a.status != 'cancelled')
        .toList();
    final completed = rows.where((a) => a.status == 'completed').toList();
    final waiting = rows.where((a) => a.status == 'confirmed').toList()
      ..sort(
        (a, b) => (a.arrivalAt ?? a.scheduledAt).compareTo(
          b.arrivalAt ?? b.scheduledAt,
        ),
      );
    final upcoming = rows
        .where((a) => a.status == 'booked' || a.status == 'pending')
        .toList();
    final next = waiting.isEmpty ? null : waiting.first;
    final loadFailed = unavailable.contains('appointments');
    String time(DateTime v) => deskTime(context, clinic, v);
    final locale = Localizations.localeOf(context).toString();
    final dateLabel = DateFormat.MMMEd(
      locale,
    ).format(ClinicSchedule.local(clinic, day));

    Widget link(String label, VoidCallback? onTap) => TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Text(
        '$label →',
        style: const TextStyle(fontSize: AppFontSize.caption),
      ),
    );

    final metrics = AppMetricGrid(
      minimumItemWidth: 200,
      children: [
        AppMetricCard(
          label: t('appointmentsToday'),
          value: loadFailed ? '—' : '${rows.length}',
          caption: dateLabel,
        ),
        AppMetricCard(
          label: t('completed'),
          value: loadFailed ? '—' : '${completed.length}',
          caption: t('completedHint'),
        ),
        AppMetricCard(
          label: t('waiting'),
          value: loadFailed ? '—' : '${waiting.length}',
          caption: next == null
              ? t('nobodyWaiting')
              : '${t('next')}: ${next.patientName}',
        ),
        AppMetricCard(
          label: t('upcoming'),
          value: loadFailed ? '—' : '${upcoming.length}',
          caption: upcoming.isEmpty
              ? t('noneUpcoming')
              : upcoming.take(2).map((a) => time(a.scheduledAt)).join(' · '),
        ),
      ],
    );

    final nextPatient = next == null
        ? null
        : Card(
            key: const Key('doctor-next-patient'),
            color: AppColors.soft,
            child: Padding(
              padding: appPanelPadding(context),
              child: Wrap(
                spacing: AppSpacing.lg,
                runSpacing: AppSpacing.md,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: Colors.white,
                        child: Text(
                          _initials(next.patientName),
                          style: const TextStyle(
                            color: AppColors.primary,
                            fontSize: AppFontSize.titleLarge,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.lg),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              t('nextPatient').toUpperCase(),
                              style: const TextStyle(
                                color: AppColors.primary,
                                fontSize: AppFontSize.micro,
                              ),
                            ),
                            const SizedBox(height: 5),
                            AppHeading(
                              level: 2,
                              child: Text(
                                next.patientName,
                                style: const TextStyle(
                                  color: AppColors.ink,
                                  fontSize: AppFontSize.section,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              [
                                if (next.phone.isNotEmpty) next.phone,
                                time(next.scheduledAt),
                                if (next.reason.isNotEmpty) next.reason,
                                if (next.arrivalAt != null)
                                  '${t('checkedInAt')} ${time(next.arrivalAt!)}',
                              ].join(' · '),
                              style: const TextStyle(
                                color: AppColors.inkMuted,
                                fontSize: AppFontSize.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: AppSpacing.lg,
                    runSpacing: AppSpacing.md,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (waiting.length > 1)
                        Padding(
                          padding: EdgeInsets.zero,
                          child: SizedBox(
                            width: 215,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${t('alsoWaiting')}: ${waiting[1].patientName}',
                                  style: const TextStyle(
                                    color: AppColors.ink,
                                    fontSize: AppFontSize.caption,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  time(waiting[1].scheduledAt),
                                  style: const TextStyle(
                                    color: AppColors.inkMuted,
                                    fontSize: AppFontSize.caption,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (onStartConsultation != null)
                        FilledButton.icon(
                          key: const Key('doctor-start-consultation'),
                          onPressed: () => onStartConsultation!(next),
                          icon: const Icon(Icons.arrow_forward, size: 16),
                          label: Text(t('startConsultation')),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );

    final videoRows = rows.where(VideoJoinButton.shows).toList();
    final videoVisits = videoRows.isEmpty
        ? null
        : AppSection(
            key: const Key('doctor-video-visits'),
            title: context.tr('video', 'todayTitle'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final a in videoRows)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Wrap(
                      spacing: AppSpacing.lg,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${time(a.scheduledAt)} · ${a.patientName}',
                          style: const TextStyle(
                            color: AppColors.ink,
                            fontSize: AppFontSize.body,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        VideoJoinButton(
                          visit: a,
                          clinicId: clinic.id,
                          now: now,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );

    final schedule = AppSection(
      title: t('mySchedule'),
      trailing: available.contains(AppFeature.appointments)
          ? link(t('viewCalendar'), () => onOpen(AppFeature.appointments))
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              AppStatusPill('${t('all')} ${rows.length}'),
              if (displayName.isNotEmpty)
                AppStatusPill(displayName, tone: AppStatusTone.neutral),
              AppStatusPill(t('today'), tone: AppStatusTone.neutral),
            ],
          ),
          const SizedBox(height: 18),
          if (loadFailed)
            Text(status.text('loadError'))
          else if (rows.isEmpty)
            Text(t('noAppointments'))
          else
            _ScheduleTable(
              rows: rows,
              highlight: next?.id,
              time: time,
              statusLabel: (a) => _statusLabel(status, a.status),
              statusTone: _statusTone,
              headings: (t('time'), t('patient'), t('visit'), t('status')),
            ),
          const SizedBox(height: 12),
          Text(
            '${rows.length} ${t('assigned')} · ${clinic.name}',
            style: const TextStyle(
              color: AppColors.inkMuted,
              fontSize: AppFontSize.micro,
            ),
          ),
        ],
      ),
    );

    Widget task(
      IconData icon,
      String title,
      String body,
      String action,
      AppFeature feature,
    ) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.ink),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppColors.ink,
                  fontSize: AppFontSize.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                body,
                style: const TextStyle(
                  color: AppColors.inkMuted,
                  fontSize: AppFontSize.caption,
                ),
              ),
              if (available.contains(feature))
                link(action, () => onOpen(feature)),
            ],
          ),
        ),
      ],
    );

    final attention = <Widget>[
      if (available.contains(AppFeature.reception))
        task(
          Icons.how_to_reg_outlined,
          t('queueTitle'),
          waiting.isEmpty
              ? t('nobodyWaiting')
              : '${waiting.length} ${t('waitingCount')}',
          t('openQueue'),
          AppFeature.reception,
        ),
      if (available.contains(AppFeature.prescriptionList))
        task(
          Icons.edit_note_outlined,
          t('notesTitle'),
          t('notesBody'),
          t('openNotes'),
          AppFeature.prescriptionList,
        ),
      if (available.contains(AppFeature.laboratory))
        task(
          Icons.science_outlined,
          t('labTitle'),
          t('labBody'),
          t('openLab'),
          AppFeature.laboratory,
        ),
    ];

    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSection(
          title: t('attention'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, item) in attention.indexed) ...[
                if (i > 0) const Divider(height: 33),
                item,
              ],
            ],
          ),
        ),
        if (available.contains(AppFeature.patientInbox)) ...[
          const SizedBox(height: 20),
          AppSection(
            title: t('inbox'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t('inboxBody'),
                  style: const TextStyle(
                    color: AppColors.inkMuted,
                    fontSize: AppFontSize.label,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 18),
                OutlinedButton.icon(
                  onPressed: () => onOpen(AppFeature.patientInbox),
                  icon: const Icon(Icons.chat_bubble_outline, size: 16),
                  label: Text(t('openInbox')),
                ),
                const Divider(height: 37),
                Text(
                  t('inboxRouting'),
                  style: const TextStyle(
                    color: AppColors.inkMuted,
                    fontSize: AppFontSize.micro,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );

    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeading(
            title: t('heading'),
            introduction: displayName.isEmpty
                ? t('intro')
                : '$displayName · ${t('intro')}',
            actions: [
              if (available.contains(AppFeature.appointments))
                OutlinedButton.icon(
                  onPressed: () => onOpen(AppFeature.appointments),
                  icon: const Icon(Icons.calendar_month_outlined, size: 16),
                  label: Text(t('myAppointments')),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          metrics,
          if (nextPatient != null) ...[
            const SizedBox(height: AppSpacing.lg),
            nextPatient,
          ],
          if (videoVisits != null) ...[
            const SizedBox(height: AppSpacing.lg),
            videoVisits,
          ],
          const SizedBox(height: AppSpacing.lg),
          DeskColumns(main: schedule, side: side),
          const SizedBox(height: AppSpacing.lg),
          Text(
            t('footer'),
            style: const TextStyle(
              color: AppColors.inkMuted,
              fontSize: AppFontSize.micro,
            ),
          ),
        ],
      ),
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    return parts.take(2).map((p) => p.characters.first.toUpperCase()).join();
  }

  static String _statusLabel(RevampLabels l, String status) =>
      l.text(switch (status) {
        'booked' || 'pending' => 'scheduled',
        'confirmed' => 'live',
        'completed' => 'completed',
        'no_show' => 'noShow',
        _ => status,
      });

  static AppStatusTone _statusTone(AppointmentModel a) => switch (a.status) {
    'completed' => AppStatusTone.neutral,
    'confirmed' => AppStatusTone.positive,
    'no_show' => AppStatusTone.warning,
    _ => AppStatusTone.positive,
  };
}

class _ScheduleTable extends StatelessWidget {
  const _ScheduleTable({
    required this.rows,
    required this.highlight,
    required this.time,
    required this.statusLabel,
    required this.statusTone,
    required this.headings,
  });

  final List<AppointmentModel> rows;
  final String? highlight;
  final String Function(DateTime) time;
  final String Function(AppointmentModel) statusLabel;
  final AppStatusTone Function(AppointmentModel) statusTone;
  final (String, String, String, String) headings;

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(
      color: AppColors.inkMuted,
      fontSize: AppFontSize.micro,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final narrow =
            box.maxWidth < 560 ||
            MediaQuery.textScalerOf(context).scale(14) > 22;
        Widget patient(AppointmentModel a) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              a.patientName,
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: AppFontSize.label,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (a.phone.isNotEmpty)
              Text(
                a.phone,
                style: const TextStyle(
                  color: AppColors.inkMuted,
                  fontSize: AppFontSize.micro,
                ),
              ),
            if (a.isVideo) const VideoBadge(),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!narrow)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.canvas,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 78,
                      child: Text(headings.$1.toUpperCase(), style: head),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(headings.$2.toUpperCase(), style: head),
                    ),
                    const SizedBox(width: 16),
                    SizedBox(
                      width: 106,
                      child: Text(headings.$3.toUpperCase(), style: head),
                    ),
                    const SizedBox(width: 16),
                    SizedBox(
                      width: 100,
                      child: Text(headings.$4.toUpperCase(), style: head),
                    ),
                  ],
                ),
              ),
            for (final a in rows)
              Container(
                constraints: const BoxConstraints(minHeight: 65),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: a.id == highlight ? AppColors.soft : null,
                  border: const Border(
                    bottom: BorderSide(color: AppColors.line),
                  ),
                ),
                child: narrow
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            time(a.scheduledAt),
                            style: const TextStyle(
                              fontSize: AppFontSize.label,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 6),
                          patient(a),
                          const SizedBox(height: 6),
                          AppStatusPill(statusLabel(a), tone: statusTone(a)),
                        ],
                      )
                    : Row(
                        children: [
                          SizedBox(
                            width: 78,
                            child: Text(
                              time(a.scheduledAt),
                              style: const TextStyle(
                                color: AppColors.ink,
                                fontSize: AppFontSize.label,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(child: patient(a)),
                          const SizedBox(width: 16),
                          SizedBox(
                            width: 106,
                            child: Text(
                              a.reason,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.inkMuted,
                                fontSize: AppFontSize.caption,
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          SizedBox(
                            width: 100,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: AppStatusPill(
                                statusLabel(a),
                                tone: statusTone(a),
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
}
