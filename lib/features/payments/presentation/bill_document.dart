import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/design/clinic_brand.dart';
import '../../../core/store/store.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../l10n/app_languages.dart';
import '../../../l10n/catalog/label_catalog.dart';
import '../../../l10n/ui_text.dart';
import '../../../services/prescription_document.dart';
import '../../../ui/widgets/app_design.dart';
import '../domain/upi.dart';

/// A payment staff recorded, read back from the line it left on the bill.
typedef BillPayment = ({
  String amount,
  String method,
  String reference,
  String date,
});

/// The bill, or the receipt once it is paid, as a page to print or share.
class BillDocument {
  static const _teal = PdfColor.fromInt(0xff087f83);
  static const _ink = PdfColor.fromInt(0xff17383d);
  static const _line = PdfColor.fromInt(0xffc9dede);

  static final _payment = RegExp(
    r'^Received (.+?) · (CASH|UPI|CARD|BANK)(?: · ref (.+?))?'
    r' · (\d{1,2} \w+ \d{4} \d{2}:\d{2})(?: · by .*)?$',
  );

  /// Only recorded payments are printed. Other notes, and the name of the
  /// staff member, stay inside the clinic.
  static List<BillPayment> payments(ClinicInvoice invoice) => [
    for (final line in invoice.notes.split('\n'))
      if (_payment.firstMatch(line.trim()) case final match?)
        (
          amount: match[1]!,
          method: match[2]!.toLowerCase(),
          reference: match[3] ?? '',
          date: match[4]!,
        ),
  ];

  static bool isReceipt(ClinicInvoice invoice) =>
      !invoice.isCancelled && invoice.amountPaid > 0 && invoice.balance < 1;

  static String number(ClinicInvoice invoice) =>
      (invoice.id.length > 8 ? invoice.id.substring(0, 8) : invoice.id)
          .toUpperCase();

  static String _money(double value) =>
      NumberFormat.simpleCurrency(name: 'INR').format(value);

  static Future<Uint8List> build({
    required ClinicInvoice invoice,
    required ClinicProfile clinic,
    String language = 'en',
  }) async {
    final locale = AppLanguages.normalize(language);
    String t(String key) => LabelCatalog.text('payments', key, locale);
    const margin = 18 * PdfPageFormat.mm;
    final width = PdfPageFormat.a4.width - margin * 2;
    const amountWidth = 110.0;
    final font = pw.Font.ttf(
      await rootBundle.load('assets/fonts/NotoSansRegular.ttf'),
    );
    Future<pw.Widget> text(
      String value, {
      double? w,
      double size = 11,
      bool heading = false,
    }) async => pw.Column(
      children: await PrescriptionDocument.shapedText(
        value,
        width: w ?? width,
        size: size,
        language: locale,
        heading: heading,
      ),
    );
    Future<pw.Widget> row(
      String label,
      double amount, {
      double size = 11,
      bool strong = false,
    }) async => pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 5),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.5)),
      ),
      child: pw.Row(
        children: [
          await text(
            label,
            w: width - amountWidth,
            size: size,
            heading: strong,
          ),
          pw.SizedBox(
            width: amountWidth,
            child: pw.Text(
              _money(amount),
              textAlign: pw.TextAlign.right,
              style: pw.TextStyle(
                font: font,
                fontSize: size,
                color: strong ? _teal : _ink,
              ),
            ),
          ),
        ],
      ),
    );

    final title = t(
      invoice.isCancelled
          ? 'cancelledBill'
          : isReceipt(invoice)
          ? 'receipt'
          : 'bill',
    );
    final paid = payments(invoice);
    final upi = upiLink(clinic, invoice);
    final body = <pw.Widget>[
      await text(clinic.name, size: 17, heading: true),
      if (clinic.address.isNotEmpty) await text(clinic.address),
      if (clinic.phone.isNotEmpty) await text(clinic.phone),
      pw.Divider(color: _teal, thickness: 2),
      pw.SizedBox(height: 8),
      await text(title, size: 15, heading: true),
      await text(
        [
          if (invoice.id.isNotEmpty) '${t('billNumber')}: ${number(invoice)}',
          '${t('billDate')}: ${DateFormat.yMMMd(locale).format(invoice.issuedAt)}',
          '${t('patient')}: ${invoice.patientName}',
        ].join('\n'),
      ),
      pw.SizedBox(height: 14),
      for (final line in invoice.lines)
        await row(
          line.description.isEmpty ? line.type : line.description,
          line.amount,
        ),
      pw.SizedBox(height: 8),
      await row(t('total'), invoice.total, size: 13, strong: true),
      await row(t('amountPaid'), invoice.amountPaid),
      await row(t('balanceDue'), invoice.balance),
      if (upi != null) ...[
        pw.SizedBox(height: 14),
        pw.Row(
          children: [
            pw.BarcodeWidget(
              barcode: pw.Barcode.qrCode(),
              data: upi,
              width: 110,
              height: 110,
            ),
            pw.SizedBox(width: 14),
            await text(
              '${t('scanToPay')}\n${t('upiId')}: ${clinic.upiId}',
              w: width - 124,
            ),
          ],
        ),
      ],
      if (paid.isNotEmpty) ...[
        pw.SizedBox(height: 16),
        await text(t('paymentsReceived'), size: 13, heading: true),
        for (final payment in paid)
          await text(
            [
              payment.amount,
              t('method_${payment.method}'),
              if (payment.reference.isNotEmpty) payment.reference,
              payment.date,
            ].join(' · '),
          ),
      ],
    ];
    final pdf = pw.Document(
      title: title,
      author: clinic.name,
      creator: 'Uvilo by orByteza',
    );
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(margin),
        footer: (context) => pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          children: [
            pw.Text(
              ClinicBrand.copyright,
              style: pw.TextStyle(font: font, fontSize: 7),
            ),
            pw.Text(
              '${context.pageNumber} / ${context.pagesCount}',
              style: pw.TextStyle(font: font, fontSize: 8),
            ),
          ],
        ),
        build: (_) => body,
      ),
    );
    return pdf.save();
  }
}

