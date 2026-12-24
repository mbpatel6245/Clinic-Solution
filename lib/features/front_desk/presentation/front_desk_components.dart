import 'package:flutter/material.dart';
import '../../../ui/widgets/app_design.dart';
import '../../../core/design/app_theme.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';
import '../../../core/design/uvilo_theme.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../data/datasources/patient_intake.dart';
import '../../../core/design/revamp_labels.dart';
import '../../../l10n/catalog/label_catalog.dart';

class DeskLabels {
  DeskLabels.of(BuildContext context)
    : language = Localizations.localeOf(context).languageCode;
  final String language;
  String call(String key) => LabelCatalog.text('desk', key, language);
}

class DeskIcon extends StatelessWidget {
  const DeskIcon(this.name, {super.key, this.size = 18, this.queue = false});
  final String name;
  final double size;
  final bool queue;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: SvgPicture.asset(
      'assets/figma/phase2/n${queue ? '12_4553' : '4_17763'}_$name.svg',
      excludeFromSemantics: true,
    ),
  );
}

List<AppointmentModel> deskDay(
  List<AppointmentModel> items,
  ClinicProfile clinic,
  DateTime now,
) =>
    items
        .where((a) => ClinicSchedule.sameDay(clinic, a.scheduledAt, now))
        .toList()
      ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
String deskTime(BuildContext context, ClinicProfile clinic, DateTime value) =>
    DateFormat.jm(
      Localizations.localeOf(context).toString(),
    ).format(ClinicSchedule.local(clinic, value));

class DeskPanel extends StatelessWidget {
  const DeskPanel({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.soft = false,
  });
  final String title;
  final Widget child;
  final Widget? trailing;
  final bool soft;
  @override
  Widget build(BuildContext context) => Card(
    color: soft ? UviloTheme.soft : Colors.white,
    child: Padding(
      padding: appPanelPadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              AppHeading(
                level: 2,
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: AppFontSize.title,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 18),
          child,
        ],
      ),
    ),
  );
}

class DeskMetrics extends StatelessWidget {
  const DeskMetrics({super.key, required this.values});
  final List<(String, String)> values;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final compact = AdaptiveTheme.isCompact(context);
      final gap = compact ? 8.0 : 16.0;
      final maxColumns = MediaQuery.textScalerOf(context).scale(14) > 22
          ? 1
          : box.maxWidth >= 700
          ? 4
          : box.maxWidth >= 600 || compact
          ? 2
          : 1;
      final columns = values.length < maxColumns ? values.length : maxColumns;
      final width = (box.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final value in values)
            SizedBox(
              width: width,
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(compact ? 12 : 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        value.$1,
                        maxLines: compact ? 2 : null,
                        overflow: compact ? TextOverflow.ellipsis : null,
                        style: const TextStyle(
                          fontSize: AppFontSize.label,
                          color: UviloTheme.muted,
                        ),
                      ),
                      SizedBox(height: compact ? 4 : 12),
                      Text(
                        value.$2,
                        style: TextStyle(
                          fontSize: compact
                              ? AppFontSize.pageCompact
                              : AppFontSize.page,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class DeskColumns extends StatelessWidget {
  const DeskColumns({super.key, required this.main, required this.side});
  final Widget main, side;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) =>
        box.maxWidth >= 1050 && MediaQuery.textScalerOf(context).scale(14) < 22
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: main),
              const SizedBox(width: 24),
              SizedBox(width: 340, child: side),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [main, const SizedBox(height: 24), side],
          ),
  );
}

class DeskAppointmentTable extends StatelessWidget {
  const DeskAppointmentTable({
    super.key,
    required this.items,
    required this.clinic,
    this.selectedId,
    this.onSelect,
    this.actions,
    this.tokens = const {},
  });
  final List<AppointmentModel> items;
  final ClinicProfile clinic;

