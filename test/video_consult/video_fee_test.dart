import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/features/owner/data/owner_dashboard_repository.dart';
import 'package:clinic_solution/features/payments/data/payments_repository.dart'
    show PaymentsRepository;
import 'package:clinic_solution/features/video_consult/data/video_credits_repository.dart';
import 'package:clinic_solution/features/video_consult/data/video_fee_repository.dart';
import 'package:clinic_solution/features/video_consult/presentation/video_buttons.dart';
import 'package:clinic_solution/features/video_consult/presentation/video_fee_clinic.dart';
import 'package:clinic_solution/features/video_consult/presentation/video_fee_owner.dart';
import 'package:clinic_solution/features/video_consult/presentation/video_visits_card.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility.dart';

Widget app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

class _FakeFees extends VideoFeeRepository {
  _FakeFees({
    this.fee = const ClinicVideoFee(),
    this.rows = const [],
    this.upiId = '',
  }) : super('c1', command: (_) async => {});
  final ClinicVideoFee fee;
  final List<VideoFeePayment> rows;
  final String upiId;
  final calls = <String>[];
  @override
  Future<void> confirmReceived(String appointmentId) async =>
      calls.add('received:$appointmentId');
  @override
  Stream<String> clinicUpiId() => Stream.value(upiId);
  @override
  Future<void> setFee(int rupees) async => calls.add('fee:$rupees');
  @override
  Future<void> refund(String appointmentId) async =>
      calls.add('refund:$appointmentId');
  @override
  Future<String?> payLink(String appointmentId) async {
    calls.add('pay:$appointmentId');
    return null;
  }

  @override
  Stream<ClinicVideoFee> clinicFee() => Stream.value(fee);
  @override
  Stream<List<VideoFeePayment>> payments() => Stream.value(rows);
}

