import 'package:clinic_solution/features/owner/data/owner_dashboard_repository.dart';
import 'package:clinic_solution/features/owner/presentation/owner_console.dart';

const ownerStatsFixture = <String, dynamic>{
  'totals': {
    'clinics': 3,
    'active_clinics': 2,
    'patients': 1240,
    'staff': 19,
    'appointments_30d': 862,
    'pending_signups': 1,
    'deletion_requests': 1,
    'mrr_paise': 499800,
    'plan_paid_30d_paise': 349900,
    'paying_clinics': 2,
  },
  'clinics': [
    {
      'id': 'c1',
      'name': 'Maruti Clinic',
      'code': 'maruti',
      'patients': 40,
      'staff': 3,
      'appointments_30d': 62,
      'records_this_month': 90,
      'record_limit': 100,
      'plan': 'Free',
      'plan_status': 'none',
    },
    {
      'id': 'c2',
      'name': 'Shanti Clinic',
      'patients': 900,
      'staff': 12,
      'appointments_30d': 640,
      'plan': 'Clinic',
      'plan_status': 'pending',
      'mrr_paise': 349900,
    },
    {
      'id': 'c3',
      'name': 'Sunrise Dental',
      'active': false,
      'patients': 300,
      'staff': 4,
      'plan': 'Solo',
      'plan_status': 'active',
      'mrr_paise': 149900,
    },
  ],
  'leftovers': [
    {'id': 'ghost', 'name': 'Gone Clinic'},
  ],
  'trash': [
    {
      'id': 't1',
      'name': 'Old Clinic',
      'deleted_at': '2026-12-20T10:00:00.000Z',
      'erase_at': '2027-03-15T10:00:00.000Z',
    },
  ],
};

const billingFixture = <String, dynamic>{
  'enforce_plans': false,
  'plans': {
    'free': {
      'name': 'Free',
      'amount_paise': 0,
      'limits': {'doctors': 1, 'staff': 2, 'clinical_records_per_month': 100},
    },
    'solo_monthly': {
      'name': 'Solo',
      'amount_paise': 149900,
      'interval': 'monthly',
      'razorpay_plan_id': 'plan_A',
      'limits': {'doctors': 1, 'staff': 5},
      'features': {'ai_drafts': true},
    },
    'clinic_monthly': {
      'name': 'Clinic',
      'amount_paise': 349900,
      'interval': 'monthly',
      'limits': {'doctors': 5, 'staff': 10, 'locations': 2},
    },
  },
};

const _detail = <String, dynamic>{
  'id': 'c1',
  'name': 'Maruti Clinic',
  'code': 'maruti',
  'phone': '+91 90000 00000',
  'address': 'Ring Road, Surat',
  'active': true,
  'created_at': '2026-12-10T08:00:00.000Z',
  'parent_clinic_id': '',
  'plan': {
    'code': 'free',
    'name': 'Free',
    'limits': {'doctors': 1, 'staff': 2, 'clinical_records_per_month': 100},
  },
  'team': [
    {
      'uid': 'u1',
      'name': 'Asha Mehta',
      'email': 'asha@example.com',
      'phone': '',
      'roles': ['clinic_admin'],
      'status': 'approved',
    },
  ],
  'payments': [
    {
      'id': 'p',
      'plan_name': 'Solo',
      'amount_paise': 149900,
      'received_at': '2026-12-11T08:00:00.000Z',
    },
  ],
  'branches': [
    {'id': 'b1', 'name': 'Maruti East', 'active': true},
  ],
  'note': 'Pilot clinic',
};

const _accounts = <String, dynamic>{
  'total': 3,
  'accounts': [
    {
      'uid': 'n1',
      'name': 'Ravi Shah',
      'email': 'ravi@example.com',
      'phone': '',
      'role': 'doctor',
      'status': 'pending',
      'requested_clinic': 'Shah Clinic',
      'email_verified': false,
    },
    {
      'uid': 'u1',
      'name': 'Asha Mehta',
      'email': 'asha@example.com',
      'phone': '',
      'role': 'clinic_admin',
      'roles': ['doctor', 'receptionist'],
      'status': 'approved',
      'clinic_ids': ['c1'],
      'last_sign_in': '2026-12-21T08:00:00.000Z',
      'email_verified': true,
    },
    {
      'uid': 'o',
      'name': 'Owner',
      'email': 'owner@example.com',
      'phone': '',
      'role': 'platform_owner',
      'status': 'approved',
      'email_verified': true,
    },
  ],
};

/// Answers owner actions from fixtures and remembers what was asked.
class FakeOwnerServer {
  final calls = <Map<String, Object?>>[];
  final refuse = <String, Object>{};
  Map<String, dynamic> statsAnswer = ownerStatsFixture;

  late final console = OwnerConsole(
    repository: OwnerDashboardRepository(
      call: (input) async {
        calls.add(input);
        final action = '${input['action']}';
        if (refuse[action] case final Object error) throw error;
        return switch (action) {
          'stats' => statsAnswer,
          'clinicDetail' => _detail,
          'accounts' => _accounts,
          _ => {'status': 'saved'},
        };
      },
      deletions: () => Stream.value(const [
        DeletionRequest(uid: 'u9', email: 'gone@example.com', role: 'patient'),
      ]),
    ),
  );

  Map<String, Object?>? last(String action) =>
      calls.where((c) => c['action'] == action).lastOrNull;
}
