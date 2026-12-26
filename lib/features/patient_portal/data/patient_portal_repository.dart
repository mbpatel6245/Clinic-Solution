import 'package:clinic_solution/core/store/store.dart';

import '../../../core/platform/scoped_clinic_callable.dart';

/// Message topics. Reception handles logistics; clinical stays with clinicians.
const portalTopics = ['appointment', 'billing', 'general', 'clinical'];
const logisticsTopics = ['appointment', 'billing', 'general'];

/// Patient fields a patient may ask the clinic to correct.
const portalCorrectionFields = [
  'phone',
  'email',
  'address',
  'first_name',
  'last_name',
  'date_of_birth',
  'gender',
  'clinical_record',
];

DateTime? _date(Object? value) => value is Timestamp
    ? value.toDate()
    : value is DateTime
    ? value
    : null;
int _int(Object? value) => value is num ? value.toInt() : 0;
double _num(Object? value) => value is num ? value.toDouble() : 0;

class PortalMessage {
  const PortalMessage({
    required this.id,
    required this.text,
    required this.topic,
    required this.fromPatient,
    required this.senderName,
    this.sentAt,
    this.handoffNote = '',
    this.routedByName = '',
  });
  factory PortalMessage.fromMap(Map<String, dynamic> data, String id) =>
      PortalMessage(
        id: id,
        text: '${data['text'] ?? ''}',
        topic: '${data['topic'] ?? 'general'}',
        fromPatient: data['sender_role'] == 'patient',
        senderName: '${data['sender_name'] ?? ''}',
        sentAt: _date(data['sent_at']),
        handoffNote: '${data['handoff_note'] ?? ''}',
        routedByName: '${data['routed_by_name'] ?? ''}',
      );
  final String id, text, topic, senderName;

  /// Figma 61: front-desk note when the message was routed to clinicians.
  final String handoffNote, routedByName;
  final bool fromPatient;
  final DateTime? sentAt;
}

class PortalConversation {
  const PortalConversation({
    required this.patientId,
    required this.patientName,
    this.lastMessageAt,
    this.unreadForStaff = 0,
    this.unreadForPatient = 0,
    this.hasClinical = false,
    this.lastFromPatient = false,
  });
  factory PortalConversation.fromMap(Map<String, dynamic> data, String id) =>
      PortalConversation(
        patientId: id,
        patientName: '${data['patient_name'] ?? ''}',
        lastMessageAt: _date(data['last_message_at']),
        unreadForStaff: _int(data['unread_for_staff']),
        unreadForPatient: _int(data['unread_for_patient']),
        hasClinical: data['has_clinical'] == true,
        lastFromPatient: data['last_sender_role'] == 'patient',
      );
  final String patientId, patientName;
  final DateTime? lastMessageAt;
  final int unreadForStaff, unreadForPatient;
  final bool hasClinical, lastFromPatient;
}

class PortalRequest {
  const PortalRequest({
    required this.id,
    required this.kind,
    required this.scope,
    required this.status,
    required this.patientId,
    this.patientName = '',
    this.appointmentId = '',
    this.originalStart,
    this.proposedStart,
    this.offeredStart,
    this.invoiceId = '',
    this.invoiceTotal = 0,
    this.invoicePaid = 0,
    this.approvedAmount,
    this.field = '',
    this.proposedValue = '',
    this.reason = '',
    this.reviewNote = '',
    this.createdAt,
  });
  factory PortalRequest.fromMap(Map<String, dynamic> data, String id) =>
      PortalRequest(
        id: id,
        kind: '${data['kind'] ?? ''}',
        scope: '${data['scope'] ?? 'logistics'}',
        status: '${data['status'] ?? 'pending'}',
        patientId: '${data['patient_id'] ?? ''}',
        patientName: '${data['patient_name'] ?? ''}',
        appointmentId: '${data['appointment_id'] ?? ''}',
        originalStart: _date(data['original_start']),
        proposedStart: _date(data['proposed_start']),
        offeredStart: _date(data['offered_start']),
        invoiceId: '${data['invoice_id'] ?? ''}',
        invoiceTotal: _num(data['invoice_total']),
        invoicePaid: _num(data['invoice_paid']),
        approvedAmount: data['approved_amount'] is num
            ? (data['approved_amount'] as num).toDouble()
            : null,
        field: '${data['field'] ?? ''}',
        proposedValue: '${data['proposed_value'] ?? ''}',
        reason: '${data['reason'] ?? ''}',
        reviewNote: '${data['review_note'] ?? ''}',
        createdAt: _date(data['created_at']),
      );
  final String id, kind, scope, status, patientId, patientName;
  final String appointmentId, field, proposedValue, reason, reviewNote;
  final DateTime? originalStart, proposedStart, offeredStart, createdAt;

  /// Billing reviews (Figma 66/67): the invoice and what it showed when asked.
  final String invoiceId;
  final double invoiceTotal, invoicePaid;

  /// The amount a clinic approved for a billing review, if any. Approval is
  /// a decision only; the refund itself is recorded on the invoice.
  final double? approvedAmount;
  bool get pending => status == 'pending';