void main() {
  test('rupees prints whole and part amounts', () {
    expect(rupees(50000), '₹500');
    expect(rupees(47525), '₹475.25');
  });

  testWidgets('patient with a fee due sees Pay instead of Join', (
    tester,
  ) async {
    final fees = _FakeFees();
    final visit = AppointmentModel(
      id: 'v1',
      patientName: 'Asha',
      phone: '9800000000',
      scheduledAt: DateTime(2026, 12, 20, 11),
      status: 'booked',
      visitMode: 'video',
      videoReady: true,
      videoFeePaise: 50000,
      videoFeeStatus: 'due',
    );
    await tester.pumpWidget(
      app(
        VideoJoinButton(
          visit: visit,
          clinicId: 'c1',
          patient: true,
          now: DateTime(2026, 12, 20, 11),
          feeRepository: fees,
        ),
      ),
    );
    expect(find.byKey(const ValueKey('video-join')), findsNothing);
    expect(find.text('Pay to join ₹500'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('video-pay')));
    await tester.pumpAndSettle();
    expect(fees.calls, ['pay:v1']);
  });

  testWidgets('clinic section hides when the owner allows no fees', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        ClinicVideoFeeSection(
          clinicId: 'c1',
          repository: _FakeFees(),
          settings: Stream.value(const VideoFeeSettings(upiEnabled: false)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('clinic-video-fee')), findsNothing);
  });

  testWidgets('clinic sets its fee, sees its share and refunds', (
    tester,
  ) async {
    final fees = _FakeFees(
      fee: const ClinicVideoFee(feePaise: 60000),
      rows: const [
        VideoFeePayment(
          appointmentId: 'a1',
          status: 'paid',
          amountPaise: 60000,
          commissionPaise: 3000,
          payoutPaise: 57000,
          patientName: 'Asha Patel',
        ),
      ],
    );
    await tester.pumpWidget(
      app(
        ClinicVideoFeeSection(
          clinicId: 'c1',
          repository: fees,
          settings: Stream.value(
            const VideoFeeSettings(routeEnabled: true, commissionPercent: 5),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Waiting for Uvilo to link your bank account'),
      findsOneWidget,
    );
    expect(find.textContaining('You receive ₹570'), findsWidgets);
    await tester.enterText(
      find.byKey(const ValueKey('clinic-video-fee-amount')),
      '50',
    );
    await tester.tap(find.byKey(const ValueKey('clinic-video-fee-save')));
    await tester.pumpAndSettle();
    expect(fees.calls, isEmpty, reason: 'below ₹100 is refused');
    await tester.enterText(
      find.byKey(const ValueKey('clinic-video-fee-amount')),
      '700',
    );
    await tester.tap(find.byKey(const ValueKey('clinic-video-fee-save')));
    await tester.pumpAndSettle();
    expect(fees.calls, ['fee:700']);

    await tester.tap(find.widgetWithText(TextButton, 'Refund'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-fee-refund-confirm')));
    await tester.pumpAndSettle();
    expect(fees.calls.last, 'refund:a1');
  });

  testWidgets('owner switches paid consults and links a payout account', (
    tester,
  ) async {
    final saved = <VideoFeeSettings>[];
    final calls = <Map<String, Object?>>[];
    final repo = OwnerDashboardRepository(
      call: (input) async {
        calls.add(input);
        return {};
      },
      deletions: () => Stream.value(const []),
    );
    await tester.pumpWidget(
      app(
        OwnerVideoFeesSection(
          stats: Future.value(
            const OwnerStats(
              totals: {'video_commission_30d': 2500},
              clinics: [OwnerClinicStats(id: 'c1', name: 'Maruti Clinic')],
            ),
          ),
          repository: repo,
          onChanged: () {},
          settings: Stream.value(const VideoFeeSettings()),
          saveSettings: (v) async => saved.add(v),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('₹25'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('owner-video-fees-switch')));
    await tester.pumpAndSettle();
    expect(saved.single.routeEnabled, isTrue);

    await tester.enterText(
      find.byKey(const ValueKey('owner-commission')),
      '45',
    );
    await tester.tap(find.byKey(const ValueKey('owner-commission-save')));
    await tester.pumpAndSettle();
    expect(saved, hasLength(1), reason: 'over 30% is refused');

    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('owner-route-account')),
      'acc_ABC123456',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(calls.single, {
      'action': 'setPayoutAccount',
      'clinicId': 'c1',
      'accountId': 'acc_ABC123456',
    });
  });

  AppointmentModel upiVisit() => AppointmentModel(
    id: 'v2',
    patientName: 'Asha',
    phone: '9800000000',
    scheduledAt: DateTime(2026, 12, 20, 11),
    status: 'booked',
    visitMode: 'video',
    videoReady: true,
    videoFeePaise: 40000,
    videoFeeStatus: 'due',
    videoFeeMode: 'upi',
    videoFeeUpiLink:
        'upi://pay?pa=maruti@okaxis&pn=Maruti%20Clinic&am=400.00&cu=INR&tn=Video%20visit%20V2',
  );

  testWidgets('patient pays a UPI fee by the clinic QR, not Razorpay', (
    tester,
  ) async {
    final fees = _FakeFees();
    await tester.pumpWidget(
      app(
        VideoJoinButton(
          visit: upiVisit(),
          clinicId: 'c1',
          patient: true,
          now: DateTime(2026, 12, 20, 11),
          feeRepository: fees,
        ),
      ),
    );
    expect(find.text('Pay to join ₹400'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('video-pay')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('video-upi-qr')), findsOneWidget);
    expect(find.text('UPI ID: maruti@okaxis'), findsOneWidget);
    expect(fees.calls, isEmpty, reason: 'no Razorpay link for a UPI fee');
    await expectAccessible(tester);
  });

  testWidgets('staff confirm a UPI fee so the patient can join', (
    tester,
  ) async {
    final fees = _FakeFees();
    await tester.pumpWidget(
      app(
        VideoJoinButton(
          visit: upiVisit(),
          clinicId: 'c1',
          now: DateTime(2026, 12, 20, 11),
          feeRepository: fees,
        ),
      ),
    );
    expect(find.byKey(const ValueKey('video-join')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('video-fee-received')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-fee-received-confirm')));
    await tester.pumpAndSettle();
    expect(fees.calls, ['received:v2']);
  });

  testWidgets('without Route the clinic is paid on its UPI ID', (tester) async {
    final fees = _FakeFees(
      fee: const ClinicVideoFee(feePaise: 40000),
      upiId: 'maruti@okaxis',
      rows: const [
        VideoFeePayment(
          appointmentId: 'a3',
          status: 'paid',
          amountPaise: 40000,
          payoutPaise: 40000,
          method: 'upi_clinic',
          patientName: 'Asha Patel',
        ),
      ],
    );
    await tester.pumpWidget(
      app(
        ClinicVideoFeeSection(
          clinicId: 'c1',
          repository: fees,
          settings: Stream.value(const VideoFeeSettings()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('UPI ID before a video visit'), findsOneWidget);
    expect(find.text('Fees go to maruti@okaxis'), findsOneWidget);
    expect(find.textContaining('Commission'), findsNothing);
    await tester.tap(find.widgetWithText(TextButton, 'Mark refunded'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('video-fee-refund-confirm')));
    await tester.pumpAndSettle();
    expect(fees.calls.last, 'refund:a3');
  });

  testWidgets('owner turns UPI fees off without touching Route', (
    tester,
  ) async {
    final saved = <VideoFeeSettings>[];
    await tester.pumpWidget(
      app(
        OwnerVideoFeesSection(
          stats: Future.value(const OwnerStats(totals: {}, clinics: [])),
          repository: OwnerDashboardRepository(
            call: (_) async => {},
            deletions: () => Stream.value(const []),
          ),
          onChanged: () {},
          settings: Stream.value(
            const VideoFeeSettings(routeEnabled: true, commissionPercent: 7),
          ),
          saveSettings: (v) async => saved.add(v),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('owner-video-upi-switch')));
    await tester.pumpAndSettle();
    expect(saved.single.upiEnabled, isFalse);
    expect(saved.single.routeEnabled, isTrue);
    expect(saved.single.commissionPercent, 7);
  });

  test('plan video visits default to Free 5, Solo 50, Clinic 200', () {
    const s = VideoCreditSettings();
    expect(s.allowanceFor('free'), 5);
    expect(s.allowanceFor('solo_yearly'), 50);
    expect(s.allowanceFor('clinic_monthly'), 200);
    final custom = VideoCreditSettings.fromMap({
      'allowances': {'free': 2},
      'packs': [
        {'id': 'video_10', 'visits': 10, 'amount_paise': 19900},
        {'id': 'bad pack', 'visits': 5, 'amount_paise': 100},
      ],
    });
    expect(custom.allowanceFor('free'), 2);
    expect(custom.packs, [
      const VideoPack(id: 'video_10', visits: 10, amountPaise: 19900),
    ]);
  });

  testWidgets('the clinic sees its video visits and buys a pack', (
    tester,
  ) async {
    final calls = <Map<String, Object?>>[];
    final opened = <String>[];
    await tester.pumpWidget(
      app(
        VideoVisitsCard(
          clinicId: 'c1',
          planCode: 'free',
          canBuy: true,
          force: true,
          payments: PaymentsRepository(
            'c1',
            command: (input) async {
              calls.add(input);
              return {
                'linkId': 'plink_1',
                'url': 'https://rzp.io/v',
                'amountPaise': 49900,
              };
            },
          ),
          repository: _FakeCredits(
            monthDoc: {'allowance': 5, 'from_allowance': 5},
            walletDoc: {'balance': 0},
          ),
          openPage: (url) async {
            opened.add(url);
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('0 left'), findsOneWidget);
    expect(
      find.textContaining('All video visits are used. Buy a pack'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('video-pack-video_25')));
    await tester.pumpAndSettle();
    expect(calls.single, {'action': 'videoCreditsLink', 'packId': 'video_25'});
    expect(opened, ['https://rzp.io/v']);
    await expectAccessible(tester);
  });
}

class _FakeCredits extends VideoCreditsRepository {
  _FakeCredits({this.monthDoc, this.walletDoc});
  final Map<String, dynamic>? monthDoc, walletDoc;
  @override
  Stream<VideoCreditSettings> settings() =>
      Stream.value(const VideoCreditSettings());
  @override
  Stream<Map<String, dynamic>?> month(String clinicId, [DateTime? now]) =>
      Stream.value(monthDoc);
  @override
  Stream<Map<String, dynamic>?> wallet(String clinicId) =>
      Stream.value(walletDoc);
}