  /// Today's waiting-room token numbers by appointment id.
  final Map<String, int> tokens;
  final String? selectedId;
  final ValueChanged<AppointmentModel>? onSelect;
  final Widget Function(AppointmentModel)? actions;
  @override
  Widget build(BuildContext context) {
    final l = DeskLabels.of(context), p = RevampLabels.of(context);
    Widget identity(AppointmentModel a, {bool withDoctor = false}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          a.patientName,
          style: const TextStyle(
            fontSize: AppFontSize.label,
            fontWeight: FontWeight.w500,
          ),
        ),
        Text(
          '${tokens[a.id] == null ? '' : '#${tokens[a.id]} · '}${a.phone.isEmpty ? '' : '${a.phone} · '}${a.arrivalAt == null ? l(a.status == 'confirmed' ? 'notRecorded' : 'notArrived') : deskTime(context, clinic, a.arrivalAt!)}',
          style: const TextStyle(
            fontSize: AppFontSize.caption,
            color: UviloTheme.muted,
          ),
        ),
        if (withDoctor && a.practitionerName.isNotEmpty)
          Text(
            a.practitionerName,
            style: const TextStyle(
              fontSize: AppFontSize.caption,
              color: UviloTheme.muted,
            ),
          ),
      ],
    );
    Widget badge(AppointmentModel a) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: a.status == 'confirmed' ? AppColors.infoSoft : UviloTheme.soft,
        borderRadius: BorderRadius.circular(AppRadius.xs),
      ),
      child: Text(
        p.text(
          a.status == 'booked' || a.status == 'pending'
              ? 'scheduled'
              : a.status == 'confirmed'
              ? 'live'
              : a.status == 'completed'
              ? 'completed'
              : a.status == 'no_show'
              ? 'noShow'
              : a.status,
        ),
        style: const TextStyle(
          fontSize: AppFontSize.caption,
          color: UviloTheme.primary,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 640 ||
            MediaQuery.textScalerOf(context).scale(14) > 22) {
          return Column(
            children: [
              for (final a in items)
                InkWell(
                  onTap: onSelect == null ? null : () => onSelect!(a),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: UviloTheme.border),
                      ),
                    ),
                    // Time beside the patient, like a phone agenda, rather
                    // than on its own line.
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 72,
                          child: Text(
                            deskTime(context, clinic, a.scheduledAt),
                            style: const TextStyle(
                              fontSize: AppFontSize.label,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              identity(a, withDoctor: true),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 12,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  badge(a),
                                  if (actions != null) actions!(a),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        }
        return Column(
          children: [
            Container(
              color: UviloTheme.canvas,
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  SizedBox(
                    width: 85,
                    child: Text(
                      l('time'),
                      style: const TextStyle(fontSize: AppFontSize.micro),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      l('patient'),
                      style: const TextStyle(fontSize: AppFontSize.micro),
                    ),
                  ),
                  SizedBox(
                    width: 125,
                    child: Text(
                      l('status'),
                      style: const TextStyle(fontSize: AppFontSize.micro),
                    ),
                  ),
                  if (actions == null)
                    SizedBox(
                      width: 140,
                      child: Text(
                        l('practitioner'),
                        style: const TextStyle(fontSize: AppFontSize.micro),
                      ),
                    ),
                  if (actions != null)
                    SizedBox(
                      width: 105,
                      child: Text(
                        l('action'),
                        style: const TextStyle(fontSize: AppFontSize.micro),
                      ),
                    ),
                ],
              ),
            ),
            for (final a in items)
              InkWell(
                onTap: onSelect == null ? null : () => onSelect!(a),
                child: Container(
                  color: selectedId == a.id ? UviloTheme.canvas : null,
                  padding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 12,
                  ),
                  child: Column(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 85,
                            child: Text(
                              deskTime(context, clinic, a.scheduledAt),
                              style: const TextStyle(
                                fontSize: AppFontSize.label,
                              ),
                            ),
                          ),
                          Expanded(child: identity(a)),
                          SizedBox(
                            width: 125,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: badge(a),
                            ),
                          ),
                          if (actions == null)
                            SizedBox(
                              width: 140,
                              child: Text(
                                a.practitionerName,
                                style: const TextStyle(
                                  fontSize: AppFontSize.label,
                                  color: UviloTheme.muted,
                                ),
                              ),
                            ),
                          if (actions != null)
                            SizedBox(width: 105, child: actions!(a)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Divider(height: 1),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
