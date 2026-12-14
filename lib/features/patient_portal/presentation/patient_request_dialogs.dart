import 'package:flutter/material.dart';

import '../../../core/design/app_theme.dart';
import '../data/patient_portal_repository.dart';
import 'request_review_pages.dart' show reviewText;

/// Figma 64: a patient asks for a copy of their records. Nothing is
/// exported here; the clinic checks identity and scope first.
Future<bool> showDataCopyRequestDialog(
  BuildContext context, {
  required PatientPortalRepository repository,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _RequestDialog(
        titleKey: 'dataCopyRequest',
        introKey: 'dataCopyIntro',
        firstLabelKey: 'requestedScope',
        firstHintKey: 'requestedScopeHint',
        secondLabelKey: 'reasonOptional',
        reasonRequired: false,
        submit: (operationId, scope, reason, _) => repository.requestDataCopy(
          operationId: operationId,
          scope: scope,
          reason: reason,
        ),
        operationId: repository.newOperationId,
      ),
    ) ??
    false;

/// Figma 66/67: a patient asks the clinic about one of their bills.
/// Approval and any refund are separate steps on the clinic side.
Future<bool> showBillingReviewRequestDialog(
  BuildContext context, {
  required PatientPortalRepository repository,
  required String invoiceId,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => _RequestDialog(
        titleKey: 'billingReviewRequest',
        introKey: 'billingIntro',
        types: const ['question', 'correction', 'refund'],
        secondLabelKey: 'reason',
        reasonRequired: true,
        submit: (operationId, _, reason, type) =>
            repository.requestBillingReview(
              operationId: operationId,
              invoiceId: invoiceId,
              type: type,
              reason: reason,
            ),
        operationId: repository.newOperationId,
      ),
    ) ??
    false;

class _RequestDialog extends StatefulWidget {
  const _RequestDialog({
    required this.titleKey,
    required this.introKey,
    required this.secondLabelKey,
    required this.reasonRequired,
    required this.submit,
    required this.operationId,
    this.firstLabelKey,
    this.firstHintKey,
    this.types,
  });
  final String titleKey, introKey, secondLabelKey;
  final String? firstLabelKey, firstHintKey;
  final List<String>? types;
  final bool reasonRequired;
  final Future<void> Function(
    String operationId,
    String first,
    String reason,
    String type,
  )
  submit;
  final String Function() operationId;

  @override
  State<_RequestDialog> createState() => _RequestDialogState();
}

class _RequestDialogState extends State<_RequestDialog> {
  final _first = TextEditingController();
  final _reason = TextEditingController();
  late String _type = widget.types?.first ?? '';
  late final String _operation = widget.operationId();
  bool _saving = false;
  String _error = '';

  @override
  void dispose() {
    _first.dispose();
    _reason.dispose();
    super.dispose();
  }

  String t(String key) => reviewText(context, key);

  Future<void> _send() async {
    final first = _first.text.trim();
    final reason = _reason.text.trim();
    if (widget.firstLabelKey != null && first.length < 5) {
      setState(() => _error = t('scopeTooShort'));
      return;
    }
    if (widget.reasonRequired && reason.length < 5) {
      setState(() => _error = t('reasonTooShort'));
      return;
    }
    setState(() {
      _saving = true;
      _error = '';
    });
    try {
      await widget.submit(_operation, first, reason, _type);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = t('requestFailed');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text(t(widget.titleKey)),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t(widget.introKey), style: text.bodySmall),
              const SizedBox(height: AppSpacing.md),
              if (widget.types != null) ...[
                Text(t('requestType'), style: text.labelMedium),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  children: [
                    for (final type in widget.types!)
                      ChoiceChip(
                        key: ValueKey('billing-type-$type'),
                        label: Text(t(_typeKey(type))),
                        selected: _type == type,
                        onSelected: (_) => setState(() => _type = type),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              if (widget.firstLabelKey != null) ...[
                TextField(
                  key: const ValueKey('request-scope'),
                  controller: _first,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: t(widget.firstLabelKey!),
                    hintText: t(widget.firstHintKey!),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              TextField(
                key: const ValueKey('request-reason'),
                controller: _reason,
                maxLength: 500,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: t(widget.secondLabelKey),
                ),
              ),
              if (_error.isNotEmpty)
                Text(
                  _error,
                  style: text.bodySmall?.copyWith(color: AppColors.danger),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(t('cancel')),
        ),
        FilledButton(
          key: const ValueKey('request-send'),
          onPressed: _saving ? null : _send,
          child: Text(t('sendRequest')),
        ),
      ],
    );
  }
}

String _typeKey(String type) => switch (type) {
  'refund' => 'billingTypeRefund',
  'correction' => 'billingTypeCorrection',
  _ => 'billingTypeQuestion',
};
