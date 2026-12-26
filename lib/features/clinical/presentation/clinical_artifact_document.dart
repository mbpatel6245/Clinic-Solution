import 'package:flutter/material.dart';
import '../../../core/text/doctor_title.dart';
import '../../../core/design/app_theme.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';
import '../../../core/design/uvilo_theme.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../data/datasources/patient_intake.dart';
import '../domain/clinical_artifact.dart';
import 'clinical_artifact_labels.dart';
import 'clinical_components.dart';
import '../../../ui/widgets/app_design.dart';

class ClinicalArtifactIcon extends StatelessWidget {
  const ClinicalArtifactIcon(this.name, {super.key});
  final String name;
  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/figma/phase3/$name',
    width: name == '4_19096_imgDownload.svg' || name == '4_19096_imgShare2.svg'
        ? 16
        : 18,
    height: name == '4_19096_imgDownload.svg' || name == '4_19096_imgShare2.svg'
        ? 16
        : 18,
    excludeFromSemantics: true,
  );
}

String artifactCalendarDate(
  Object? value,
  String language, [
  String? timezone,
]) {
  if (value == null || value.toString().isEmpty) return '—';
  final date = DateTime.tryParse(value.toString());
  return date == null
      ? '—'
      : DateFormat.yMMMd(language).format(
          value.toString().length == 10
              ? date
              : timezone == null
              ? date.toLocal()
              : ClinicSchedule.local(
                  ClinicProfile(id: 'document', name: '', timezone: timezone),
                  date,
                ),
        );
}

/// The reference range as reported, or empty.
String artifactRange(Map<String, dynamic> row) => labRangeText(
  lower: row['lower'] as num?,
  upper: row['upper'] as num?,
  words: row['range_text']?.toString() ?? '',
);

/// "7.4", "95 mg/dL" or "Positive".
String artifactResult(Map<String, dynamic> row) =>
    '${row['value'] ?? row['text_result'] ?? ''} ${row['unit'] ?? ''}'.trim();
bool artifactOutside(Map<String, dynamic> row) {
  final value = row['value'], lower = row['lower'], upper = row['upper'];
  if (value is num) {
    return (lower is num && value < lower) || (upper is num && value > upper);
  }
  // "<0.01" is below a range that starts at 0.4; ">1000" is above one to 100.
  final limit = RegExp(
    r'^\s*([<>])\s*([\d.,]+)\s*$',
  ).firstMatch(row['text_result']?.toString() ?? '');
  final number = parseLabNumber(limit?.group(2));
  if (number == null) return false;
  return limit!.group(1) == '<'
      ? lower is num && number <= lower
      : upper is num && number >= upper;
}

/// Only the public record enters this widget. Draft inputs and private source
/// verification notes must never be rendered into a patient copy or PDF.
class ClinicalArtifactDocument extends StatelessWidget {
  const ClinicalArtifactDocument({super.key, required this.artifact});
  final ClinicalArtifact artifact;
  @override
  Widget build(BuildContext context) {
    final l = ArtifactLabels.of(context),
        c = ClinicalLabels.of(context),
        r = artifact.record;
    final clinic = Map<String, dynamic>.from(
      artifact.context['clinic'] as Map? ?? const {},
    );
    String calendar(Object? value) =>
        artifactCalendarDate(value, l.language, clinic['timezone']?.toString());
    Widget section(String label, String body) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(body.isEmpty ? c('noData') : body),
        ],
      ),
    );
    return ClinicalCard(
      title: artifact.title,
      icon: artifact.kind == ClinicalArtifactKind.carePlan
          ? '22_10739_imgShieldCheck.svg'
          : '4_19096_imgFileText.svg',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            clinic['name']?.toString() ?? '',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (clinic['address']?.toString().isNotEmpty == true)
            Text(clinic['address'].toString()),
          Text(
            doctorTitle(
              artifact.context['practitioner_name']?.toString() ?? '',
            ),
          ),
          Text(
            '${l('reference')}: ${artifact.id} · ${l('version')} ${artifact.version}',
          ),
          const Divider(height: 28),
          if (artifact.kind == ClinicalArtifactKind.labOrder) ...[
            section(
              l('tests'),
              (r['tests'] as List? ?? []).map((v) => '• $v').join('\n'),
            ),
            section(l('plannedDate'), calendar(r['planned_date'])),
            section(l('indication'), r['indication']?.toString() ?? ''),
            _ArtifactNotice(l('separateStatus')),
          ],
          if (artifact.kind == ClinicalArtifactKind.labResult) ...[
            section(l('source'), r['source_reference']?.toString() ?? ''),
            section(l('reportedDate'), calendar(r['reported_date'])),
            _ResultTable(
              rows: (r['observations'] as List? ?? [])
                  .map((v) => Map<String, dynamic>.from(v as Map))
                  .toList(),
            ),
            const SizedBox(height: 16),
            _ArtifactNotice(l('rangeHint')),
            const SizedBox(height: 16),
            section(l('reviewNote'), r['review']?.toString() ?? ''),
          ],
          if (artifact.kind == ClinicalArtifactKind.carePlan) ...[
            section(
              l('adviceTitle'),
              (r['instructions'] as List? ?? []).map((v) => '• $v').join('\n'),
            ),
            section(l('plannedReview'), calendar(r['follow_up_date'])),
            if (r['treatment_plan'] is Map) ...[
              section(
                l('planTitle'),
                r['treatment_plan']['name']?.toString() ?? '',
              ),
              for (final raw
                  in r['treatment_plan']['sittings'] as List? ?? const [])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    '${raw['name']} · ${calendar(raw['scheduled_at'])} · ${l(raw['completed'] == true ? 'recordedCompleted' : 'recordedPlanned')}',
                  ),
                ),
            ],
            const Divider(height: 28),
            Row(
              children: [
                const ClinicalArtifactIcon('22_10739_imgShieldCheck.svg'),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l('vaccines'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if ((r['vaccinations'] as List? ?? []).isEmpty)
              _ArtifactNotice(l('unknownHistory')),
            for (final raw in r['vaccinations'] as List? ?? const [])
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      raw['vaccine'].toString(),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      '${l('administered')}: ${calendar(raw['administered_at'])}',
                    ),
                    Text('${l('dose')}: ${raw['dose_number']}'),
                    if (raw['batch_number']?.toString().isNotEmpty == true)
                      Text('${l('batch')}: ${raw['batch_number']}'),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            _ArtifactNotice(l('noNewVaccination')),
          ],
        ],
      ),
    );
  }
}

