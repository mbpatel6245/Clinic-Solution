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
    this.paidUsage = const {},
    this.aiCreditsUsed = 0,
    this.aiCreditsAllowance,
    this.aiTopupBalance = 0,
    this.mrrPaise = 0,
    this.planPaid30dPaise = 0,
    this.grantUntil,
    this.parentClinicId = '',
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
    paidUsage: _counts(m['paid_usage']),
    aiCreditsUsed: _int(m['ai_credits_used']),
    aiCreditsAllowance: m['ai_credits_allowance'] is num
        ? (m['ai_credits_allowance'] as num).toInt()
        : null,
    aiTopupBalance: _int(m['ai_topup_balance']),
    mrrPaise: _int(m['mrr_paise']),
    planPaid30dPaise: _int(m['plan_paid_30d_paise']),
    grantUntil: m['grant_until'] is num
        ? (m['grant_until'] as num).toInt()
        : null,
    parentClinicId: '${m['parent_clinic_id'] ?? ''}',
  );

  /// Plan income a month and plan payments in 30 days, in paise.
  final int mrrPaise, planPaid30dPaise;

  /// End of a plan the owner gave (seconds), 0 without an end, null without one.
  final int? grantUntil;
  final String parentClinicId;

  /// Razorpay could not renew the plan: the clinic needs a call.
  bool get paymentDue => planStatus == 'pending' || planStatus == 'halted';

  /// AI credits used this month, the month's plan allowance (null before
  /// the first AI use) and unused top-up credits.
  final int aiCreditsUsed, aiTopupBalance;
  final int? aiCreditsAllowance;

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

  /// Paid-service uses this month by service key (`whatsapp`, `ai`, ...).
  /// A main clinic's numbers include its branches.
  final Map<String, int> paidUsage;

  /// Share of the monthly record limit used, 0 to 1, or null without a limit.
  double? get usage => recordLimit == null || recordLimit == 0
      ? null
      : (recordsThisMonth / recordLimit!).clamp(0, 1).toDouble();
}

class OwnerStats {
  const OwnerStats({
    required this.totals,
    required this.clinics,
    this.paidUsage = const {},
    this.paidConfigured = const {},
    this.trash = const [],
    this.leftovers = const [],
  });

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
    paidUsage: _counts(m['paid_usage']),
    paidConfigured: {
      for (final e in (m['paid_configured'] as Map? ?? const {}).entries)
        '${e.key}': e.value == true,
    },
    trash: [
      for (final t in (m['trash'] as List? ?? const []).cast<Map>())
        DeletedClinic(
          id: '${t['id']}',
          name: '${t['name'] ?? ''}',
          withMain: t['with_main'] == true,
          deletedAt: DateTime.tryParse('${t['deleted_at']}')?.toLocal(),
          eraseAt: DateTime.tryParse('${t['erase_at']}')?.toLocal(),
          kept: t['kept'] == true,
        ),
    ],
    leftovers: [
      for (final l in (m['leftovers'] as List? ?? const []).cast<Map>())
        DeletedClinic(id: '${l['id']}', name: '${l['name'] ?? l['id']}'),
    ],
  );

  /// Clinics that no longer exist but still have records stored.
  final List<DeletedClinic> leftovers;

  /// Deleted clinics that can still be restored.
  final List<DeletedClinic> trash;

  final Map<String, num> totals;
  final List<OwnerClinicStats> clinics;

  /// Paid-service uses this month across the platform, by service key.
  final Map<String, int> paidUsage;

  /// Whether each paid service is set up in the server's deploy settings.
  /// Missing from an older server: treated as set up.
  final Map<String, bool> paidConfigured;

  num total(String key) => totals[key] ?? 0;
}

class DeletedClinic {
  const DeletedClinic({
    required this.id,
    required this.name,
    this.withMain = false,
    this.deletedAt,
    this.eraseAt,
    this.kept = false,
  });
  final String id, name;

  /// A branch deleted together with its main clinic; it comes back with it.
  final bool withMain;
  final DateTime? deletedAt;

