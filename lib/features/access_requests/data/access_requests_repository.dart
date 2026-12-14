import 'package:clinic_solution/core/store/store.dart';

import '../../../core/platform/scoped_clinic_callable.dart';

/// Figma 65: what a staff member asked for, and the administrator's answer.
class AccessRequest {
  const AccessRequest({
    required this.id,
    required this.requesterUid,
    required this.requesterName,
    required this.requesterRoles,
    required this.task,
    required this.detail,
    required this.status,
    this.version = 1,
    this.reviewNote = '',
    this.reviewedByName = '',
    this.history = const [],
    this.createdAt,
  });

  factory AccessRequest.fromMap(Map<String, dynamic> data, String id) =>
      AccessRequest(
        id: id,
        requesterUid: '${data['requester_uid'] ?? ''}',
        requesterName: '${data['requester_name'] ?? ''}',
        requesterRoles: [
          for (final r in (data['requester_roles'] as List? ?? const [])) '$r',
        ],
        task: '${data['task'] ?? 'other'}',
        detail: '${data['detail'] ?? ''}',
        status: '${data['status'] ?? 'pending'}',
        version: (data['version'] as num?)?.toInt() ?? 1,
        reviewNote: '${data['review_note'] ?? ''}',
        reviewedByName: '${data['reviewed_by_name'] ?? ''}',
        history: [
          for (final h in (data['history'] as List? ?? const []))
            if (h is Map) Map<String, dynamic>.from(h),
        ],
        createdAt: _date(data['created_at']),
      );

  final String id, requesterUid, requesterName, task, detail, status;
  final List<String> requesterRoles;
  final int version;
  final String reviewNote, reviewedByName;
  final List<Map<String, dynamic>> history;
  final DateTime? createdAt;

  bool get open => status == 'pending' || status == 'needs_info';
}

DateTime? _date(Object? value) => value is Timestamp
    ? value.toDate()
    : value is DateTime
    ? value
    : null;

const accessTasks = [
  'administration',
  'billing',
  'reports',
  'scheduling',
  'inventory',
  'other',
];

typedef AccessCommand =
    Future<Map<String, dynamic>> Function(Map<String, Object?> input);

/// Reads come from the store; every change goes through the audited
/// `accessRequestCommand`, which never changes anyone's roles.
class AccessRequestsRepository {
  AccessRequestsRepository(
    this.clinicId, {
    ClinicStore? store,
    AccessCommand? command,
  }) : _db = store ?? ClinicStore.instance,
       _command = command ?? _callable(clinicId);

  static AccessCommand _callable(String clinicId) {
    ScopedClinicCallable? transport;
    return (input) {
      transport ??= ScopedClinicCallable(clinicId);
      return transport!.call('accessRequestCommand', input);
    };
  }

  final String clinicId;
  final ClinicStore _db;
  final AccessCommand _command;

  CollectionReference<Map<String, dynamic>> get _requests =>
      _db.collection('clinics').doc(clinicId).collection('access_requests');

  String newOperationId() => _requests.doc().id;

  Stream<List<AccessRequest>> mine(String uid) =>
      _list(_requests.where('requester_uid', isEqualTo: uid));

  /// Waiting for an administrator (not those waiting on the requester).
  Stream<List<AccessRequest>> pending() =>
      _list(_requests.where('status', isEqualTo: 'pending'));

  Stream<List<AccessRequest>> _list(Query<Map<String, dynamic>> query) =>
      query.snapshots().map(
        (s) =>
            s.docs.map((d) => AccessRequest.fromMap(d.data(), d.id)).toList()
              ..sort(
                (a, b) => (b.createdAt ?? DateTime(9999)).compareTo(
                  a.createdAt ?? DateTime(9999),
                ),
              ),
      );

  Future<Map<String, dynamic>> _run(
    String action,
    String operationId,
    Map<String, Object?> input,
  ) => _command({
    ...input,
    'action': action,
    'operationId': operationId,
    'clinicId': clinicId,
  });

  Future<void> request({
    required String operationId,
    required String task,
    required String detail,
  }) => _run('request', operationId, {'task': task, 'detail': detail.trim()});

  /// [decision] is approve, decline or more_info. [version] guards against
  /// deciding on a request another administrator already changed.
  Future<void> decide({
    required String operationId,
    required AccessRequest request,
    required String decision,
    required String note,
  }) => _run('decide', operationId, {
    'requestId': request.id,
    'decision': decision,
    'note': note.trim(),
    'version': request.version,
  });

  Future<void> reply({
    required String operationId,
    required String requestId,
    required String detail,
  }) => _run('reply', operationId, {
    'requestId': requestId,
    'detail': detail.trim(),
  });

  Future<void> withdraw(String requestId) =>
      _run('withdraw', newOperationId(), {'requestId': requestId});
}
