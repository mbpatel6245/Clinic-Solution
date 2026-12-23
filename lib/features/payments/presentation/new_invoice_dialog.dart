import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../core/design/app_theme.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../l10n/ui_text.dart';
import '../../../services/firestore_services.dart';
import '../../patients/presentation/patient_picker.dart';

/// Opens the invoice form and says when the invoice is saved.
Future<void> showNewInvoiceDialog(BuildContext context) async {
  final service = context.read<FirebaseFireStore>();
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => NewInvoiceDialog(
      patients: service.streamPatients(),
      save: service.saveInvoice,
    ),
  );
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.tr('invoice', 'saved'))));
  }
}

/// The invoice is linked to the patient's record, so the patient sees it under
/// Bills and can pay it online. A walk-in buyer without a record is billed by
/// name only.
class NewInvoiceDialog extends StatefulWidget {
  const NewInvoiceDialog({
    super.key,
    required this.patients,
    required this.save,
  });
  final Stream<List<PatientModel>> patients;
  final Future<void> Function(ClinicInvoice) save;

  @override
  State<NewInvoiceDialog> createState() => _NewInvoiceDialogState();
}

class _NewInvoiceDialogState extends State<NewInvoiceDialog> {
  final _name = TextEditingController(),
      _doctor = TextEditingController(),
      _clinic = TextEditingController(),
      _pharmacy = TextEditingController(),
      _paid = TextEditingController();
  PatientModel? _patient;
  bool _registered = true, _checked = false, _busy = false, _failed = false;

  @override
  void dispose() {
    for (final c in [_name, _doctor, _clinic, _pharmacy, _paid]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Null means the box holds something that is not an amount.
  static double? _amount(TextEditingController c) {
    final text = c.text.trim().replaceAll(',', '');
    if (text.isEmpty) return 0;
    final value = double.tryParse(text);
    return value == null || value < 0 || !value.isFinite ? null : value;
  }

  double get _total => [
    _doctor,
    _clinic,
    _pharmacy,
  ].fold(0, (sum, c) => sum + (_amount(c) ?? 0));

  Future<void> _save({required bool registered}) async {
    final paid = _amount(_paid);
    setState(() => _checked = true);
    if (_busy ||
        (registered ? _patient == null : _name.text.trim().isEmpty) ||
        [_doctor, _clinic, _pharmacy].any((c) => _amount(c) == null) ||
        paid == null ||
        _total <= 0 ||
        paid > _total) {
      return;
    }
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await widget.save(
        ClinicInvoice(
          patientId: registered ? _patient!.id : '',
          patientName: registered ? _patient!.fullName : _name.text.trim(),
          lines: [
            InvoiceLine(
              type: 'doctor',
              description: 'Doctor consultation',
              amount: _amount(_doctor)!,
            ),
            InvoiceLine(
              type: 'clinic',
              description: 'Clinic / case fee',
              amount: _amount(_clinic)!,
            ),
            InvoiceLine(
              type: 'pharmacy',
              description: 'Pharmacy sale',
              amount: _amount(_pharmacy)!,
            ),
          ].where((line) => line.amount > 0).toList(),
          issuedAt: DateTime.now(),
          amountPaid: paid,
          status: paid <= 0
              ? InvoiceStatus.unpaid
              : paid >= _total
              ? InvoiceStatus.paid
              : InvoiceStatus.partiallyPaid,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<PatientModel>>(
    stream: widget.patients,
    builder: (context, snapshot) {
      final text = Theme.of(context).textTheme;
      // Pharmacy staff may bill without access to the patient list.
      final registered = _registered && !snapshot.hasError;
      final money = NumberFormat.currency(
        locale: Localizations.localeOf(context).toString(),
        symbol: '₹',
        decimalDigits: 0,
      );
      final paid = _amount(_paid) ?? 0;
      Widget amount(
        TextEditingController controller,
        String label, {
        String? error,
      }) => Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md),
        child: TextField(
          controller: controller,
          enabled: !_busy,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: label,
            prefixText: '₹ ',
            errorText: _amount(controller) == null
                ? context.tr('invoice', 'badAmount')
                : error,
          ),
        ),
      );
      return AlertDialog(
        title: Text(context.tr('admin', 'newInvoice')),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppSpacing.sm),
                if (registered)
                  PatientPickerField(
                    patients: snapshot.data ?? const [],
                    selectedId: _patient?.id,
                    enabled: snapshot.hasData && !_busy,
                    errorText: _checked && _patient == null
                        ? context.tr('invoice', 'choosePatient')
                        : null,
                    onSelected: (p) => setState(() => _patient = p),
                  )
                else
                  TextField(
                    controller: _name,
                    enabled: !_busy,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: context.tr('admin', 'patientName'),
                      errorText: _checked && _name.text.trim().isEmpty
                          ? context.tr('invoice', 'enterName')
                          : null,
                    ),
                  ),
                if (!snapshot.hasError)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() => _registered = !_registered),
                      child: Text(
                        context.tr(
                          'invoice',
                          _registered ? 'notRegistered' : 'pickRegistered',
                        ),
                      ),
                    ),
                  ),
                Text(
                  context.tr(
                    'invoice',
                    registered ? 'patientSees' : 'nameOnly',
                  ),
                  style: text.bodySmall,
                ),
                amount(_doctor, context.tr('admin', 'doctorConsultationFee')),
                amount(_clinic, context.tr('admin', 'clinicCaseFee')),
                amount(_pharmacy, context.tr('admin', 'pharmacyAmount')),
                const SizedBox(height: AppSpacing.md),
                Text(
                  '${context.tr('invoice', 'total')}: ${money.format(_total)}',
                  style: text.titleMedium,
                ),
                if (_checked && _total <= 0)
                  Text(
                    context.tr('invoice', 'needAmount'),
                    style: text.bodySmall?.copyWith(color: AppColors.danger),
                  ),
                amount(
                  _paid,
                  context.tr('invoice', 'paidNow'),
                  error: paid > _total
                      ? context.tr('invoice', 'paidTooMuch')
                      : null,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  '${context.tr('invoice', 'due')}: ${money.format((_total - paid).clamp(0, double.infinity))}',
                  style: text.bodyMedium,
                ),
                if (_failed)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Text(
                      context.tr('invoice', 'saveFailed'),
                      style: text.bodySmall?.copyWith(color: AppColors.danger),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context, false),
            child: Text(context.tr('admin', 'cancel')),
          ),
          FilledButton(
            onPressed: _busy ? null : () => _save(registered: registered),
            child: Text(context.tr('invoice', 'save')),
          ),
        ],
      );
    },
  );
}
