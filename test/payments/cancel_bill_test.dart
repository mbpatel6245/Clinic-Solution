import 'package:clinic_solution/core/platform/scoped_clinic_callable.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/payments/data/payments_repository.dart';
import 'package:clinic_solution/features/payments/presentation/bill_document.dart';
import 'package:clinic_solution/features/payments/presentation/cancel_bill_dialog.dart';
import 'package:clinic_solution/features/payments/presentation/payment_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility.dart';

void main() {
  final stored = {
    'patient_id': 'pat',
    'patient_name': 'Asha',
    'lines': [
      {'type': 'doctor', 'description': 'Visit', 'amount': 500},
    ],
    'amount_paid': 0,
    'status': 'unpaid',
  };
  final open = ClinicInvoice.fromMap(stored, 'inv1');
  final cancelled = ClinicInvoice.fromMap({
    ...stored,
    'status': 'cancelled',
    'total': 0,
    'cancel_reason': 'Wrong patient',
  }, 'inv2');

  Future<List<Map<String, Object?>>> pump(
    WidgetTester tester, {
    Object? failure,
  }) async {
    final sent = <Map<String, Object?>>[];
    final repository = PaymentsRepository(
      'c1',
      command: (input) async {
        sent.add(input);
        if (failure != null) throw failure;
        return {'status': 'cancelled'};
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCancelBillDialog(
                context,
                invoice: open,
                repository: repository,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return sent;
  }

  test('a cancelled bill keeps its amount but is not owed or counted', () {
    expect(cancelled.total, 500);
    expect(cancelled.billed, 0);
    expect(cancelled.balance, 0);
    expect(cancelled.cancelReason, 'Wrong patient');
    expect(open.billed, 500);
    expect(open.balance, 500);
    expect(BillDocument.isReceipt(cancelled), isFalse);
  });

  testWidgets('a bill is cancelled only with a reason', (tester) async {
    final sent = await pump(tester);
    await expectAccessible(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel bill'));
    await tester.pumpAndSettle();
    expect(find.text('Write why the bill is cancelled.'), findsOneWidget);
    expect(sent, isEmpty);
    await tester.enterText(find.byType(TextFormField), ' Wrong patient ');
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel bill'));
    await tester.pumpAndSettle();
    expect(sent.single, {
      'action': 'cancelInvoice',
      'invoiceId': 'inv1',
      'reason': 'Wrong patient',
    });
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('a refusal is explained and the dialog stays open', (
    tester,
  ) async {
    await pump(
      tester,
      failure: const ClinicCallableFailure(
        'failed-precondition',
        message: 'bill-has-payment',
      ),
    );
    await tester.enterText(find.byType(TextFormField), 'Wrong patient');
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel bill'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already has a payment'), findsOneWidget);
  });

  testWidgets('patients see it as cancelled, with nothing to pay', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: PortalInvoicesSection(
              clinicId: 'c1',
              patientId: 'pat',
              invoices: Stream.value([cancelled]),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cancelled'), findsWidgets);
    expect(find.text('Pay now'), findsNothing);
    expect(find.text('Paid'), findsNothing);
  });
}
