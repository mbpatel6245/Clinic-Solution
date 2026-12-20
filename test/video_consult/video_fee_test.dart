import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/features/owner/data/owner_dashboard_repository.dart';
import 'package:clinic_solution/features/video_consult/data/video_fee_repository.dart';
import 'package:clinic_solution/features/video_consult/presentation/video_buttons.dart';
import 'package:clinic_solution/features/video_consult/presentation/video_fee_clinic.dart';
import 'package:clinic_solution/features/video_consult/presentation/video_fee_owner.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

class _FakeFees extends VideoFeeRepository {
  _FakeFees({this.fee = const ClinicVideoFee(), this.rows = const []})
    : super('c1', command: (_) async => {});
  final ClinicVideoFee fee;
  final List<VideoFeePayment> rows;
  final calls = <String>[];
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

  testWidgets('clinic section hides until the owner switches fees on', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        ClinicVideoFeeSection(
          clinicId: 'c1',
          repository: _FakeFees(),
          settings: Stream.value(const VideoFeeSettings()),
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
}
