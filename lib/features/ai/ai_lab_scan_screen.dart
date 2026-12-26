import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../../core/design/app_theme.dart';
import '../../data/datasources/clinical_models.dart';
import '../../l10n/ui_text.dart';
import '../../services/clinical_ai_service.dart';
import '../../ui/widgets/app_design.dart';
import '../../ui/widgets/review_flow.dart';
import '../clinical/domain/clinical_artifact.dart';
import '../clinical/presentation/clinical_components.dart';
import '../clinical/presentation/lab_ai_import.dart' show LabAiObservation;
import 'ai_access.dart';
import 'ai_report_button.dart';
import 'ai_sharing_consent.dart';

/// A picked report: its name and bytes.
typedef PickedReport = ({String name, Uint8List bytes});

/// Opens the system file picker. Tests replace it.
typedef ReportPicker = Future<PickedReport?> Function();

/// A lab result already on the patient's record, for duplicate checks.
typedef ExistingReport = ({String reference, DateTime? date});

Future<PickedReport?> pickReportFile() async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: aiReportMimeTypes.keys.toList(),
  );
  if (file == null) return null;
  return (name: file.name, bytes: await file.readAsBytes());
}

/// What the clinician confirmed: only these rows reach the lab result form,
/// where they still review and sign.
class LabScanResult {
  const LabScanResult({
    required this.rows,
    this.reportId = '',
    this.collectedOn,
    this.fileName = '',
  });
  final List<LabScanRow> rows;
  final String reportId, fileName;
  final DateTime? collectedOn;
}

class LabScanRow {
  LabScanRow({
    required String analyte,
    required String value,
    required String unit,
    required this.evidence,
    this.lower,
    this.upper,
    this.rangeText = '',
    this.section = '',
    this.uncertain = false,
  }) : analyte = TextEditingController(text: analyte),
       value = TextEditingController(text: value),
       unit = TextEditingController(text: unit);
  final TextEditingController analyte, value, unit;
  final String evidence, rangeText, section;
  final double? lower, upper;
  final bool uncertain;
  bool included = true, reviewed = false;

  bool get valid =>
      analyte.text.trim().isNotEmpty && value.text.trim().isNotEmpty;

  void dispose() {
    analyte.dispose();
    value.dispose();
    unit.dispose();
  }
}

/// Figma 25 "AI lab scan review": upload a PDF or photo of a lab report, let
/// AI read it, then check the patient match and every value before anything
/// reaches the lab result. Nothing is written to the record from here.
class AiLabScanScreen extends StatefulWidget {
  const AiLabScanScreen({
    super.key,
    required this.patient,
    required this.scan,
    this.pick = pickReportFile,
    this.existingReports,
    this.practitioner = '',
  });
  final PatientModel patient;
  final LabReportScanner scan;
  final ReportPicker pick;
  final Future<List<ExistingReport>> Function()? existingReports;
  final String practitioner;

  @override
  State<AiLabScanScreen> createState() => _AiLabScanScreenState();
}

class _AiLabScanScreenState extends State<AiLabScanScreen> {
  PickedReport? _file;
  String _mime = '';
  List<Uint8List> _pages = const [];
  final List<LabScanRow> _rows = [];
  Map<String, dynamic> _report = const {};
  int _dropped = 0;
  bool _textResults = false;
  bool _busy = false, _scanned = false, _matchChecked = false;
  bool _confirmed = false, _duplicateResolved = false;
  String _error = '';
  ExistingReport? _duplicate;

  String _t(String key) => context.tr('aiScan', key);