  /// When its records are erased by themselves. Null while [kept].
  final DateTime? eraseAt;

  /// The owner chose to keep the records past the 90 days.
  final bool kept;
}

/// Someone who registered a clinic and waits for the owner's approval. The
/// clinic itself is created when the owner approves.
class ClinicRequest {
  const ClinicRequest({
    required this.uid,
    required this.clinicName,
    this.name = '',
    this.email = '',
    this.phone = '',
    this.role = '',
    this.requestedAt,
  });
  final String uid, clinicName, name, email, phone, role;
  final DateTime? requestedAt;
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
       _call = call ?? _callable,
       _store = store;

  /// The transport refuses input for a clinic it was not opened for, so an
  /// action on a clinic opens it for that clinic.
  static Future<Map<String, dynamic>> _callable(
    Map<String, Object?> input,
  ) async {
    // Counting every clinic, or erasing one, can take a while.
    final transport = ScopedClinicCallable(
      '${input['clinicId'] ?? ''}',
      timeout: const Duration(minutes: 2),
    );
    try {
      return await transport.call('ownerDashboard', input);
    } finally {
      transport.close();
    }
  }

  /// One owner action by name (functions/src/owner_admin.ts).
  Future<Map<String, dynamic>> run(
    String action, [
    Map<String, Object?> input = const {},
  ]) => _call({'action': action, ...input});

  final OwnerCall _call;
  final ClinicStore? _store;
  final Stream<List<DeletionRequest>> Function()? _deletions;

  Future<OwnerStats> stats() async =>
      OwnerStats.fromMap(await _call({'action': 'stats'}));

  /// Clinics waiting for approval, oldest first. Invited staff are pending
  /// too, but asked for no clinic; they are approved on the Team page.
  Future<List<ClinicRequest>> clinicRequests() async {
    final answer = await run('accounts', {'status': 'pending'});
    return [
      for (final a in (answer['accounts'] as List? ?? const []).cast<Map>())
        if (a['status'] == 'pending' &&
            '${a['requested_clinic'] ?? ''}'.trim().isNotEmpty)
          ClinicRequest(
            uid: '${a['uid']}',
            clinicName: '${a['requested_clinic']}'.trim(),
            name: '${a['name'] ?? ''}',
            email: '${a['email'] ?? ''}',
            phone: '${a['phone'] ?? ''}',
            role: '${a['role'] ?? ''}',
            requestedAt: DateTime.tryParse('${a['created_at']}'),
          ),
    ]..sort(
      (a, b) => (a.requestedAt ?? DateTime(0)).compareTo(
        b.requestedAt ?? DateTime(0),
      ),
    );
  }

  /// Links a clinic's Razorpay Route account (acc_...); empty switches its
  /// paid video consults off.
  Future<void> setPayoutAccount(String clinicId, String accountId) => _call({
    'action': 'setPayoutAccount',
    'clinicId': clinicId,
    'accountId': accountId,
  });

  /// Gives a clinic free top-up AI credits (negative takes unused ones
  /// back). Returns the new top-up balance.
  /// Free pack video visits for a clinic; a negative number takes unused ones back.
  Future<int> grantVideoVisits(String clinicId, int visits) async {
    final r = await _call({
      'action': 'grantVideoVisits',
      'clinicId': clinicId,
      'visits': visits,
    });
    final balance = r['balance'];
    return balance is num ? balance.toInt() : 0;
  }

  Future<int> grantAiCredits(String clinicId, int credits) async {
    final r = await _call({
      'action': 'grantAiCredits',
      'clinicId': clinicId,
      'credits': credits,
    });
    final balance = r['balance'];
    return balance is num ? balance.toInt() : 0;
  }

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
Map<String, int> _counts(Object? v) => {
  for (final e in (v is Map ? v : const {}).entries) '${e.key}': _int(e.value),
};
double _num(Object? v) => v is num ? v.toDouble() : 0;
DateTime? _date(Object? v) {
  try {
    return (v as dynamic)?.toDate() as DateTime?;
  } catch (_) {
    return v is DateTime ? v : null;
  }
}
