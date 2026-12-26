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
    required this.value,
    required this.unit,
    required this.evidence,
    this.lower,
    this.upper,
  });
  final String analyte, unit, evidence;
  final double value;
  final double? lower, upper;

  static double? _num(Object? v) => v is num ? v.toDouble() : null;

  /// Rows the server did not fully verify are dropped, never guessed.
  static List<LabAiObservation> fromDraft(Map<String, dynamic> draft) => [
    for (final raw in draft['observations'] as List? ?? const [])
      if (raw is Map &&
          raw['analyte'] is String &&
          raw['unit'] is String &&
          raw['evidence'] is String &&
          _num(raw['value']) != null)
        LabAiObservation(
          analyte: raw['analyte'] as String,
          value: _num(raw['value'])!,
          unit: raw['unit'] as String,
          evidence: raw['evidence'] as String,
          lower: _num(raw['lower']),
          upper: _num(raw['upper']),
        ),
  ];
}

String _fmt(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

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
  bool _busy = false;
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
      final rows = LabAiObservation.fromDraft(await widget.prepare(_text.text));
      if (!mounted) return;
      setState(() {
        _rows = rows;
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
              const SizedBox(height: AppSpacing.xs),
              const AiNumbersOnlyNote(),
              const SizedBox(height: AppSpacing.sm),
              for (var i = 0; i < rows.length; i++)
                CheckboxListTile(
                  value: _picked.contains(i),
                  onChanged: (v) => setState(
                    () => v == true ? _picked.add(i) : _picked.remove(i),
                  ),
                  title: Text(
                    '${rows[i].analyte}: ${_fmt(rows[i].value)} ${rows[i].unit}'
                    '${rows[i].lower != null || rows[i].upper != null ? '  (${rows[i].lower == null ? '' : _fmt(rows[i].lower!)}–${rows[i].upper == null ? '' : _fmt(rows[i].upper!)})' : ''}',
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