  /// The clinic offered another time; the patient has not answered yet.
  bool get offered => status == 'offered';

  /// Still waiting on someone: the clinic or the patient.
  bool get open => pending || offered;
}

class PortalConsents {
  const PortalConsents({
    this.sms = false,
    this.whatsapp = false,
    this.email = false,
    this.shareRecords = false,
    this.saved = false,
  });
  factory PortalConsents.fromMap(Map<String, dynamic>? data) => data == null
      ? const PortalConsents()
      : PortalConsents(
          sms: data['sms'] == true,
          whatsapp: data['whatsapp'] == true,
          email: data['email'] == true,
          shareRecords: data['share_records'] == true,
          saved: true,
        );
  final bool sms, whatsapp, email, shareRecords, saved;
  Map<String, bool> toMap() => {
    'sms': sms,
    'whatsapp': whatsapp,
    'email': email,
    'share_records': shareRecords,
  };
  PortalConsents copyWith({
    bool? sms,
    bool? whatsapp,
    bool? email,
    bool? shareRecords,
  }) => PortalConsents(
    sms: sms ?? this.sms,
    whatsapp: whatsapp ?? this.whatsapp,
    email: email ?? this.email,
    shareRecords: shareRecords ?? this.shareRecords,
    saved: saved,
  );
}

/// Failure codes match the server's: `unavailable`/uncertain replies mean the
/// command may or may not have landed, so the caller retries with the same ID.
class PortalFailure implements Exception {
  const PortalFailure(this.code, {this.uncertain = false});
  final String code;
  final bool uncertain;
}

typedef PortalCommand =
    Future<Map<String, dynamic>> Function(Map<String, Object?> input);

/// Reads come from the store (cached offline); every change goes through the
/// audited `patientPortalCommand` function, so the server stays the only writer.
class PatientPortalRepository {
  PatientPortalRepository(
    this.clinicId, {
    ClinicStore? store,
    PortalCommand? command,
  }) : _db = store ?? ClinicStore.instance,
       _command = command ?? _callable(clinicId);

  static PortalCommand _callable(String clinicId) {
    ScopedClinicCallable? transport;
    return (input) {
      transport ??= ScopedClinicCallable(clinicId);
      return transport!.call('patientPortalCommand', input);
    };
  }

  final String clinicId;
  final ClinicStore _db;
  final PortalCommand _command;

  DocumentReference<Map<String, dynamic>> get _clinic =>
      _db.collection('clinics').doc(clinicId);
  CollectionReference<Map<String, dynamic>> get _conversations =>
      _clinic.collection('patient_conversations');

  /// A fresh operation ID. Keep it for retries of the same action.
  String newOperationId() => _clinic.collection('portal_receipts').doc().id;

  Stream<PortalConversation?> conversation(String patientId) => _conversations
      .doc(patientId)
      .snapshots()
      .map(
        (doc) =>
            doc.exists ? PortalConversation.fromMap(doc.data()!, doc.id) : null,
      );

  Stream<List<PortalConversation>> conversations() => _conversations
      .orderBy('last_message_at', descending: true)
      .limit(100)
      .snapshots()
      .map(
        (s) => s.docs
            .map((d) => PortalConversation.fromMap(d.data(), d.id))
            .toList(),
      );

  /// Newest last. Reception queries only logistics topics, which is also
  /// what the rules allow it to read.
  Stream<List<PortalMessage>> messages(
    String patientId, {
    bool logisticsOnly = false,
  }) {
    Query<Map<String, dynamic>> query = _conversations
        .doc(patientId)
        .collection('messages');
    if (logisticsOnly) query = query.where('topic', whereIn: logisticsTopics);
    return query
        .orderBy('sent_at', descending: true)
        .limit(200)
        .snapshots()
        .map(
          (s) =>
              s.docs.map((d) => PortalMessage.fromMap(d.data(), d.id)).toList()
                ..sort(
                  (a, b) => (a.sentAt ?? DateTime(9999)).compareTo(
                    b.sentAt ?? DateTime(9999),
                  ),
                ),
        );
  }

  Stream<List<PortalRequest>> requestsForPatient(String patientId) => _requests(
    _clinic
        .collection('patient_requests')
        .where('patient_id', isEqualTo: patientId),
  );

  /// [scope] narrows the list to one review queue; reception always gets
  /// logistics only, and accounts staff may only read 'billing'.
  Stream<List<PortalRequest>> pendingRequests({
    bool logisticsOnly = false,
    String? scope,
  }) {
    Query<Map<String, dynamic>> query = _clinic
        .collection('patient_requests')
        .where('status', isEqualTo: 'pending');
    final only = logisticsOnly ? 'logistics' : scope;
    if (only != null) query = query.where('scope', isEqualTo: only);
    return _requests(query);
  }

  Stream<List<PortalRequest>> _requests(Query<Map<String, dynamic>> query) =>
      query.snapshots().map(
        (s) =>
            s.docs.map((d) => PortalRequest.fromMap(d.data(), d.id)).toList()
              ..sort(
                (a, b) => (b.createdAt ?? DateTime(9999)).compareTo(
                  a.createdAt ?? DateTime(9999),
                ),
              ),
      );