  @override
  void dispose() {
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _upload() async {
    if (!await ensureAiSharingConsent(context)) return;
    final picked = await widget.pick();
    if (picked == null || !mounted) return;
    final ext = picked.name.split('.').last.toLowerCase();
    final mime = aiReportMimeTypes[ext];
    if (mime == null || picked.bytes.isEmpty) {
      setState(() => _error = _t('errorType'));
      return;
    }
    if (picked.bytes.length > maxAiReportBytes) {
      setState(() => _error = _t('errorSize'));
      return;
    }
    for (final r in _rows) {
      r.dispose();
    }
    setState(() {
      _file = picked;
      _mime = mime;
      _pages = const [];
      _rows.clear();
      _report = const {};
      _dropped = 0;
      _scanned = false;
      _matchChecked = false;
      _confirmed = false;
      _duplicate = null;
      _duplicateResolved = false;
      _error = '';
      _busy = true;
    });
    if (mime == 'application/pdf') _renderPdf(picked.bytes);
    try {
      final draft = await widget.scan(picked.bytes, mime);
      if (!mounted || _file != picked) return;
      final rows = <LabScanRow>[
        for (final raw in draft['observations'] as List? ?? const [])
          if (raw is Map &&
              raw['analyte'] is String &&
              raw['unit'] is String &&
              LabAiObservation.resultOf(raw) != null)
            LabScanRow(
              analyte: raw['analyte'] as String,
              value: LabAiObservation.resultOf(raw)!,
              unit: raw['unit'] as String,
              evidence: '${raw['evidence'] ?? ''}',
              lower: (raw['lower'] as num?)?.toDouble(),
              upper: (raw['upper'] as num?)?.toDouble(),
              rangeText: '${raw['range_text'] ?? ''}',
              section: '${raw['section'] ?? ''}',
              uncertain: raw['uncertain'] == true,
            ),
      ];
      final report = Map<String, dynamic>.from(
        draft['report'] as Map? ?? const {},
      );
      ExistingReport? duplicate;
      final id = '${report['report_id'] ?? ''}'.trim().toLowerCase();
      if (id.isNotEmpty && widget.existingReports != null) {
        try {
          final existing = await widget.existingReports!();
          duplicate = existing
              .where((e) => e.reference.toLowerCase().contains(id))
              .firstOrNull;
        } catch (_) {
          // A failed duplicate check never blocks the review.
        }
      }
      if (!mounted) return;
      setState(() {
        _rows.addAll(rows);
        _report = report;
        _dropped = (draft['dropped'] as num?)?.toInt() ?? 0;
        _textResults = draft['textResults'] == true;
        _duplicate = duplicate;
        _scanned = true;
        if (rows.isEmpty) _error = _t('noResults');
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = context.tr('aiAssist', aiFailureKey(error)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _renderPdf(Uint8List bytes) async {
    try {
      final pages = <Uint8List>[];
      await for (final page in Printing.raster(
        bytes,
        pages: const [0, 1, 2],
        dpi: 72,
      )) {
        pages.add(await page.toPng());
      }
      if (mounted) setState(() => _pages = pages);
    } catch (_) {
      // The file card still shows; the preview is a convenience only.
    }
  }

  bool get _uncertainOpen =>
      _rows.any((r) => r.included && r.uncertain && !r.reviewed);

  bool get _canConfirm =>
      _scanned &&
      _matchChecked &&
      _confirmed &&
      !_uncertainOpen &&
      (_duplicate == null || _duplicateResolved) &&
      _rows.any((r) => r.included) &&
      _rows.where((r) => r.included).every((r) => r.valid);

  void _finish() {
    if (!_canConfirm) return;
    final date = DateTime.tryParse('${_report['collected_on'] ?? ''}');
    Navigator.of(context).pop(
      LabScanResult(
        rows: _rows.where((r) => r.included).toList(),
        reportId: '${_report['report_id'] ?? ''}'.trim(),
        collectedOn: date,
        fileName: _file?.name ?? '',
      ),
    );
  }

  bool _nameMatches() {
    final source = '${_report['patient_name'] ?? ''}'.toLowerCase();
    if (source.trim().isEmpty) return false;
    final mine = widget.patient.fullName.toLowerCase();
    final words = source.split(RegExp(r'[^\p{L}]+', unicode: true));
    return words.where((w) => w.length > 1).every((w) => mine.contains(w));
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: Text(_t('title'))),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 1000;
          final left = _sourceColumn(locale);
          final right = _reviewColumn(locale);
          return SingleChildScrollView(
            padding: EdgeInsets.all(
              constraints.maxWidth < 600 ? AppSpacing.md : AppSpacing.lg,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1400),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppPageHeading(
                      title: _t('title'),
                      introduction: _t('intro'),
                      actions: [
                        FilledButton.icon(
                          key: const ValueKey('ai-scan-upload'),
                          onPressed: _busy ? null : _upload,
                          icon: const Icon(Icons.upload_file_outlined),
                          label: Text(
                            _file == null ? _t('upload') : _t('replace'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      children: [
                        AppStatusPill(
                          context.tr('aiAssist', 'planBadge'),
                          tone: AppStatusTone.info,
                        ),
                        AppStatusPill(
                          _t('notSaved'),
                          tone: AppStatusTone.warning,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    ClinicalPatientBanner(
                      patient: widget.patient,
                      practitioner: widget.practitioner,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _Steps(
                      current: !_scanned
                          ? (_file == null ? 0 : 1)
                          : (_canConfirm ? 3 : 2),
                      labels: [
                        _t('step1'),
                        _t('step2'),
                        _t('step3'),
                        _t('step4'),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (_busy) ...[
                      const AppLoadingBar(),
                      const SizedBox(height: AppSpacing.xs),
                      Text(_t('reading')),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (_error.isNotEmpty) ...[
                      ReviewBanner(
                        title: _error,
                        text: _t('manualFallback'),
                        tone: ReviewTone.warning,
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(width: 400, child: left),
                          const SizedBox(width: AppSpacing.lg),
                          Expanded(child: right),
                        ],
                      )
                    else ...[
                      left,
                      const SizedBox(height: AppSpacing.md),
                      right,
                    ],
                    const SizedBox(height: AppSpacing.md),
                    _confirmation(),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _sourceColumn(String locale) {
    final file = _file;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClinicalCard(
          title: _t('source'),
          child: file == null
              ? Text(_t('noFile'), style: text.bodySmall)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${file.name} · ${_mime.split('/').last.toUpperCase()} · '
                      '${(file.bytes.length / 1024 / 1024).toStringAsFixed(1)} MB',
                      style: text.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    AppStatusPill(_t('authorisedUpload')),
                    const SizedBox(height: AppSpacing.md),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 520),
                      decoration: BoxDecoration(
                        color: AppColors.soft,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: _mime.startsWith('image/')
                          ? Image.memory(
                              file.bytes,
                              fit: BoxFit.contain,
                              errorBuilder: (_, _, _) => const SizedBox(
                                height: 120,
                                child: Center(
                                  child: Icon(Icons.broken_image_outlined),
                                ),
                              ),
                            )
                          : _pages.isEmpty
                          ? const SizedBox(
                              height: 120,
                              child: Center(
                                child: Icon(
                                  Icons.picture_as_pdf_outlined,
                                  size: 48,
                                  color: AppColors.primary,
                                ),
                              ),
                            )
                          : ListView(
                              shrinkWrap: true,
                              children: [
                                for (final p in _pages)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Image.memory(
                                      p,
                                      errorBuilder: (_, _, _) =>
                                          const SizedBox.shrink(),
                                    ),
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(_t('uploadNote'), style: text.bodySmall),
        if (_duplicate != null) ...[
          const SizedBox(height: AppSpacing.md),
          ReviewBanner(
            title: _t('duplicateTitle'),
            text: _t('duplicateText')
                .replaceAll('{reference}', _duplicate!.reference)
                .replaceAll(
                  '{date}',
                  _duplicate!.date == null
                      ? '-'
                      : DateFormat('d MMM y', locale).format(_duplicate!.date!),
                ),
            tone: ReviewTone.warning,
          ),
          CheckboxListTile(
            key: const ValueKey('ai-scan-duplicate'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _duplicateResolved,
            onChanged: (v) => setState(() => _duplicateResolved = v == true),
            title: Text(_t('duplicateResolved')),
          ),
        ],
      ],
    );
  }

  Widget _reviewColumn(String locale) {
    final text = Theme.of(context).textTheme;
    String reportValue(String key) {
      final v = '${_report[key] ?? ''}'.trim();
      return v.isEmpty ? _t('notFound') : v;
    }

    final date = DateTime.tryParse('${_report['collected_on'] ?? ''}');
    final uncertain = _rows.where((r) => r.included && r.uncertain).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClinicalCard(
          title: _t('matchTitle'),
          child: !_scanned
              ? Text(_t('matchWaiting'), style: text.bodySmall)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: AppSpacing.lg,
                      runSpacing: AppSpacing.sm,
                      children: [
                        for (final (label, value) in [
                          (_t('sourceIdentity'), reportValue('patient_name')),
                          (
                            _t('selectedRecord'),
                            '${widget.patient.fullName} · ${widget.patient.id}',
                          ),
                          (
                            _t('collectionDate'),
                            date == null
                                ? _t('notFound')
                                : DateFormat('d MMM y', locale).format(date),
                          ),
                          (_t('reportId'), reportValue('report_id')),
                        ])
                          SizedBox(
                            width: 240,
                            child: AppDetail(label: label, value: value),
                          ),
                      ],
                    ),
                    if (!_nameMatches()) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        _t('nameMismatch'),
                        style: text.bodySmall?.copyWith(
                          color: AppColors.warning,
                        ),
                      ),
                    ],
                    CheckboxListTile(
                      key: const ValueKey('ai-scan-match'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _matchChecked,
                      onChanged: (v) =>
                          setState(() => _matchChecked = v == true),
                      title: Text(_t('matchCheck')),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: AppSpacing.md),
        ClinicalCard(
          title: _t('resultsTitle'),
          trailing: _scanned ? AppStatusPill(_t('draftEditable')) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(_t('resultsHint'), style: text.bodySmall),
              if (_scanned && !_textResults) ...[
                const SizedBox(height: AppSpacing.xs),
                const AiNumbersOnlyNote(),
              ],
              if (_dropped > 0) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  _t('dropped').replaceAll('{count}', '$_dropped'),
                  style: text.bodySmall?.copyWith(color: AppColors.warning),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              for (final (i, row) in _rows.indexed) _resultRow(i, row),
            ],
          ),
        ),
        if (uncertain.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          ClinicalCard(
            title: _t('uncertainTitle'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(_t('uncertainHint'), style: text.bodySmall),
                for (final row in uncertain)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${row.analyte.text} · ${row.value.text} ${row.unit.text}',
                          style: text.titleSmall,
                        ),
                        if (row.evidence.isNotEmpty)
                          Text('“${row.evidence}”', style: text.bodySmall),
                        if (row.reviewed)
                          AppStatusPill(
                            _t('reviewed'),
                            tone: AppStatusTone.positive,
                          )
                        else ...[
                          OutlinedButton(
                            onPressed: row.valid
                                ? () => setState(() => row.reviewed = true)
                                : null,
                            child: Text(_t('markReviewed')),
                          ),
                          OutlinedButton(
                            onPressed: () =>
                                setState(() => row.included = false),
                            child: Text(_t('flagUnreadable')),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _resultRow(int index, LabScanRow row) {
    final range = labRangeText(
      lower: row.lower,
      upper: row.upper,
      words: row.rangeText,
    );
    InputDecoration deco(String label) =>
        InputDecoration(labelText: label, isDense: true);
    return Container(
      key: ValueKey('ai-scan-row-$index'),
      margin: const EdgeInsets.only(bottom: AppSpacing.xs),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: row.uncertain && !row.reviewed && row.included
            ? AppColors.warningSoft
            : Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.softLine),
      ),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Checkbox(
            value: row.included,
            semanticLabel: row.analyte.text,
            onChanged: (v) => setState(() => row.included = v == true),
          ),
          SizedBox(
            width: 200,
            child: TextField(
              controller: row.analyte,
              enabled: row.included,
              decoration: deco(_t('investigation')),
              onChanged: (_) => setState(() {}),
            ),
          ),
          SizedBox(
            width: 140,
            child: TextField(
              controller: row.value,
              enabled: row.included,
              decoration: deco(_t('value')),
              onChanged: (_) => setState(() {}),
            ),
          ),
          SizedBox(
            width: 90,
            child: TextField(
              controller: row.unit,
              enabled: row.included,
              decoration: deco(_t('unit')),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (range.isNotEmpty) Text(range),
          if (row.section.isNotEmpty) AppStatusPill(row.section),
          Tooltip(
            message: row.evidence,
            child: Text(
              row.uncertain && !row.reviewed
                  ? _t('needsReview')
                  : _t('compareSource'),
              style: TextStyle(
                fontSize: AppFontSize.label,
                color: row.uncertain && !row.reviewed
                    ? AppColors.warning
                    : AppColors.inkMuted,
              ),
            ),
          ),
          if (row.included && !row.valid)
            Text(
              _t('invalidRow'),
              style: const TextStyle(
                fontSize: AppFontSize.label,
                color: AppColors.danger,
              ),
            ),
        ],
      ),
    );
  }

  Widget _confirmation() {
    final text = Theme.of(context).textTheme;
    final count = _rows.where((r) => r.included).length;
    return ClinicalCard(
      title: _t('confirmTitle'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CheckboxListTile(
            key: const ValueKey('ai-scan-confirm'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _confirmed,
            onChanged: _scanned
                ? (v) => setState(() => _confirmed = v == true)
                : null,
            title: Text(_t('confirmCheck').replaceAll('{count}', '$count')),
          ),
          Text(_t('confirmNote'), style: text.bodySmall),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.end,
            children: [
              if (_scanned) const AiReportButton(task: 'lab_document'),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(_t('discard')),
              ),
              FilledButton(
                key: const ValueKey('ai-scan-finish'),
                onPressed: _canConfirm ? _finish : null,
                child: Text(_t('confirmAdd')),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(_t('auditNote'), style: text.bodySmall),
        ],
      ),
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.current, required this.labels});
  final int current;
  final List<String> labels;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.md,
      vertical: AppSpacing.sm,
    ),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      border: Border.all(color: AppColors.line),
    ),
    child: Wrap(
      spacing: AppSpacing.xl,
      runSpacing: AppSpacing.xs,
      children: [
        for (final (i, label) in labels.indexed)
          Text(
            i < current ? '✓ $label' : '${i + 1}  $label',
            style: TextStyle(
              fontSize: AppFontSize.body,
              fontWeight: i == current ? FontWeight.w600 : FontWeight.w400,
              color: i == current ? AppColors.primary : AppColors.inkMuted,
            ),
          ),
      ],
    ),
  );
}
