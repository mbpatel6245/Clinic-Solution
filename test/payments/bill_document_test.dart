import 'dart:io';
import 'dart:typed_data';

import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/payments/presentation/bill_document.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting());
  const clinic = ClinicProfile(
    id: 'c',
    name: 'Demo Clinic',
    phone: '+91 90000 00000',
    address: '12 Demo Road',
  );
  ClinicInvoice invoice({double paid = 900, String notes = ''}) =>
      ClinicInvoice(
        id: 'abcdefghijkl',
        patientName: 'Asha Patel',
        issuedAt: DateTime(2026, 12, 25, 10),
        amountPaid: paid,
        notes: notes,
        lines: const [
          InvoiceLine(type: 'doctor', description: 'Consultation', amount: 700),
          InvoiceLine(type: 'pharmacy', description: 'Medicines', amount: 200),
        ],
      );
  const notes =
      'Difficult about paying\n'
      'Received ₹400.00 · CASH · 25 Dec 2026 10:05 · by Priya Nair\n'
      'Received ₹500.00 · UPI · ref 4455 · 26 Dec 2026 09:00 · by Priya Nair';

  test('prints recorded payments, never notes or staff names', () {
    final payments = BillDocument.payments(invoice(notes: notes));
    expect(payments, [
      (
        amount: '₹400.00',
        method: 'cash',
        reference: '',
        date: '25 Dec 2026 10:05',
      ),
      (
        amount: '₹500.00',
        method: 'upi',
        reference: '4455',
        date: '26 Dec 2026 09:00',
      ),
    ]);
  });

  test('is a receipt only once the bill is paid', () {
    expect(BillDocument.isReceipt(invoice()), isTrue);
    expect(BillDocument.isReceipt(invoice(paid: 400)), isFalse);
    expect(BillDocument.isReceipt(invoice(paid: 0)), isFalse);
  });

  test('builds the page in English and Gujarati', () async {
    for (final language in ['en', 'gu']) {
      final bytes = await BillDocument.build(
        invoice: invoice(notes: notes),
        clinic: clinic,
        language: language,
      );
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      final folder = Platform.environment['BILL_PREVIEW'];
      if (folder != null) {
        File('$folder/bill-$language.pdf').writeAsBytesSync(bytes);
      }
    }
  });

  test('an unpaid bill prints with the UPI QR of the clinic', () async {
    Future<int> size(String upiId) async => (await BillDocument.build(
      invoice: invoice(paid: 0),
      clinic: clinic.copyWith(upiId: upiId),
    )).length;
    final bytes = await BillDocument.build(
      invoice: invoice(paid: 0),
      clinic: clinic.copyWith(upiId: 'demo@okaxis'),
    );
    final folder = Platform.environment['BILL_PREVIEW'];
    if (folder != null) {
      File('$folder/bill-upi.pdf').writeAsBytesSync(bytes);
    }
    expect(await size('demo@okaxis'), greaterThan(await size('')));
  });

  testWidgets('a bill that cannot load says so and can be tried again', (
    tester,
  ) async {
    var tries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: BillScreen(
          invoice: invoice(),
          clinic: () async {
            tries++;
            throw StateError('offline');
          },
          preview: (Uint8List _) => const Text('page'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Receipt'), findsOneWidget);
    expect(find.textContaining('could not be opened'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(tries, 2);
  });
}