  Stream<PortalConsents> consents(String patientId) => _clinic
      .collection('patient_consents')
      .doc(patientId)
      .snapshots()
      .map((doc) => PortalConsents.fromMap(doc.data()));

  Future<Map<String, dynamic>> _run(
    String kind,
    String operationId,
    Map<String, Object?> input,
  ) async {
    try {
      return await _command({
        ...input,
        'kind': kind,
        'operationId': operationId,
        'clinicId': clinicId,
      });
    } on ClinicCallableFailure catch (e) {
      throw PortalFailure(e.code, uncertain: e.uncertain);
    }
  }

  /// Whether another visit already holds [start]. When the server cannot
  /// tell, the request goes ahead and the clinic arranges the time.
  Future<bool> timeTaken(DateTime start) async {
    try {
      final result = await _run('checkTime', newOperationId(), {
        'start': start.toUtc().toIso8601String(),
      }).timeout(const Duration(seconds: 5));
      return result['status'] == 'taken';
    } catch (_) {
      return false;
    }
  }

  Future<void> sendMessage({
    required String operationId,
    required String topic,
    required String text,
    String? patientId,
  }) => _run('sendMessage', operationId, {
    'topic': topic,
    'text': text.trim(),
    'patientId': ?patientId,
  });

  /// Figma 61: hands a patient's clinical question in a logistics thread to
  /// the clinicians. Returns the next visit's doctor, or null when the
  /// patient has no upcoming visit with a doctor.
  Future<({String? clinician, DateTime? nextVisit})> routeToClinician({
    required String operationId,
    required String patientId,
    required String messageId,
    required String note,
  }) async {
    final result = await _run('routeToClinician', operationId, {
      'patientId': patientId,
      'messageId': messageId,
      'note': note.trim(),
    });
    final name = result['assignedClinicianName'];
    return (
      clinician: name is String && name.isNotEmpty ? name : null,
      nextVisit: DateTime.tryParse('${result['nextVisitAt'] ?? ''}'),
    );
  }

  Future<void> markRead({String? patientId}) =>
      _run('markRead', newOperationId(), {'patientId': ?patientId});

  Future<void> requestChange({
    required String operationId,
    required String appointmentId,
    required bool cancel,
    required String reason,
    DateTime? start,
  }) => _run('requestChange', operationId, {
    'appointmentId': appointmentId,
    'change': cancel ? 'cancel' : 'reschedule',
    'reason': reason.trim(),
    if (!cancel && start != null) 'start': start.toUtc().toIso8601String(),
  });

  Future<void> withdraw(String requestId) =>
      _run('withdrawRequest', newOperationId(), {'requestId': requestId});

  Future<void> review({
    required String operationId,
    required String requestId,
    required bool approve,
    String note = '',
  }) => _run('reviewRequest', operationId, {
    'requestId': requestId,
    'decision': approve ? 'approve' : 'decline',
    'note': note.trim(),
  });

  /// Figma 58: offer the patient another time instead of the one they asked.
  /// The booking does not move until the patient accepts (59).
  Future<void> offer({
    required String operationId,
    required String requestId,
    required DateTime start,
    required String note,
  }) => _run('reviewRequest', operationId, {
    'requestId': requestId,
    'decision': 'offer',
    'start': start.toUtc().toIso8601String(),
    'note': note.trim(),
  });

  /// Figma 59: the patient accepts or declines the clinic's offered time.
  Future<void> respondOffer({
    required String operationId,
    required String requestId,
    required bool accept,
  }) => _run('respondOffer', operationId, {
    'requestId': requestId,
    'accept': accept,
  });

  /// Figma 64: ask the clinic for a copy of the patient's own records.
  Future<void> requestDataCopy({
    required String operationId,
    required String scope,
    String reason = '',
  }) => _run('requestDataCopy', operationId, {
    'scope': scope.trim(),
    'reason': reason.trim(),
  });

  /// Figma 66: ask the clinic to review one of the patient's bills.
  /// [type] is refund, correction or question.
  Future<void> requestBillingReview({
    required String operationId,
    required String invoiceId,
    required String type,
    required String reason,
  }) => _run('requestBillingReview', operationId, {
    'invoiceId': invoiceId,
    'type': type,
    'reason': reason.trim(),
  });

  /// Billing review decision with an optional approved amount.
  Future<void> reviewBilling({
    required String operationId,
    required String requestId,
    required bool approve,
    required String note,
    double? amount,
  }) => _run('reviewRequest', operationId, {
    'requestId': requestId,
    'decision': approve ? 'approve' : 'decline',
    'note': note.trim(),
    'amount': ?amount,
  });

  Future<void> requestCorrection({
    required String operationId,
    required String field,
    required String proposedValue,
    String reason = '',
  }) => _run('requestCorrection', operationId, {
    'field': field,
    'proposedValue': proposedValue.trim(),
    'reason': reason.trim(),
  });

  Future<void> updateConsent(String operationId, PortalConsents consents) =>
      _run('updateConsent', operationId, {'consents': consents.toMap()});
}
