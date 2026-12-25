import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/payments/presentation/payment_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final invoice = ClinicInvoice(
    id: 'inv1',
    patientName: 'Rajesh Kumar',
    issuedAt: DateTime(2026, 10, 12, 11, 45),
    amountPaid: 100,
    lines: const [
      InvoiceLine(type: 'doctor', description: 'Consultation', amount: 900),
    ],
  );

  final printed = <ClinicInvoice>[];
  setUp(printed.clear);

  Future<List<ClinicInvoice>> open(WidgetTester tester) async {
    final saved = <ClinicInvoice>[];
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showRecordPaymentDialog(
              context,
              invoice: invoice,
              recordedBy: 'Priya Nair',
              save: (i) async => saved.add(i),
              onPrint: printed.add,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return saved;
  }

  testWidgets('staff record a checked UPI payment and see the receipt', (
    tester,
  ) async {
    final saved = await open(tester);
    // Prefilled with the balance.
    expect(find.widgetWithText(TextFormField, '800'), findsOneWidget);

    await tester.tap(find.text('Cash'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('UPI').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.text('Add the reference for this payment.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Reference'),
      'UPI-1048',
    );
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.text('Tick both checks before recording.'), findsOneWidget);
    expect(saved, isEmpty);

    for (final box in find.byType(Checkbox).evaluate().toList()) {
      await tester.tap(find.byWidget(box.widget));
    }
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.textContaining('received?'), findsOneWidget);
    expect(saved, isEmpty, reason: 'nothing is saved before confirming');

    await tester.tap(find.text('Confirm and record'));
    await tester.pumpAndSettle();
    expect(saved, hasLength(1));
    final updated = saved.single;
    expect(updated.id, 'inv1');
    expect(updated.amountPaid, 900);
    expect(updated.status, InvoiceStatus.paid);
    expect(updated.paymentMethod, 'upi');
    expect(updated.notes, contains('ref UPI-1048'));
    expect(updated.notes, contains('by Priya Nair'));
    expect(find.text('Recorded'), findsOneWidget);
    await tester.tap(find.text('Print or share receipt'));
    expect(printed.single.amountPaid, 900);
  });

  testWidgets('a missing tick is explained in view on a short screen', (
    tester,
  ) async {
    await open(tester);
    tester.view.physicalSize = const Size(1000, 480);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    final message = find.text('Tick both checks before recording.');
    expect(message.hitTestable(), findsOneWidget);
  });

  testWidgets('amounts above the balance are refused', (tester) async {
    final saved = await open(tester);
    await tester.enterText(find.widgetWithText(TextFormField, '800'), '801');
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.textContaining('no more than'), findsOneWidget);
    expect(saved, isEmpty);
  });
}
