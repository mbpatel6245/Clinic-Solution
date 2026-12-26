import 'package:flutter/material.dart';

import '../../../core/auth/clinic_auth.dart';
import '../../../core/design/app_theme.dart';
import '../../../core/platform/app_backend.dart';
import '../../../core/platform/app_check_setup.dart';
import '../../../l10n/ui_text.dart';
import '../../../services/clinical_ai_service.dart';
import '../../../services/session_controller.dart';
import '../../ai/ai_access.dart';
import '../../ai/ai_report_button.dart';
import '../../ai/ai_sharing_consent.dart';
import '../../../ui/widgets/app_design.dart';
import '../domain/clinical_artifact.dart';

/// Turns pasted report text into a server-verified draft.
typedef LabDraftPreparer = Future<Map<String, dynamic>> Function(String text);

/// Null (button hidden) unless the clinic opted in to AI and this device can
/// send App Check tokens; see [aiAvailable].
LabDraftPreparer? defaultLabDraftPreparer(SessionController session) {
  if (!aiAvailable(session)) return null;
  final clinicId = session.activeClinicId;
  return (text) async {
    final service = ClinicalAiService(
      projectId: AppBackend.projectId,
      enabled: true,
      idToken: () async =>
          await ClinicAuth.instance.currentUser?.getIdToken() ?? '',
      appCheckToken: () async => await AppCheckSetup.token() ?? '',
    );
    try {
      return await service.prepareDraft(
        clinicId: clinicId,
        task: ClinicalAiTask.labText,
        sourceText: text,
      );
    } finally {
      service.dispose();
    }
  };
}

@immutable
class LabAiObservation {
  const LabAiObservation({
    required this.analyte,
    required this.result,
    required this.unit,
    required this.evidence,
    this.lower,
    this.upper,
    this.rangeText = '',
    this.section = '',
  });

  /// A number as text, or words such as "Positive".
  final String result;
  final String analyte, unit, evidence, rangeText, section;
  final double? lower, upper;

  String get range =>
      labRangeText(lower: lower, upper: upper, words: rangeText);

  /// The result of a drafted row, or null when it has none.
  static String? resultOf(Map<Object?, Object?> raw) {
    if (raw['value'] case final num value) return labNumberText(value);
    final text = raw['text_result'];
    return text is String && text.trim().isNotEmpty ? text.trim() : null;
  }

  static double? _num(Object? v) => v is num ? v.toDouble() : null;

  /// Rows the server did not fully verify are dropped, never guessed.
  static List<LabAiObservation> fromDraft(Map<String, dynamic> draft) => [
    for (final raw in draft['observations'] as List? ?? const [])
      if (raw is Map &&
          raw['analyte'] is String &&
          raw['unit'] is String &&
          raw['evidence'] is String &&
          resultOf(raw) != null)
        LabAiObservation(
          analyte: raw['analyte'] as String,
          result: resultOf(raw)!,
          unit: raw['unit'] as String,
          evidence: raw['evidence'] as String,
          lower: _num(raw['lower']),
          upper: _num(raw['upper']),
          rangeText: '${raw['range_text'] ?? ''}',
          section: '${raw['section'] ?? ''}',
        ),
  ];
}

/// Paste a lab report, get a draft, tick the rows that match the report.
/// Only ticked rows are returned; the clinician still reviews and signs.
Future<List<LabAiObservation>?> showLabAiImport(
  BuildContext context, {
  required LabDraftPreparer prepare,
}) => showDialog<List<LabAiObservation>>(
  context: context,
  builder: (_) => _LabAiDialog(prepare: prepare),
);

class _LabAiDialog extends StatefulWidget {
  const _LabAiDialog({required this.prepare});
  final LabDraftPreparer prepare;
  @override
  State<_LabAiDialog> createState() => _LabAiDialogState();
}

class _LabAiDialogState extends State<_LabAiDialog> {
  final _text = TextEditingController();
  List<LabAiObservation>? _rows;
  final _picked = <int>{};
  bool _busy = false, _textResults = false;
  int _dropped = 0;
  String _message = '';

  String _t(String key) => context.tr('aiDraft', key);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    if (_text.text.trim().isEmpty) return;
    if (!await ensureAiSharingConsent(context) || !mounted) return;
    setState(() {
      _busy = true;
      _message = '';
    });
    try {
      final draft = await widget.prepare(_text.text);
      final rows = LabAiObservation.fromDraft(draft);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _textResults = draft['textResults'] == true;
        _dropped = (draft['dropped'] as num?)?.toInt() ?? 0;
        _picked
          ..clear()
          ..addAll(List.generate(rows.length, (i) => i));
        if (rows.isEmpty) _message = _t('noResults');
      });
    } catch (error) {
      if (mounted) {
        setState(() => _message = context.tr('aiAssist', aiFailureKey(error)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return AlertDialog(
      scrollable: true,
      title: Text(_t('title')),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rows == null || rows.isEmpty) ...[
              Text(_t('intro')),
              const SizedBox(height: AppSpacing.sm),
              LabelledField(
                label: _t('title'),
                child: TextField(
                  controller: _text,
                  minLines: 6,
                  maxLines: 12,
                  maxLength: 20000,
                  decoration: InputDecoration(
                    hintText: _t('pasteHint'),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            ] else ...[
              Text(_t('reviewHint')),
              if (!_textResults) ...[
                const SizedBox(height: AppSpacing.xs),
                const AiNumbersOnlyNote(),
              ],
              if (_dropped > 0) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  context
                      .tr('aiScan', 'dropped')
                      .replaceAll('{count}', '$_dropped'),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: AppColors.warning),
                ),
              ],
              const SizedBox(height: AppSpacing.sm),
              for (var i = 0; i < rows.length; i++)
                CheckboxListTile(
                  value: _picked.contains(i),
                  onChanged: (v) => setState(
                    () => v == true ? _picked.add(i) : _picked.remove(i),
                  ),
                  title: Text(
                    [
                      if (rows[i].section.isNotEmpty) '${rows[i].section} ·',
                      '${rows[i].analyte}:',
                      rows[i].result,
                      if (rows[i].unit.isNotEmpty) rows[i].unit,
                      if (rows[i].range.isNotEmpty) '(${rows[i].range})',
                    ].join(' '),
                  ),
                  subtitle: Text('“${rows[i].evidence}”'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
            ],
            if (_busy)
              const Padding(
                padding: EdgeInsets.only(top: AppSpacing.sm),
                child: AppLoadingBar(),
              ),
            if (_message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(_message),
              ),
          ],
        ),
      ),
      actions: [
        if (rows != null && rows.isNotEmpty)
          const AiReportButton(task: 'lab_text'),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_t('cancel')),
        ),
        if (rows == null || rows.isEmpty)
          FilledButton(
            onPressed: _busy ? null : _prepare,
            child: Text(_t('prepare')),
          )
        else
          FilledButton(
            onPressed: _picked.isEmpty
                ? null
                : () => Navigator.pop(context, [
                    for (var i = 0; i < rows.length; i++)
                      if (_picked.contains(i)) rows[i],
                  ]),
            child: Text(_t('addSelected')),
          ),
      ],
    );
  }
}
