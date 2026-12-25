import 'package:flutter/material.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/design/app_theme.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../data/payments_repository.dart';
import 'payment_widgets.dart';

/// The server allows the same roles to cancel a bill.
const cancelBillRoles = {
  AppRole.platformOwner,
  AppRole.clinicAdmin,
  AppRole.branchManager,
  AppRole.receptionist,
  AppRole.accountant,
};

/// Cancels an unpaid bill made by mistake. It stays in the list as cancelled.
Future<void> showCancelBillDialog(
  BuildContext context, {
  required ClinicInvoice invoice,
  required PaymentsRepository repository,
}) => showDialog<void>(
  context: context,
  builder: (_) => _CancelBillDialog(invoice: invoice, repository: repository),
);

class _CancelBillDialog extends StatefulWidget {
  const _CancelBillDialog({required this.invoice, required this.repository});
  final ClinicInvoice invoice;
  final PaymentsRepository repository;

  @override
  State<_CancelBillDialog> createState() => _CancelBillDialogState();
}

class _CancelBillDialogState extends State<_CancelBillDialog> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  bool _saving = false;
  String _error = '';

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _cancel() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = '';
    });
    try {
      await widget.repository.cancelInvoice(widget.invoice.id, _reason.text);
      if (mounted) Navigator.pop(context);
    } on PaymentFailure catch (e) {
      if (mounted) setState(() => _error = paymentText(context, e.key));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => paymentText(context, key);
    final invoice = widget.invoice;
    return AlertDialog(
      title: Text(t('cancelBill')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${invoice.patientName} · '
                  '${formatPaise((invoice.total * 100).round())}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(t('cancelBillBody')),
                const SizedBox(height: AppSpacing.md),
                TextFormField(
                  controller: _reason,
                  enabled: !_saving,
                  maxLength: 300,
                  decoration: InputDecoration(labelText: t('cancelBillReason')),
                  validator: (value) => (value ?? '').trim().length < 3
                      ? t('cancelBillReasonNeeded')
                      : null,
                ),
                if (_error.isNotEmpty)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(t('keepBill')),
        ),
        FilledButton(
          onPressed: _saving ? null : _cancel,
          child: Text(t('cancelBill')),
        ),
      ],
    );
  }
}
