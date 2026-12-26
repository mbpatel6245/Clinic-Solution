import '../../../core/platform/scoped_clinic_callable.dart';
import '../../../core/store/store.dart';

/// Allowed clinic fee, matching the server (functions/src/video_fees.ts).
const minVideoFeeRupees = 100;
const maxVideoFeeRupees = 3000;
const defaultVideoFeeRupees = 500;
const defaultCommissionPercent = 5.0;

/// The owner's switch and commission, in platform_settings/video_fees.
class VideoFeeSettings {
  const VideoFeeSettings({
    this.routeEnabled = false,
    this.upiEnabled = true,
    this.commissionPercent = defaultCommissionPercent,
  });
  factory VideoFeeSettings.fromMap(Map<String, dynamic>? m) => VideoFeeSettings(
    routeEnabled: m?['route_enabled'] == true,
    upiEnabled: m?['upi_enabled'] != false,
    commissionPercent:
        (m?['commission_percent'] as num?)?.toDouble() ??
        defaultCommissionPercent,
  );
  final bool routeEnabled;

  /// Clinics without Route may take fees on their own UPI ID (on unless the
  /// owner turns it off).
  final bool upiEnabled;
  final double commissionPercent;

  /// Whether clinics can set a fee at all.
  bool get feesPossible => routeEnabled || upiEnabled;

  VideoFeeSettings copyWith({
    bool? routeEnabled,
    bool? upiEnabled,
    double? commissionPercent,
  }) => VideoFeeSettings(
    routeEnabled: routeEnabled ?? this.routeEnabled,
    upiEnabled: upiEnabled ?? this.upiEnabled,
    commissionPercent: commissionPercent ?? this.commissionPercent,
  );
}

/// One clinic's fee and payout account (clinics/{id}/billing/video_fees).
class ClinicVideoFee {
  const ClinicVideoFee({this.feePaise = 0, this.routeAccountId = ''});
  factory ClinicVideoFee.fromMap(Map<String, dynamic>? m) => ClinicVideoFee(
    feePaise: (m?['fee_paise'] as num?)?.toInt() ?? 0,
    routeAccountId: '${m?['route_account_id'] ?? ''}',
  );
  final int feePaise;
  final String routeAccountId;
  bool get payoutReady => routeAccountId.startsWith('acc_');
}

/// One paid video consult, written only by the server's webhook.
class VideoFeePayment {
  const VideoFeePayment({
    required this.appointmentId,
    required this.status,
    this.amountPaise = 0,
    this.commissionPaise = 0,
    this.payoutPaise = 0,
    this.transferStatus = '',
    this.method = '',
    this.patientName = '',
    this.paidAt,
    this.scheduledAt,
  });
  factory VideoFeePayment.fromMap(String id, Map<String, dynamic> m) =>
      VideoFeePayment(
        appointmentId: id,
        status: '${m['status'] ?? ''}',
        amountPaise: (m['amount_paise'] as num?)?.toInt() ?? 0,
        commissionPaise: (m['commission_paise'] as num?)?.toInt() ?? 0,
        payoutPaise: (m['payout_paise'] as num?)?.toInt() ?? 0,
        transferStatus: '${m['transfer_status'] ?? ''}',
        method: '${m['method'] ?? ''}',
        patientName: '${m['patient_name'] ?? ''}',
        paidAt: m['paid_at'] is Timestamp
            ? (m['paid_at'] as Timestamp).toDate()
            : null,
        scheduledAt: m['scheduled_at'] is Timestamp
            ? (m['scheduled_at'] as Timestamp).toDate()
            : null,
      );
  final String appointmentId, status, transferStatus, method, patientName;

  /// Paid to the clinic's own UPI ID and confirmed by its staff.
  bool get byClinicUpi => method == 'upi_clinic';
  final DateTime? scheduledAt;
  final int amountPaise, commissionPaise, payoutPaise;
  final DateTime? paidAt;
}

typedef FeeCommand =
    Future<Map<String, dynamic>> Function(Map<String, Object?> input);

/// Fees go through the server's `paymentCommand`; money is recorded only by
/// its signed Razorpay webhook.
class VideoFeeRepository {
  VideoFeeRepository(this.clinicId, {FeeCommand? command, ClinicStore? store})
    : _command = command,
      _store = store;

  final String clinicId;
  final FeeCommand? _command;
  final ClinicStore? _store;
  ScopedClinicCallable? _transport;

  ClinicStore get _db => _store ?? ClinicStore.instance;

  Future<Map<String, dynamic>> _run(Map<String, Object?> input) {
    final custom = _command;
    if (custom != null) return custom(input);
    _transport ??= ScopedClinicCallable(clinicId);
    return _transport!.call('paymentCommand', input);
  }

  /// 0 makes video visits free.
  Future<void> setFee(int rupees) =>
      _run({'action': 'setVideoFee', 'feeRupees': rupees});

  /// The Razorpay page where the patient pays, or null when already paid.
  Future<String?> payLink(String appointmentId) async {
    final r = await _run({
      'action': 'videoFeeLink',
      'appointmentId': appointmentId,
    });
    return r['paid'] == true ? null : r['url'] as String?;
  }

  /// Staff: the patient paid the clinic's UPI ID for this visit.
  Future<void> confirmReceived(String appointmentId) =>
      _run({'action': 'videoFeeReceived', 'appointmentId': appointmentId});

  Future<void> refund(String appointmentId) =>
      _run({'action': 'videoFeeRefund', 'appointmentId': appointmentId});

  Stream<ClinicVideoFee> clinicFee() => _db
      .doc('clinics/$clinicId/billing/video_fees')
      .snapshots()
      .map((d) => ClinicVideoFee.fromMap(d.data()));

  Stream<VideoFeeSettings> settings() => platformSettings(_db);

  /// The UPI ID on the clinic's bills, which also takes video fees without Route.
  Stream<String> clinicUpiId() => _db
      .doc('clinics/$clinicId')
      .snapshots()
      .map((d) => '${d.data()?['upi_id'] ?? ''}'.trim());

  Stream<List<VideoFeePayment>> payments() => _db
      .collection('clinics/$clinicId/video_payments')
      .snapshots()
      .map(
        (s) => [for (final d in s.docs) VideoFeePayment.fromMap(d.id, d.data())]
          ..sort(
            (a, b) =>
                (b.paidAt ?? DateTime(0)).compareTo(a.paidAt ?? DateTime(0)),
          ),
      );

  static Stream<VideoFeeSettings> platformSettings([ClinicStore? store]) {
    try {
      return (store ?? ClinicStore.instance)
          .doc('platform_settings/video_fees')
          .snapshots()
          .map((d) => VideoFeeSettings.fromMap(d.data()));
    } catch (error) {
      return Stream.error(error);
    }
  }

  /// Owner only (Firestore rules): the switch for every clinic, and the
  /// commission taken on each fee.
  static Future<void> saveSettings(
    VideoFeeSettings value, [
    ClinicStore? store,
  ]) =>
      (store ?? ClinicStore.instance).doc('platform_settings/video_fees').set({
        'route_enabled': value.routeEnabled,
        'upi_enabled': value.upiEnabled,
        'commission_percent': value.commissionPercent,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
}

String rupees(int paise) {
  final whole = paise ~/ 100, part = paise % 100;
  return part == 0 ? '₹$whole' : '₹$whole.${part.toString().padLeft(2, '0')}';
}
