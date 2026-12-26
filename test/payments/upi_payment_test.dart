import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/payments/domain/upi.dart';
import 'package:clinic_solution/features/payments/presentation/payment_widgets.dart';
import 'package:clinic_solution/features/payments/presentation/upi_payment.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility.dart';

const _clinic = ClinicProfile(
  id: 'c1',
  name: 'Maruti & Sons Clinic',
  upiId: 'maruti.clinic@okaxis',
);

ClinicInvoice _bill({
  String id = 'abcdefghijkl',
  double paid = 250,
  InvoiceStatus status = InvoiceStatus.partiallyPaid,
}) => ClinicInvoice(
  id: id,
  patientId: 'pat',
  patientName: 'Asha Patel',
  issuedAt: DateTime(2026, 12, 1),
  amountPaid: paid,
  status: status,
  lines: const [
    InvoiceLine(type: 'doctor', description: 'Skin check', amount: 500.5),
  ],
);

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

void main() {
  test('the QR holds the clinic, the unpaid amount and the bill number', () {
    final link = upiLink(_clinic, _bill())!;
    expect(
      link,
      'upi://pay?pa=maruti.clinic@okaxis&pn=Maruti%20%26%20Sons%20Clinic'
      '&am=250.50&cu=INR&tn=Bill%20ABCDEFGH',
    );
    expect(link, isNot(contains('Asha')));
    expect(link, isNot(contains('Skin')));
  });

  test('there is no QR without something to pay or a valid UPI ID', () {
    expect(upiLink(_clinic, _bill(paid: 500.5)), isNull);
    expect(upiLink(_clinic, _bill(status: InvoiceStatus.cancelled)), isNull);
    expect(upiLink(_clinic.copyWith(upiId: ''), _bill()), isNull);
    expect(upiLink(_clinic.copyWith(upiId: 'x@y&am=1'), _bill()), isNull);
    expect(isUpiId(' 9876543210@upi '), isTrue);
    for (final bad in ['clinic', 'a@upi', 'clinic@', 'my clinic@upi']) {
      expect(isUpiId(bad), isFalse, reason: bad);
    }
  });

  for (final width in [360.0, 1200.0]) {
    testWidgets('a patient sees the QR instead of Pay now at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          PortalInvoicesSection(
            clinicId: 'c1',
            patientId: 'pat',
            clinic: () async => _clinic,
            invoices: Stream.value([_bill()]),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('upi-qr')), findsOneWidget);
      expect(find.textContaining('maruti.clinic@okaxis'), findsOneWidget);
      expect(find.text('Pay now'), findsNothing);
      await expectAccessible(tester);
    });
  }

  testWidgets('without a UPI ID the patient can still pay online', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        PortalInvoicesSection(
          clinicId: 'c1',
          patientId: 'pat',
          clinic: () async => _clinic.copyWith(upiId: ''),
          invoices: Stream.value([_bill()]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('upi-qr')), findsNothing);
    expect(find.text('Pay now'), findsOneWidget);
  });

  testWidgets('staff show the QR, then record the payment', (tester) async {
    var recording = 0;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showCollectSheet(
              context,
              clinicId: 'c1',
              invoice: _bill(),
              onRecord: () => recording++,
              clinic: () async => _clinic,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('upi-qr')), findsOneWidget);
    expect(find.text('₹250.50'), findsOneWidget);
    await expectAccessible(tester);
    await tester.tap(find.text('Record payment'));
    await tester.pumpAndSettle();
    expect(recording, 1);
    expect(find.byKey(const ValueKey('upi-qr')), findsNothing);
  });
}
