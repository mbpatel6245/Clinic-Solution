import 'package:barcode/barcode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/store/store.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/payments_repository.dart';
import '../domain/upi.dart';
import 'payment_widgets.dart';

/// Reads the clinic whose UPI ID goes on the bill.
Future<ClinicProfile> loadBillClinic(String clinicId) async {
  final doc = await ClinicStore.instance
      .collection('clinics')
      .doc(clinicId)
      .get();
  return ClinicProfile.fromMap(doc.data() ?? const {}, clinicId);
}

/// The clinic's own UPI QR for the unpaid part of a bill. The money goes
/// straight to the clinic, so Uvilo cannot see it: staff record it by hand.
class UpiQr extends StatelessWidget {
  const UpiQr({super.key, required this.clinic, required this.invoice});
  final ClinicProfile clinic;
  final ClinicInvoice invoice;

  @override
  Widget build(BuildContext context) {
    String t(String key) => paymentText(context, key);
    final text = Theme.of(context).textTheme;
    final link = upiLink(clinic, invoice);
    if (link == null) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          formatPaise((invoice.balance * 100).round()),
          style: text.headlineSmall,
        ),
        const SizedBox(height: AppSpacing.sm),
        // Phone cameras need a light background around the code.
        Container(
          color: AppColors.surface,
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Semantics(
            label: t('scanToPay'),
            image: true,
            child: SvgPicture.string(
              Barcode.qrCode().toSvg(link, width: 200, height: 200),
              key: const ValueKey('upi-qr'),
              width: 200,
              height: 200,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(t('scanToPay'), textAlign: TextAlign.center),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                '${t('upiId')}: ${clinic.upiId}',
                style: text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              tooltip: t('copyUpiId'),
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: clinic.upiId));
                if (context.mounted) {
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(t('upiIdCopied'))));
                }
              },
            ),
          ],
        ),
      ],
    );
  }
}

/// Staff collect a bill online: the clinic's own UPI QR when it has a UPI
/// ID, otherwise a Razorpay link.
Future<void> showCollectSheet(
  BuildContext context, {
  required String clinicId,
  required ClinicInvoice invoice,
  required VoidCallback onRecord,
  Future<ClinicProfile> Function()? clinic,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final failed = paymentText(context, 'tryAgain');
  final ClinicProfile profile;
  try {
    profile = await (clinic ?? () => loadBillClinic(clinicId))();
  } catch (_) {
    messenger.showSnackBar(SnackBar(content: Text(failed)));
    return;
  }
  if (!context.mounted) return;
  if (upiLink(profile, invoice) == null) {
    return showInvoicePaymentSheet(
      context,
      repository: PaymentsRepository(clinicId),
      invoiceId: invoice.id,
    );
  }
  final record = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: AppHeading(
        level: 1,
        child: Text(paymentText(dialog, 'collectOnline')),
      ),
      scrollable: true,
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            UpiQr(clinic: profile, invoice: invoice),
            const SizedBox(height: AppSpacing.sm),
            Text(
              paymentText(dialog, 'upiStaffNote'),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: Text(paymentText(dialog, 'close')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog, true),
          child: Text(dialog.tr('payments', 'recordPayment')),
        ),
      ],
    ),
  );
  if (record == true && context.mounted) onRecord();
}