class _ArtifactNotice extends StatelessWidget {
  const _ArtifactNotice(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: UviloTheme.soft,
      borderRadius: BorderRadius.circular(AppRadius.sm),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const ClinicalArtifactIcon('4_19096_imgInfo.svg'),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: UviloTheme.muted,
              fontSize: AppFontSize.body,
            ),
          ),
        ),
      ],
    ),
  );
}

class _ResultTable extends StatelessWidget {
  const _ResultTable({required this.rows});
  final List<Map<String, dynamic>> rows;
  @override
  Widget build(BuildContext context) {
    final l = ArtifactLabels.of(context);
    String text(Map<String, dynamic> r, String key) =>
        r[key]?.toString().trim() ?? '';
    // Rows keep the report's order; a heading shows where a section starts.
    bool starts(int i) =>
        text(rows[i], 'section') !=
        (i == 0 ? '' : text(rows[i - 1], 'section'));
    Widget flag(Map<String, dynamic> r) => artifactOutside(r)
        ? Align(
            alignment: Alignment.centerLeft,
            child: AppStatusPill(
              l('outsideRange'),
              tone: AppStatusTone.warning,
            ),
          )
        : const SizedBox.shrink();
    Widget cell(String text, {bool bold = false}) => Padding(
      padding: const EdgeInsets.all(10),
      child: Text(
        text,
        style: TextStyle(
          fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) => box.maxWidth >= 720
          ? Table(
              columnWidths: const {
                0: FlexColumnWidth(2),
                1: FlexColumnWidth(1.3),
                2: FlexColumnWidth(1.5),
                3: FlexColumnWidth(1.5),
              },
              border: const TableBorder(
                horizontalInside: BorderSide(color: UviloTheme.border),
              ),
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                TableRow(
                  decoration: const BoxDecoration(color: UviloTheme.canvas),
                  children: [
                    cell(l('analyte'), bold: true),
                    cell(l('result'), bold: true),
                    cell(l('referenceRange'), bold: true),
                    const SizedBox.shrink(),
                  ],
                ),
                for (final (i, row) in rows.indexed) ...[
                  if (starts(i))
                    TableRow(
                      children: [
                        cell(text(row, 'section'), bold: true),
                        for (var n = 0; n < 3; n++) const SizedBox.shrink(),
                      ],
                    ),
                  TableRow(
                    children: [
                      cell(
                        [
                          row['analyte'].toString(),
                          if (text(row, 'note').isNotEmpty) text(row, 'note'),
                        ].join('\n'),
                      ),
                      cell(artifactResult(row)),
                      cell(
                        artifactRange(row).isEmpty ? '—' : artifactRange(row),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: flag(row),
                      ),
                    ],
                  ),
                ],
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, row) in rows.indexed) ...[
                  if (starts(i) && text(row, 'section').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        text(row, 'section'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      border: Border.all(color: UviloTheme.border),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          row['analyte'].toString(),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(artifactResult(row)),
                        if (artifactRange(row).isNotEmpty)
                          Text('${l('referenceRange')}: ${artifactRange(row)}'),
                        if (text(row, 'note').isNotEmpty)
                          Text(text(row, 'note')),
                        flag(row),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