/// Opens the bill with the print and share buttons.
Future<void> showBill(
  BuildContext context, {
  required String clinicId,
  required ClinicInvoice invoice,
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    builder: (_) => BillScreen(
      invoice: invoice,
      clinic: () async {
        final doc = await ClinicStore.instance
            .collection('clinics')
            .doc(clinicId)
            .get();
        return ClinicProfile.fromMap(doc.data() ?? const {}, clinicId);
      },
    ),
  ),
);

class BillScreen extends StatefulWidget {
  const BillScreen({
    super.key,
    required this.invoice,
    required this.clinic,
    this.preview,
  });
  final ClinicInvoice invoice;
  final Future<ClinicProfile> Function() clinic;

  /// For tests, which have no printer.
  final Widget Function(Uint8List bytes)? preview;

  @override
  State<BillScreen> createState() => _BillScreenState();
}

class _BillScreenState extends State<BillScreen> {
  String? _language;
  late Future<Uint8List> _document;

  /// Failures are shown by the page, so callers mark the future as handled.
  Future<Uint8List> _build() async => BillDocument.build(
    invoice: widget.invoice,
    clinic: await widget.clinic(),
    language: _language!,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_language != null) return;
    _language = AppLanguages.normalize(
      Localizations.localeOf(context).languageCode,
    );
    _document = _build()..ignore();
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('payments', key);
    Widget problem() => Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(t('billFailed')),
          TextButton(
            onPressed: () => setState(() {
              _document = _build()..ignore();
            }),
            child: Text(context.tr('revamp', 'retry')),
          ),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          t(BillDocument.isReceipt(widget.invoice) ? 'receipt' : 'bill'),
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(t('billHint')),
                LabelledField(
                  label: context.tr('a11y', 'language'),
                  child: DropdownButton<String>(
                    value: _language,
                    items: [
                      for (final language in AppLanguages.all)
                        DropdownMenuItem(
                          value: language.code,
                          child: Text(language.nativeName),
                        ),
                    ],
                    onChanged: (value) => setState(() {
                      _language = value!;
                      _document = _build()..ignore();
                    }),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<Uint8List>(
              future: _document,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: AppSpinner());
                }
                final bytes = snapshot.data;
                if (bytes == null) return problem();
                return widget.preview?.call(bytes) ??
                    PdfPreview(
                      key: ObjectKey(bytes),
                      build: (_) => bytes,
                      initialPageFormat: PdfPageFormat.a4,
                      canChangePageFormat: false,
                      canChangeOrientation: false,
                      canDebug: false,
                      pdfFileName:
                          'bill-${BillDocument.number(widget.invoice)}.pdf',
                      maxPageWidth: 800,
                      onError: (_, _) => problem(),
                    );
              },
            ),
          ),
        ],
      ),
    );
  }
}
