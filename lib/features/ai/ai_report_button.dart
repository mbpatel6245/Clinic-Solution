import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/design/app_theme.dart';
import '../../core/platform/scoped_clinic_callable.dart';
import '../../l10n/ui_text.dart';
import '../../services/session_controller.dart';

/// Sends one report; tests pass a fake.
typedef AiReportSender =
    Future<void> Function({
      required String clinicId,
      required String task,
      required String reason,
      required String note,
    });

Future<void> _sendReport({
  required String clinicId,
  required String task,
  required String reason,
  required String note,
}) async {
  await ScopedClinicCallable(clinicId).call('reportAiOutput', {
    'clinicId': clinicId,
    'task': task,
    'reason': reason,
    'note': note,
  });
}

const aiReportReasons = ['incorrect', 'offensive', 'unsafe', 'other'];

/// "Report AI output", shown beside every AI draft. Google Play's
/// AI-generated content policy asks that people can flag offensive or wrong
/// AI output without leaving the app. The report holds the task, a reason
/// and an optional note, never the draft or patient details.
class AiReportButton extends StatelessWidget {
  const AiReportButton({
    super.key,
    required this.task,
    this.clinicId,
    this.send = _sendReport,
  });

  /// `lab_text`, `lab_document` or `decision_support`.
  final String task;

  /// Defaults to the signed-in clinic.
  final String? clinicId;
  final AiReportSender send;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: ValueKey('ai-report-$task'),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (_) => _AiReportDialog(
        task: task,
        clinicId: clinicId ?? _activeClinic(context),
        send: send,
      ),
    ),
    icon: const Icon(Icons.flag_outlined),
    label: Text(context.tr('aiAssist', 'reportOutput')),
  );

  static String _activeClinic(BuildContext context) {
    try {
      return context.read<SessionController>().activeClinicId;
    } catch (_) {
      return '';
    }
  }
}

class _AiReportDialog extends StatefulWidget {
  const _AiReportDialog({
    required this.task,
    required this.clinicId,
    required this.send,
  });
  final String task, clinicId;
  final AiReportSender send;

  @override
  State<_AiReportDialog> createState() => _AiReportDialogState();
}

class _AiReportDialogState extends State<_AiReportDialog> {
  final _note = TextEditingController();
  String? _reason;
  bool _busy = false;
  String _error = '';

  String _t(String key) => context.tr('aiAssist', key);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await widget.send(
        clinicId: widget.clinicId,
        task: widget.task,
        reason: _reason!,
        note: _note.text.trim(),
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(SnackBar(content: Text(_t('reportThanks'))));
    } catch (_) {
      if (mounted) setState(() => _error = _t('reportFailed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(_t('reportTitle')),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_t('reportBody')),
          const SizedBox(height: 8),
          RadioGroup<String>(
            groupValue: _reason,
            onChanged: (v) => setState(() => _reason = v),
            child: Column(
              children: [
                for (final r in aiReportReasons)
                  RadioListTile<String>(
                    key: ValueKey('ai-report-reason-$r'),
                    contentPadding: EdgeInsets.zero,
                    value: r,
                    title: Text(_t('reason_$r')),
                  ),
              ],
            ),
          ),
          TextField(
            key: const ValueKey('ai-report-note'),
            controller: _note,
            maxLength: 500,
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(
              labelText: _t('reportNote'),
              helperText: _t('reportNoteHint'),
              helperMaxLines: 2,
            ),
          ),
          if (_error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.of(context).pop(),
        child: Text(_t('reportCancel')),
      ),
      FilledButton(
        key: const ValueKey('ai-report-send'),
        onPressed: _busy || _reason == null || widget.clinicId.isEmpty
            ? null
            : _submit,
        child: Text(_t('reportSend')),
      ),
    ],
  );
}

/// Shown beside AI lab drafts: results such as "Positive" are never drafted,
/// so the clinician must not take the draft for the whole report.
class AiNumbersOnlyNote extends StatelessWidget {
  const AiNumbersOnlyNote({super.key});

  @override
  Widget build(BuildContext context) => Text(
    context.tr('aiAssist', 'numbersOnly'),
    style: Theme.of(
      context,
    ).textTheme.bodySmall?.copyWith(color: AppColors.warning),
  );
}
