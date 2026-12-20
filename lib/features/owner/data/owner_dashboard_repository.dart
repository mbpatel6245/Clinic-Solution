import '../../../core/platform/scoped_clinic_callable.dart';
import '../../../core/store/store.dart';

/// Numbers for one clinic, as computed by the `ownerDashboard` function.
/// Holds no patient names or records.
class OwnerClinicStats {
  const OwnerClinicStats({
    required this.id,
    required this.name,
    this.code = '',
    this.active = true,
    this.patients = 0,
    this.staff = 0,
    this.appointments30d = 0,
    this.upcoming = 0,
    this.webRequestsOpen = 0,
    this.invoiced30d = 0,
    this.collected30d = 0,
    this.recordsThisMonth = 0,
    this.recordLimit,
    this.plan = '',
    this.planStatus = '',
    this.published = false,
    this.videoFeePaise = 0,
    this.routeAccountId = '',
    this.videoCommission30d = 0,
  });

  factory OwnerClinicStats.fromMap(Map<String, dynamic> m) => OwnerClinicStats(
    id: '${m['id'] ?? ''}',
    name: '${m['name'] ?? ''}',
    code: '${m['code'] ?? ''}',
    active: m['active'] != false,
    patients: _int(m['patients']),
    staff: _int(m['staff']),
    appointments30d: _int(m['appointments_30d']),
    upcoming: _int(m['upcoming']),
    webRequestsOpen: _int(m['web_requests_open']),
    invoiced30d: _num(m['invoiced_30d']),
    collected30d: _num(m['collected_30d']),
    recordsThisMonth: _int(m['records_this_month']),
    recordLimit: m['record_limit'] is num
        ? (m['record_limit'] as num).toInt()
        : null,
    plan: '${m['plan'] ?? ''}',
    planStatus: '${m['plan_status'] ?? ''}',
    published: m['published'] == true,
    videoFeePaise: _int(m['video_fee_paise']),
    routeAccountId: '${m['route_account_id'] ?? ''}',
    videoCommission30d: _int(m['video_commission_30d']),
  );

  final String id, name, code, plan, planStatus;
  final bool active, published;
  final int patients, staff, appointments30d, upcoming, webRequestsOpen;
  final double invoiced30d, collected30d;
  final int recordsThisMonth;
  final int? recordLimit;

  /// Video consult fee (paise), the clinic's Razorpay Route linked account,
  /// and Uvilo's commission on video fees in the last 30 days (paise).
  final int videoFeePaise, videoCommission30d;
  final String routeAccountId;

  /// Share of the monthly record limit used, 0 to 1, or null without a limit.
  double? get usage => recordLimit == null || recordLimit == 0
      ? null
      : (recordsThisMonth / recordLimit!).clamp(0, 1).toDouble();
}

class OwnerStats {
  const OwnerStats({required this.totals, required this.clinics});

  factory OwnerStats.fromMap(Map<String, dynamic> m) => OwnerStats(
    totals: Map<String, num>.fromEntries(
      (m['totals'] as Map? ?? const {}).entries.map(
        (e) => MapEntry('${e.key}', e.value is num ? e.value as num : 0),
      ),
    ),
    clinics: [
      for (final c in m['clinics'] as List? ?? const [])
        OwnerClinicStats.fromMap(Map<String, dynamic>.from(c as Map)),
    ],
  );

  final Map<String, num> totals;
  final List<OwnerClinicStats> clinics;

  num total(String key) => totals[key] ?? 0;
}

class DeletionRequest {
  const DeletionRequest({
    required this.uid,
    this.email = '',
    this.role = '',
    this.reason = '',
    this.requestedAt,
  });
  final String uid, email, role, reason;
  final DateTime? requestedAt;
}

typedef OwnerCall =
    Future<Map<String, dynamic>> Function(Map<String, Object?> input);

class OwnerDashboardRepository {
  OwnerDashboardRepository({
    OwnerCall? call,
    ClinicStore? store,
    Stream<List<DeletionRequest>> Function()? deletions,
  }) : _deletions = deletions,
       _call =
           call ??
           ((input) => ScopedClinicCallable('').call('ownerDashboard', input)),
       _store = store;

  final OwnerCall _call;
  final ClinicStore? _store;
  final Stream<List<DeletionRequest>> Function()? _deletions;

  Future<OwnerStats> stats() async =>
      OwnerStats.fromMap(await _call({'action': 'stats'}));

  /// Links a clinic's Razorpay Route account (acc_...); empty switches its
  /// paid video consults off.
  Future<void> setPayoutAccount(String clinicId, String accountId) => _call({
    'action': 'setPayoutAccount',
    'clinicId': clinicId,
    'accountId': accountId,
  });

  Future<void> closeDeletion(String uid) =>
      _call({'action': 'closeDeletion', 'uid': uid});

  /// Open account deletion requests; the rules let only the owner read them.
  Stream<List<DeletionRequest>> deletionRequests() {
    final custom = _deletions;
    if (custom != null) return custom();
    try {
      return _storeDeletions();
    } catch (error) {
      return Stream.error(error);
    }
  }

  Stream<List<DeletionRequest>> _storeDeletions() =>
      (_store ?? ClinicStore.instance)
          .collection('account_deletion_requests')
          .where('status', isEqualTo: 'pending')
          .snapshots()
          .map(
            (s) =>
                [
                  for (final d in s.docs)
                    DeletionRequest(
                      uid: d.id,
                      email: '${d.data()['email'] ?? ''}',
                      role: '${d.data()['role'] ?? ''}',
                      reason: '${d.data()['reason'] ?? ''}',
                      requestedAt: _date(d.data()['requested_at']),
                    ),
                ]..sort(
                  (a, b) => (a.requestedAt ?? DateTime(0)).compareTo(
                    b.requestedAt ?? DateTime(0),
                  ),
                ),
          );
}

int _int(Object? v) => v is num ? v.toInt() : 0;
double _num(Object? v) => v is num ? v.toDouble() : 0;
DateTime? _date(Object? v) {
  try {
    return (v as dynamic)?.toDate() as DateTime?;
  } catch (_) {
    return v is DateTime ? v : null;
  }
}
