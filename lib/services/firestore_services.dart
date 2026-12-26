import 'dart:async';
import 'dart:convert';

import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:flutter/widgets.dart';

import '../core/auth/app_role.dart';
import '../core/platform/scoped_clinic_callable.dart';
import '../core/utils/module_record_path.dart';
import '../data/datasources/stock_model.dart';
import '../data/datasources/clinical_models.dart';
import '../data/datasources/merge_visits.dart';
import '../data/datasources/enterprise_models.dart';
import '../data/datasources/record_correction.dart';
import '../data/datasources/user_model.dart';
import '../data/datasources/workflow_models.dart';
import '../data/datasources/prescription_print_settings.dart';
import '../features/referrals/domain/referral_letter.dart';
import '../data/datasources/patient_intake.dart';
import 'auth_services.dart';
import 'pending_write_tracker.dart';
import '../features/clinical/data/patient_prescription_stream.dart';

typedef OperationalCommand =
    Future<Map<String, dynamic>> Function(
      String clinicId,
      Map<String, Object?> input,
    );

class FirebaseFireStore with ChangeNotifier {
  FirebaseFireStore({
    ClinicStore? firestore,
    AuthService? authService,
    OperationalCommand? operationalCommand,
  }) : _db = firestore ?? ClinicStore.instance,
       _authService = authService ?? AuthService(),
       _operationalCommand = operationalCommand ?? _callOperational;

  static Future<Map<String, dynamic>> _callOperational(
    String clinicId,
    Map<String, Object?> input,
  ) async {
    final transport = ScopedClinicCallable(clinicId);
    try {
      return await transport.call('operationalCommand', input);
    } finally {
      transport.close();
    }
  }

  final OperationalCommand _operationalCommand;
  final ClinicStore _db;
  final AuthService _authService;
  bool _isLoading = true;

  static const String pathUser = "users";
  static const String pathStock = "stocks";
  static const String pathPatients = 'patients';
  static const String pathPrescriptions = 'prescriptions';
  static const String pathAppointments = 'appointments';
  static const String pathFinance = 'finance_entries';
  static const String pathInvoices = 'invoices';
  static const String pathVaccinations = 'vaccinations';
  static const String pathReminders = 'reminders';
  static const String pathAuditLogs = 'audit_logs';
  static const String pathTeamInvites = 'team_invites';

  String _activeClinicId = 'default-clinic';
  String get activeClinicId => _activeClinicId;

  void useClinic(String clinicId) {
    final normalized = clinicId.trim();
    if (normalized.isEmpty || normalized == _activeClinicId) return;
    _activeClinicId = normalized;
  }

  CollectionReference<Map<String, dynamic>> _collection(String path) {
    if (path == pathUser || path == 'clinics') return _db.collection(path);
    return _db.collection('clinics').doc(_activeClinicId).collection(path);
  }

  Future<List<Map<String, dynamic>>> exportModuleRecords(String path) async {
    final snapshot = await _collection(path).get();
    return snapshot.docs
        .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
        .toList();
  }

  Future<void> importModuleRecord(
    String path,
    Map<String, dynamic> data,
  ) async {
    final id = data.remove('id')?.toString() ?? '';
    final document = id.isEmpty
        ? _collection(path).doc()
        : _collection(path).doc(id);
    await _writeWithAudit(
      '$path.imported',
      document,
      (batch) => batch.set(document, data, SetOptions(merge: true)),
    );
  }

  bool get isLoading => _isLoading;
  List<UserModel> _users = [];

  List<UserModel> get users => _users;

  Future<void> _queueWrite(Future<void> operation) async {
    try {
      await operation.timeout(const Duration(seconds: 3));
    } on TimeoutException {
      // Firestore keeps the original operation queued in its persistent cache.
      // Observe late failures without keeping an offline form/dialog blocked.
      PendingWriteTracker.instance.track(operation);
      unawaited(
        operation.catchError((Object error, StackTrace stackTrace) {
          debugPrint('Queued Firestore write failed: $error');
        }),
      );
    }
  }

  /// Saves a clinical record and its change-log entry together, so a change
  /// cannot be stored without its entry, online or offline.
  Future<void> _writeWithAudit(
    String action,
    DocumentReference<Map<String, dynamic>> record,
    void Function(WriteBatch batch) write, {
    String patientId = '',
    String? clinicId,
    Map<String, dynamic> details = const {},
  }) {
    final batch = _db.batch();
    write(batch);
    batch.set(_auditDocument(clinicId), {
      ..._auditEntry(action, record.id, patientId: patientId),
      ...details,
    });
    return _queueWrite(batch.commit());
  }

  DocumentReference<Map<String, dynamic>> _auditDocument([String? clinicId]) =>
      _db
          .collection('clinics')
          .doc(clinicId ?? _activeClinicId)
          .collection(pathAuditLogs)
          .doc();

  Map<String, dynamic> _auditEntry(
    String action,
    String recordId, {
    String patientId = '',
  }) => {
    'action': action,
    'record_id': recordId,
    if (patientId.isNotEmpty) 'patient_id': patientId,
    'actor_id': _authService.currentUser?.uid ?? '',
    'created_at': FieldValue.serverTimestamp(),
  };

  Future<void> registerUserData(
    String email,
    String password,
    String name,
    String phone,
    String role,
    String clinicName, {
    String locale = 'en',
  }) async {
    final userCredential = await _authService.createUserWithEmailAndPassword(
      email,
      password,
    );
    final user = userCredential.user;
    if (user == null) {
      throw StateError('Authentication account was not created.');
    }
    try {
      final appRole = AppRole.fromValue(role);
      final patient = appRole == AppRole.patient;
      await _db.collection(pathUser).doc(user.uid).set({
        'name': name.trim(),
        'email': email.trim(),
        'email_normalized': email.trim().toLowerCase(),
        'phone': phone.trim(),
        'locale': locale,
        'role': role,
        if (!patient) 'requested_clinic_name': clinicName.trim(),
        'active_clinic_id': '',
        'clinic_ids': <String>[],
        'clinic_roles': <String, String>{},
        'status': patient ? 'approved' : 'pending',
        'createdAt': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      });
      // A delivery failure must not delete a successfully registered account.
      try {
        await _authService.sendEmailVerification(locale: locale);
      } on AuthException {
        debugPrint(
          'Verification email could not be sent; account was retained.',
        );
      }
      await ClinicAuth.instance.signOut();
    } catch (_) {
      await user.delete();
      await ClinicAuth.instance.signOut();
      rethrow;
    }
  }

  //---------------------------
  Future<void> deleteStock(String stockDocumentId) async {
    try {
      await deleteDocument(path: pathStock, id: stockDocumentId);
    } catch (e) {
      debugPrint('Error deleting stock: $e');
    }
  }

  Future<void> addNewStock(
    StockModel stock,
    Function successCallback,
    Function errorCallback,
  ) async {
    try {
      await _collection(pathStock).doc().set(stock.toFirestore());
      successCallback();
    } catch (e) {
      debugPrint('Error adding stock: $e');
      errorCallback(e);
    }
  }

  Future<void> updateStock(
    StockModel stock,
    String documentId,
    Function successCallback,
    Function errorCallback,
  ) async {
    try {
      final docRef = _collection(pathStock).doc(documentId);
      /*.withConverter(
        fromFirestore: StockModel.fromFirestore,
        toFirestore: (StockModel stockModel, options) => stockModel.toFirestore(),
      );*/
      await docRef.update(stock.toFirestore());
      successCallback();
      //await docRef.add(stock);
    } catch (e) {
      debugPrint('Error adding stock: $e');
      errorCallback(e);
    }
  }

  //---------------------------

  Stream<List<InventoryItem>> streamInventory() {
    return _collection(pathStock).snapshots().map((snapshot) {
      final items = snapshot.docs
          .map((doc) => InventoryItem.fromMap(doc.data(), doc.id))
          .where((item) => item.name.isNotEmpty)
          .toList();
      items.sort((a, b) {
        final aDate = a.updatedAt ?? a.createdAt ?? DateTime(1970);
        final bDate = b.updatedAt ?? b.createdAt ?? DateTime(1970);
        return bDate.compareTo(aDate);
      });
      return items;
    });
  }

  Future<void> saveInventoryItem(InventoryItem item) async {
    final data = item.toMap();
    if (item.id.isEmpty) {
      final document = _collection(pathStock).doc();
      await _queueWrite(document.set(data));
      return;
    }
    await _queueWrite(
      _collection(pathStock).doc(item.id).set(data, SetOptions(merge: true)),
    );
  }

  Future<void> adjustInventory(String id, double adjustment) async {
    final reference = _collection(pathStock).doc(id);
    await _queueWrite(
      reference.update({
        if (adjustment > 0) 'quantity_in': FieldValue.increment(adjustment),
        'remaining_quantity': FieldValue.increment(adjustment),
        'updated_at': FieldValue.serverTimestamp(),
      }),
    );
  }

  Future<void> removeInventoryItem(String id) =>
      _queueWrite(_collection(pathStock).doc(id).delete());

  /// Records a pharmacy sale. Online, a transaction re-checks stock on the
  /// server. Offline, the sale is checked against the cached stock level and
  /// queued as one atomic batch, flagged for reconciliation once it syncs.
  Future<void> sellInventoryItem(
    InventoryItem item, {
    required double quantity,
    required String patientName,
  }) async {
    if (quantity <= 0) throw StateError('Insufficient available stock.');
    final stockReference = _collection(pathStock).doc(item.id);
    final invoiceReference = _collection(pathInvoices).doc();
    Map<String, dynamic> invoice({required bool offline}) => {
      ...ClinicInvoice(
        patientName: patientName.trim().isEmpty
            ? 'Walk-in customer'
            : patientName,
        lines: [
          InvoiceLine(
            type: 'pharmacy',
            description: '${item.name} × $quantity',
            amount: item.mrp * quantity,
          ),
        ],
        issuedAt: DateTime.now(),
        amountPaid: item.mrp * quantity,
        status: InvoiceStatus.paid,
      ).toMap(),
      if (offline) 'recorded_offline': true,
    };
    final stockUpdate = {
      'remaining_quantity': FieldValue.increment(-quantity),
      'updated_at': FieldValue.serverTimestamp(),
    };

    DocumentSnapshot<Map<String, dynamic>>? serverSnapshot;
    try {
      serverSnapshot = await stockReference
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 4));
    } on TimeoutException {
      serverSnapshot = null;
    } on StoreException catch (error) {
      if (error.code != 'unavailable') rethrow;
      serverSnapshot = null;
    }

    if (serverSnapshot != null) {
      await _db.runTransaction((transaction) async {
        final snapshot = await transaction.get(stockReference);
        final remaining =
            double.tryParse('${snapshot.data()?['remaining_quantity']}') ?? 0;
        if (quantity > remaining) {
          throw StateError('Insufficient available stock.');
        }
        transaction.update(stockReference, stockUpdate);
        transaction.set(invoiceReference, invoice(offline: false));
      });
      return;
    }

    // Offline: the server could not be reached before any write started, so
    // no transaction is in flight and the queued batch cannot double-count.
    final cached = await stockReference.get(
      const GetOptions(source: Source.cache),
    );
    final remaining =
        double.tryParse('${cached.data()?['remaining_quantity']}') ??
        item.remainingQuantity;
    if (quantity > remaining) {
      throw StateError('Insufficient available stock.');
    }
    final batch = _db.batch()
      ..update(stockReference, stockUpdate)
      ..set(invoiceReference, invoice(offline: true));
    await _queueWrite(batch.commit());
  }

  Stream<List<PrescriptionModel>> streamPrescriptions() {
    return _collection(pathPrescriptions).snapshots().map((snapshot) {
      final items = snapshot.docs
          .map((doc) => PrescriptionModel.fromMap(doc.data(), doc.id))
          .toList();
      items.sort((a, b) {
        final aDate = a.visitDate ?? a.createdAt ?? DateTime(1970);
        final bDate = b.visitDate ?? b.createdAt ?? DateTime(1970);
        return bDate.compareTo(aDate);
      });
      return items;
    });
  }

  Stream<List<PatientModel>> streamPatients() {
    return _collection(pathPatients).snapshots().map((snapshot) {
      final patients = snapshot.docs
          .map((doc) => PatientModel.fromMap(doc.data(), doc.id))
          .toList();
      patients.sort((a, b) => a.fullName.compareTo(b.fullName));
      return patients;
    });
  }

  Stream<List<PrescriptionTemplate>> streamPrescriptionTemplates() =>
      _collection('prescription_templates')
          .orderBy('name')
          .snapshots()
          .map(
            (s) => s.docs
                .map((d) => PrescriptionTemplate.fromMap(d.data(), d.id))
                .toList(),
          );
  Future<void> savePrescriptionTemplate(PrescriptionTemplate value) =>
      _queueWrite(
        (value.id.isEmpty
                ? _collection('prescription_templates').doc()
                : _collection('prescription_templates').doc(value.id))
            .set(value.toMap()),
      );
  Stream<List<TreatmentPlan>> streamTreatmentPlans() =>
      _collection('treatment_plans').snapshots().map(
        (s) =>
            s.docs.map((d) => TreatmentPlan.fromMap(d.data(), d.id)).toList(),
      );
  Future<void> saveTreatmentPlan(TreatmentPlan value) {
    final document = value.id.isEmpty
        ? _collection('treatment_plans').doc()
        : _collection('treatment_plans').doc(value.id);
    return _writeWithAudit(
      'treatment_plan.saved',
      document,
      (batch) => batch.set(document, value.toMap()),
      patientId: value.patientId,
    );
  }

  Future<PrescriptionPrintSettings> getPrescriptionPrintSettings() async =>
      PrescriptionPrintSettings.fromMap(
        (await _collection(
              'settings',
            ).doc('prescription_print').get()).data() ??
            {},
      );

  Future<void> savePrescriptionPrintSettings(PrescriptionPrintSettings value) =>
      _collection('settings').doc('prescription_print').set(value.toMap());

  Stream<List<TreatmentSittingLog>> streamTreatmentSittingLogs(String planId) =>
      _collection('treatment_plans')
          .doc(planId)
          .collection('sitting_logs')
          .orderBy('performed_at')
          .snapshots()
          .map(
            (s) => s.docs
                .map((d) => TreatmentSittingLog.fromMap(d.data(), d.id))
                .toList(),
          );

  /// Re-reads the current plan inside a transaction. Simultaneous completion
  /// of different sittings cannot overwrite each other's progress or notes.
  Future<void> logTreatmentSitting({
    required String planId,
    required int sittingIndex,
    required String workDone,
    required String notes,
    required DateTime performedAt,
  }) async {
    final uid = _authService.currentUser?.uid;
    if (uid == null ||
        workDone.trim().isEmpty ||
        workDone.length > 4000 ||
        notes.length > 10000) {
      throw ArgumentError('Invalid sitting log.');
    }
    final planRef = _collection('treatment_plans').doc(planId);
    final logRef = planRef.collection('sitting_logs').doc('$sittingIndex');
    await _db.runTransaction((tx) async {
      final snapshot = await tx.get(planRef), existing = await tx.get(logRef);
      if (!snapshot.exists || existing.exists) {
        throw StateError('Sitting was already logged or plan is unavailable.');
      }
      final plan = TreatmentPlan.fromMap(snapshot.data()!, snapshot.id);
      if (plan.status != TreatmentPlanStatus.active ||
          sittingIndex < 0 ||
          sittingIndex >= plan.sittings.length ||
          plan.sittings[sittingIndex].completed) {
        throw StateError('Sitting is unavailable.');
      }
      final sittings = [...plan.sittings];
      sittings[sittingIndex] = sittings[sittingIndex].withCompleted(true);
      tx.update(planRef, {
        'sittings': sittings.map((s) => s.toMap()).toList(),
        'updated_at': FieldValue.serverTimestamp(),
      });
      tx.set(logRef, {
        'sitting_index': sittingIndex,
        'work_done': workDone.trim(),
        'notes': notes.trim(),
        'performed_at': Timestamp.fromDate(performedAt),
        'author_id': uid,
        'recorded_at': FieldValue.serverTimestamp(),
      });
      tx.set(
        _auditDocument(),
        _auditEntry(
          'treatment_sitting.saved',
          planId,
          patientId: plan.patientId,
        ),
      );
    });
  }

  Future<void> changeTreatmentPlanStatus(
    String planId,
    TreatmentPlanStatus status,
  ) async {
    final ref = _collection('treatment_plans').doc(planId);
    await _db.runTransaction((tx) async {
      final snapshot = await tx.get(ref);
      if (!snapshot.exists) throw StateError('Plan unavailable.');
      tx.update(ref, {
        'status': status.name,
        'updated_at': FieldValue.serverTimestamp(),
      });
      tx.set(
        _auditDocument(),
        _auditEntry('treatment_plan.${status.name}', planId),
      );
    });
  }

  /// Numeric results; [includeText] adds results written as words, which a
  /// chart cannot show.
  Stream<List<LabObservation>> streamLabObservations({
    bool includeText = false,
  }) => _collection('laboratory')
      .where(
        'record_type',
        whereIn: ['observation', if (includeText) 'text_observation'],
      )
      .snapshots()
      .map(
        (s) =>
            s.docs
                .where((d) => d.data()['superseded'] != true)
                .map((d) => LabObservation.fromMap(d.data(), d.id))
                .toList()
              ..sort((a, b) => b.reportedAt.compareTo(a.reportedAt)),
      );
  Future<void> saveLabObservation(LabObservation value) {
    final document = value.id.isEmpty
        ? _collection('laboratory').doc()
        : _collection('laboratory').doc(value.id);
    return _writeWithAudit(
      'lab_result.saved',
      document,
      (batch) => batch.set(document, value.toMap()),
      patientId: value.patientId,
    );
  }

  Stream<List<StaffMessage>> streamStaffMessages() =>
      _collection('staff_messages')
          .orderBy('sent_at', descending: true)
          .limit(50)
          .snapshots()
          .map(
            (s) => s.docs
                .map((d) => StaffMessage.fromMap(d.data(), d.id))
                .toList(),
          );
  Future<void> sendStaffMessage(String text, String senderName) => _queueWrite(
    _collection('staff_messages').doc().set({
      'text': text.trim(),
      'sender_name': senderName,
      'sender_id': ClinicAuth.instance.currentUser!.uid,
      'sent_at': FieldValue.serverTimestamp(),
    }),
  );

  /// Register a profile without creating a visit, invoice or queue entry.
  Future<void> savePatientProfile(PatientModel patient) {
    final document = patient.id.isEmpty
        ? _collection(pathPatients).doc()
        : _collection(pathPatients).doc(patient.id);
    return _writeWithAudit(
      'patient.saved',
      document,
      (batch) => batch.set(document, patient.toMap(), SetOptions(merge: true)),
      patientId: document.id,
    );
  }

  String createPatientId() => _collection(pathPatients).doc().id;
  Stream<PatientModel?> streamPatientProfile(String id) =>
      _collection(pathPatients)
          .doc(id)
          .snapshots()
          .map(
            (doc) =>
                doc.exists ? PatientModel.fromMap(doc.data()!, doc.id) : null,
          );

  Future<void> reviewPatientContactEdit({
    required String clinicId,
    required PatientModel patient,
    required String phone,
    required String address,
    required String reason,
  }) async {
    final userId = _authService.currentUser?.uid;
    if (userId == null ||
        clinicId != _activeClinicId ||
        patient.id.isEmpty ||
        reason.trim().length < 5 ||
        reason.length > 500 ||
        address.length > 2000 ||
        (phone.isNotEmpty && !RegExp(r'^\+[1-9]\d{5,14}$').hasMatch(phone))) {
      throw const PatientEntryException('saveError');
    }
    final clinic = _db.collection('clinics').doc(clinicId);
    final reference = clinic.collection(pathPatients).doc(patient.id);
    final audit = clinic.collection(pathAuditLogs).doc();
    await _db.runTransaction((tx) async {
      if (_activeClinicId != clinicId ||
          _authService.currentUser?.uid != userId) {
        throw const PatientEntryException('clinicChanged');
      }
      final snapshot = await tx.get(reference);
      if (_activeClinicId != clinicId ||
          _authService.currentUser?.uid != userId) {
        throw const PatientEntryException('clinicChanged');
      }
      final data = snapshot.data();
      if (data == null ||
          (data['phone'] ?? data['mobile'] ?? '') != patient.phone ||
          (data['address'] ?? '') != patient.address) {
        throw const PatientEntryException('saveError');
      }
      if (phone == patient.phone && address == patient.address) return;
      tx.update(reference, {
        'phone': phone,
        'address': address,
        'updated_at': FieldValue.serverTimestamp(),
      });
      tx.set(audit, {
        'action': 'patient_contact_review',
        'patient_id': patient.id,
        'actor_id': userId,
        'reason': reason.trim(),
        'before': {'phone': patient.phone, 'address': patient.address},
        'after': {'phone': phone, 'address': address},
        'created_at': FieldValue.serverTimestamp(),
      });
    });
  }

  String createAppointmentId() => _collection(pathAppointments).doc().id;

  /// All entry points share this save path. IDs are allocated once by the
  /// dialog and reused after failures; existing patient profiles are never
  /// rewritten by queueing or booking. A new profile and visit commit together.
  Future<PatientEntryResult> submitPatientEntry(
    PatientEntrySubmission entry, {
    required String clinicId,
  }) async {
    final actorId = _authService.currentUser?.uid;
    void checkScope() {
      if (_activeClinicId != clinicId ||
          _authService.currentUser?.uid != actorId) {
        throw const PatientEntryException('clinicChanged');
      }
    }

    checkScope();
    if (entry.patient.id.isEmpty) {
      throw const PatientEntryException('saveError');
    }
    final clinicRef = _db.collection('clinics').doc(clinicId);
    final patientRef = clinicRef.collection(pathPatients).doc(entry.patient.id);
    final hasVisit = entry.action != PatientEntryAction.openRecord;
    var visitId = entry.appointmentId;
    AppointmentModel? queueCandidate;
    // The server puts walk-in patients in the queue; the rules allow nothing
    // else to check a patient in.
    var serverQueue = false;
    if (hasVisit) {
      if (visitId.isEmpty || entry.scheduledAt == null) {
        throw const PatientEntryException('saveError');
      }
      final clinicSnapshot = await clinicRef.get(
        const GetOptions(source: Source.server),
      );
      final clinic = ClinicProfile.fromMap(
        clinicSnapshot.data() ?? {},
        clinicId,
      );
      checkScope();
      serverQueue =
          clinic.operationalV2 && entry.action == PatientEntryAction.queue;
      if (entry.action == PatientEntryAction.booked) {
        final instant = entry.scheduledAt!;
        final date = ClinicSchedule.day(clinic, instant);
        if (!ClinicSchedule.slots(
          clinic,
          date,
          now: DateTime.now(),
        ).any((slot) => slot.isAtSameMomentAs(instant))) {
          throw const PatientEntryException('slotUnavailable');
        }
        final existing = await clinicRef
            .collection(pathAppointments)
            .where('scheduled_at', isEqualTo: Timestamp.fromDate(instant))
            .get(const GetOptions(source: Source.server));
        if (existing.docs.any(
          (d) =>
              d.id != visitId &&
              ClinicSchedule.occupiesSlot(
                AppointmentModel.fromMap(d.data(), d.id),
              ),
        )) {
          throw const PatientEntryException('slotUnavailable');
        }
      } else if (!entry.isNew && !serverQueue) {
        final existing = await clinicRef
            .collection(pathAppointments)
            .where('patient_id', isEqualTo: entry.patient.id)
            .get(const GetOptions(source: Source.server));
        final today = ClinicSchedule.day(clinic, DateTime.now());
        final candidates =
            existing.docs
                .map((d) => AppointmentModel.fromMap(d.data(), d.id))
                .where(
                  (a) =>
                      {'booked', 'confirmed', 'pending'}.contains(a.status) &&
                      ClinicSchedule.sameDay(clinic, a.scheduledAt, today),
                )
                .toList()
              ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
        if (candidates.isNotEmpty) {
          queueCandidate = candidates.first;
          visitId = queueCandidate.id;
        }
      }
    }
    checkScope();
    final visitRef = hasVisit && !serverQueue
        ? clinicRef.collection(pathAppointments).doc(visitId)
        : null;
    final saved = await _db.runTransaction<PatientEntryResult>((tx) async {
      checkScope();
      final profile = await tx.get(patientRef);
      final visit = visitRef == null ? null : await tx.get(visitRef);
      if (!entry.isNew && !profile.exists) {
        throw const PatientEntryException('patientMissing');
      }
      final patient = profile.exists
          ? PatientModel.fromMap(profile.data()!, profile.id)
          : entry.patient;
      if (visit?.exists == true) {
        final saved = AppointmentModel.fromMap(visit!.data()!, visit.id);
        if (saved.patientId != patient.id) {
          throw const PatientEntryException('saveError');
        }
        if (queueCandidate != null &&
            entry.action == PatientEntryAction.queue) {
          if (!{'booked', 'confirmed', 'pending'}.contains(saved.status)) {
            throw const PatientEntryException('saveError');
          }
          if (saved.status != 'confirmed') {
            tx.update(visitRef!, {
              'status': 'confirmed',
              'updated_at': FieldValue.serverTimestamp(),
            });
            tx.set(
              _auditDocument(clinicId),
              _auditEntry(
                'appointment.status_changed',
                visitId,
                patientId: patient.id,
              ),
            );
          }
          return PatientEntryResult(
            patient,
            entry.action,
            appointment: saved.copyWith(status: 'confirmed'),
          );
        }
        if (!saved.scheduledAt.isAtSameMomentAs(entry.scheduledAt!)) {
          throw const PatientEntryException('saveError');
        }
        return PatientEntryResult(patient, entry.action, appointment: saved);
      }
      checkScope();
      if (!profile.exists) {
        tx.set(patientRef, {
          ...patient.toMap(),
          if (entry.careConsentRecorded)
            'care_consent': {
              'recorded': true,
              'recorded_by': _authService.currentUser?.uid ?? '',
              'recorded_at': FieldValue.serverTimestamp(),
            },
        });
        tx.set(
          _auditDocument(clinicId),
          _auditEntry('patient.saved', patient.id, patientId: patient.id),
        );
      }
      if (visitRef == null) return PatientEntryResult(patient, entry.action);
      final appointment = AppointmentModel(
        id: visitId,
        patientId: patient.id,
        patient: patient,
        patientName: patient.fullName,
        phone: patient.phone,
        email: patient.email ?? '',
        locale: patient.locale ?? 'en',
        notificationConsent:
            entry.sendConfirmation && patient.notificationConsent == true,
        scheduledAt: entry.scheduledAt!,
        status: entry.action == PatientEntryAction.queue
            ? 'confirmed'
            : 'booked',
        createdBy: _authService.currentUser?.uid ?? '',
      );
      tx.set(visitRef, appointment.toMap());
      tx.set(
        _auditDocument(clinicId),
        _auditEntry('appointment.saved', visitId, patientId: patient.id),
      );
      return PatientEntryResult(
        patient,
        entry.action,
        appointment: appointment,
      );
    });
    if (!serverQueue) return saved;
    // Safe to repeat: the visit ID is also the operation ID, so trying again
    // after a lost reply finds the same visit.
    final reply = await _operationalCommand(clinicId, {
      'kind': 'walkIn',
      'operationId': visitId,
      'patientId': saved.patient.id,
    });
    checkScope();
    return PatientEntryResult(
      saved.patient,
      entry.action,
      appointment: AppointmentModel(
        id: reply['appointmentId']?.toString() ?? visitId,
        patientId: saved.patient.id,
        patientName: saved.patient.fullName,
        phone: saved.patient.phone,
        scheduledAt: entry.scheduledAt!,
        status: 'confirmed',
        createdBy: actorId ?? '',
      ),
    );
  }

  Future<String> savePrescription(
    PrescriptionModel prescription, {
    String? privateNotes,
    bool completeQueueVisit = false,
  }) async {
    final patientReference = prescription.patient.id.isEmpty
        ? _collection(pathPatients).doc()
        : _collection(pathPatients).doc(prescription.patient.id);
    final prescriptionReference = prescription.id.isEmpty
        ? _collection(pathPrescriptions).doc()
        : _collection(pathPrescriptions).doc(prescription.id);
    final batch = _db.batch();
    batch.set(
      patientReference,
      prescription.patient.toMap()..removeWhere(
        (key, value) =>
            key == 'created_at' &&
            prescription.patient.id.isNotEmpty &&
            prescription.patient.createdAt == null,
      ),
      SetOptions(merge: true),
    );
    batch.set(
      prescriptionReference,
      prescription.toMap(patientReference.id),
      SetOptions(merge: true),
    );
    batch.set(
      _auditDocument(),
      _auditEntry(
        'patient.saved',
        patientReference.id,
        patientId: patientReference.id,
      ),
    );
    batch.set(
      _auditDocument(),
      _auditEntry(
        'prescription.saved',
        prescriptionReference.id,
        patientId: patientReference.id,
      ),
    );
    if (privateNotes != null) {
      batch.set(_collection('clinical_notes').doc(prescriptionReference.id), {
        'patient_id': patientReference.id,
        'body': privateNotes.trim(),
        'author_id': ClinicAuth.instance.currentUser?.uid ?? '',
        'updated_at': FieldValue.serverTimestamp(),
      });
      batch.set(
        _auditDocument(),
        _auditEntry(
          'clinical_note.saved',
          prescriptionReference.id,
          patientId: patientReference.id,
        ),
      );
    }
    if (completeQueueVisit && prescription.appointmentId.isNotEmpty) {
      batch.update(
        _collection(pathAppointments).doc(prescription.appointmentId),
        {
          'status': 'completed',
          'completed_at': FieldValue.serverTimestamp(),
          'prescription_id': prescriptionReference.id,
          'updated_at': FieldValue.serverTimestamp(),
        },
      );
      batch.set(
        _auditDocument(),
        _auditEntry(
          'appointment.completed',
          prescription.appointmentId,
          patientId: patientReference.id,
        ),
      );
    }
    await _queueWrite(batch.commit());
    return prescriptionReference.id;
  }

  Future<String> getPrivateVisitNotes(String prescriptionId) async =>
      (await _collection(
        'clinical_notes',
      ).doc(prescriptionId).get()).data()?['body']?.toString() ??
      '';

  String createPrescriptionId() => _collection(pathPrescriptions).doc().id;

  Future<void> updatePrescriptionStatus(String id, String status) async {
    final document = _collection(pathPrescriptions).doc(id);
    await _writeWithAudit(
      'prescription.status_changed',
      document,
      (batch) => batch.update(document, {
        'status': status,
        'updated_at': FieldValue.serverTimestamp(),
      }),
    );
  }

  Future<void> removePrescription(String id) {
    final document = _collection(pathPrescriptions).doc(id);
    return _writeWithAudit(
      'prescription.deleted',
      document,
      (batch) => batch.delete(document),
    );
  }

  Stream<List<AppointmentModel>> streamAppointments() {
    return _collection(pathAppointments).snapshots().map((snapshot) {
      final items = snapshot.docs
          .map((doc) => AppointmentModel.fromMap(doc.data(), doc.id))
          .toList();
      items.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
      return items;
    });
  }

  /// The visit [patientId] checked in for today and that [doctorId] can see,
  /// or '' when there is none.
  Future<String> arrivedVisitId(String patientId, String doctorId) async {
    if (patientId.isEmpty) return '';
    final snapshot = await _collection(
      pathAppointments,
    ).where('patient_id', isEqualTo: patientId).get();
    return arrivedVisitToday([
          for (final doc in snapshot.docs)
            AppointmentModel.fromMap(doc.data(), doc.id),
        ], doctorId)?.id ??
        '';
  }

  /// Every visit of a signed-in patient, newest first: the ones they booked
  /// and the ones a clinic booked on their patient record.
  Stream<List<AppointmentModel>> streamAppointmentsForUser(String userId) {
    Stream<List<AppointmentModel>> by(String field) => _db
        .collectionGroup(pathAppointments)
        .where(field, isEqualTo: userId)
        .orderBy('scheduled_at', descending: true)
        .snapshots()
        .map(
          (snapshot) => [
            for (final doc in snapshot.docs)
              AppointmentModel.fromMap({
                ...doc.data(),
                '_clinic_id': doc.reference.parent.parent?.id ?? '',
              }, doc.id),
          ],
        );
    return mergeVisits(by('created_by'), by('patient_id'));
  }

  Stream<List<PrescriptionModel>> streamPatientPrescriptions(String userId) {
    final auth = ClinicAuth.instance;
    if (userId.isEmpty || auth.currentUser?.uid != userId) {
      return Stream.value(const []);
    }
    return patientPrescriptionStream(
      userId: userId,
      identities: auth.authStateChanges().map((user) => user?.uid),
      access: _db.collection(pathUser).doc(userId).snapshots().map((profile) {
        final data = profile.data() ?? {};
        final clinics = (data['clinic_ids'] as Iterable? ?? const [])
            .map((v) => v.toString())
            .toSet();
        return PatientClinicAccess(
          clinics.isEmpty ? {'default-clinic'} : clinics,
          approved:
              profile.exists &&
              (data['status'] ?? 'approved') == 'approved' &&
              data['role'] == 'patient',
        );
      }),
      sharing: (clinic) => _db
          .collection('clinics')
          .doc(clinic)
          .snapshots()
          .map(
            (snapshot) =>
                snapshot.exists &&
                snapshot.data()?['active'] != false &&
                snapshot.data()?['share_prescriptions_with_patients'] == true,
          ),
      records: (clinic) => _db
          .collection('clinics')
          .doc(clinic)
          .collection(pathPrescriptions)
          .where('patient_user_id', isEqualTo: userId)
          .where('shared_with_patient', isEqualTo: true)
          .orderBy('visit_date', descending: true)
          .snapshots()
          .map(
            (snapshot) => snapshot.docs
                .map(
                  (doc) => PrescriptionModel.fromMap({
                    ...doc.data(),
                    '_clinic_id': clinic,
                  }, doc.id),
                )
                .toList(),
          ),
    );
  }

  Stream<List<ClinicProfile>> streamPublicClinics() => _db
      .collection('clinics')
      .where('active', isEqualTo: true)
      .snapshots()
      .map(
        (snapshot) => snapshot.docs
            .map((doc) => ClinicProfile.fromMap(doc.data(), doc.id))
            .toList(),
      );

  Future<void> selectPatientClinic(String clinicId) async {
    final user = ClinicAuth.instance.currentUser;
    if (user == null) return;
    await _queueWrite(
      _db.collection(pathUser).doc(user.uid).update({
        'clinic_ids': FieldValue.arrayUnion([clinicId]),
        'active_clinic_id': clinicId,
        'updated_at': FieldValue.serverTimestamp(),
      }),
    );
  }

  Future<void> saveAppointment(AppointmentModel appointment) async {
    final data = appointment.toMap();
    final currentUser = ClinicAuth.instance.currentUser;
    if (currentUser != null && appointment.createdBy == currentUser.uid) {
      final profile = await _db.collection(pathUser).doc(currentUser.uid).get();
      if (AppRole.fromValue(profile.data()?['role']?.toString()) ==
          AppRole.patient) {
        final patient = PatientModel(
          id: currentUser.uid,
          userId: currentUser.uid,
          firstName: appointment.patientName,
          phone: appointment.phone,
        );
        final appointmentReference = appointment.id.isEmpty
            ? _collection(pathAppointments).doc()
            : _collection(pathAppointments).doc(appointment.id);
        final embedded = patient.toMap()
          ..remove('created_at')
          ..remove('updated_at');
        final batch = _db.batch();
        batch.set(
          _collection(pathPatients).doc(currentUser.uid),
          patient.toMap(),
          SetOptions(merge: true),
        );
        batch.set(
          appointmentReference,
          data
            ..['patient_id'] = currentUser.uid
            ..['patient'] = embedded,
          SetOptions(merge: true),
        );
        batch.set(
          _auditDocument(),
          _auditEntry(
            'patient.saved',
            currentUser.uid,
            patientId: currentUser.uid,
          ),
        );
        batch.set(
          _auditDocument(),
          _auditEntry(
            'appointment.saved',
            appointmentReference.id,
            patientId: currentUser.uid,
          ),
        );
        await _queueWrite(batch.commit());
        return;
      }
    }
    final document = appointment.id.isEmpty
        ? _collection(pathAppointments).doc()
        : _collection(pathAppointments).doc(appointment.id);
    await _writeWithAudit(
      'appointment.saved',
      document,
      (batch) => batch.set(document, data, SetOptions(merge: true)),
      patientId: appointment.patientId,
    );
  }

  Future<PatientModel> saveReceptionVisit(
    PatientModel patient,
    AppointmentModel appointment,
  ) async {
    final patientReference = patient.id.isEmpty
        ? _collection(pathPatients).doc()
        : _collection(pathPatients).doc(patient.id);
    final appointmentReference = appointment.id.isEmpty
        ? _collection(pathAppointments).doc()
        : _collection(pathAppointments).doc(appointment.id);
    final savedPatient = patient.copyWith(id: patientReference.id);
    final embeddedPatient = savedPatient.toMap()
      ..remove('created_at')
      ..remove('updated_at');
    final appointmentData = appointment.toMap()
      ..['patient_id'] = patientReference.id
      ..['patient'] = embeddedPatient;
    final batch = _db.batch();
    batch.set(patientReference, savedPatient.toMap(), SetOptions(merge: true));
    batch.set(appointmentReference, appointmentData, SetOptions(merge: true));
    batch.set(
      _auditDocument(),
      _auditEntry(
        'patient.saved',
        patientReference.id,
        patientId: patientReference.id,
      ),
    );
    batch.set(
      _auditDocument(),
      _auditEntry(
        'appointment.saved',
        appointmentReference.id,
        patientId: patientReference.id,
      ),
    );
    final lines = <InvoiceLine>[
      if (appointment.doctorFee > 0)
        InvoiceLine(
          type: 'doctor',
          description: 'Doctor consultation',
          amount: appointment.doctorFee,
        ),
      if (appointment.clinicFee > 0)
        InvoiceLine(
          type: 'clinic',
          description: 'Clinic / case fee',
          amount: appointment.clinicFee,
        ),
    ];
    if (lines.isNotEmpty) {
      final total = appointment.doctorFee + appointment.clinicFee;
      batch.set(
        _collection(pathInvoices).doc(),
        ClinicInvoice(
          patientId: patientReference.id,
          patientName: savedPatient.fullName,
          lines: lines,
          issuedAt: appointment.scheduledAt,
          amountPaid: appointment.amountPaid,
          status: appointment.amountPaid >= total
              ? InvoiceStatus.paid
              : appointment.amountPaid > 0
              ? InvoiceStatus.partiallyPaid
              : InvoiceStatus.unpaid,
        ).toMap(),
      );
    }
    await _queueWrite(batch.commit());
    return savedPatient;
  }

  Future<PatientModel?> getPatient(String patientId) async {
    if (patientId.isEmpty) return null;
    final snapshot = await _collection(pathPatients).doc(patientId).get();
    final data = snapshot.data();
    return data == null ? null : PatientModel.fromMap(data, snapshot.id);
  }

  Future<void> updateAppointmentStatus(String id, String status) async {
    final document = _collection(pathAppointments).doc(id);
    await _writeWithAudit(
      'appointment.status_changed',
      document,
      (batch) => batch.update(document, {
        'status': status,
        'updated_at': FieldValue.serverTimestamp(),
      }),
    );
  }

  Future<void> recordAppointmentArrival(String id) async {
    final clinicId = _activeClinicId, actor = _authService.currentUser?.uid;
    if (actor == null) throw const PatientEntryException('clinicChanged');
    final reference = _collection(pathAppointments).doc(id);
    final audit = _collection(pathAuditLogs).doc();
    await _db.runTransaction((tx) async {
      final snapshot = await tx.get(reference);
      if (_activeClinicId != clinicId ||
          _authService.currentUser?.uid != actor) {
        throw const PatientEntryException('clinicChanged');
      }
      final data = snapshot.data();
      if (data == null ||
          !['booked', 'pending', 'confirmed'].contains(data['status'])) {
        throw const PatientEntryException('saveError');
      }
      if (data['arrival_at'] != null) return;
      tx.update(reference, {
        'status': 'confirmed',
        'arrival_at': FieldValue.serverTimestamp(),
        'arrival_by': actor,
        'identity_checked': true,
        'updated_at': FieldValue.serverTimestamp(),
      });
      tx.set(audit, {
        'action': 'appointment_arrival',
        'appointment_id': id,
        'actor_id': actor,
        'created_at': FieldValue.serverTimestamp(),
      });
    });
  }

  /// Referral letters for one patient, newest first.
  Stream<List<ReferralLetter>> streamReferrals(String patientId) {
    if (patientId.isEmpty) return Stream.value(const []);
    return _collection('referrals')
        .where('patient_id', isEqualTo: patientId)
        .snapshots()
        .map(
          (snapshot) =>
              snapshot.docs
                  .map((doc) => ReferralLetter.fromMap(doc.data(), doc.id))
                  .toList()
                ..sort(
                  (a, b) => (b.createdAt ?? DateTime(2100)).compareTo(
                    a.createdAt ?? DateTime(2100),
                  ),
                ),
        );
  }

  /// Issues a referral letter written by the signed-in doctor.
  Future<String> createReferral(ReferralLetter letter) async {
    final actor = _authService.currentUser?.uid;
    if (actor == null || actor != letter.authorId) {
      throw const PatientEntryException('clinicChanged');
    }
    final reference = _collection('referrals').doc();
    await _writeWithAudit(
      'referral.issued',
      reference,
      (batch) => batch.set(reference, {
        ...letter.toCreateMap(),
        'created_at': FieldValue.serverTimestamp(),
      }),
      patientId: letter.patient.id,
    );
    return reference.id;
  }

  /// Withdraws a letter the signed-in doctor wrote. Letters are kept, not
  /// deleted, so the clinic can still see what was sent.
  Future<void> withdrawReferral(String id) {
    final document = _collection('referrals').doc(id);
    return _writeWithAudit(
      'referral.withdrawn',
      document,
      (batch) => batch.update(document, {
        'status': 'withdrawn',
        'withdrawn_at': FieldValue.serverTimestamp(),
      }),
    );
  }

  /// Calls a checked-in patient's token on the waiting-room screen. Only the
  /// call time and caller change; rules refuse anything else.
  Future<void> callAppointmentToken(String id) async {
    final actor = _authService.currentUser?.uid;
    if (actor == null) throw const PatientEntryException('clinicChanged');
    await _queueWrite(
      _collection(pathAppointments).doc(id).update({
        'called_at': FieldValue.serverTimestamp(),
        'called_by': actor,
        'updated_at': FieldValue.serverTimestamp(),
      }),
    );
  }

  Future<void> recordAppointmentNoShow(String id, String reason) async {
    final clinicId = _activeClinicId, actor = _authService.currentUser?.uid;
    if (actor == null || reason.trim().length < 5 || reason.length > 500) {
      throw const PatientEntryException('saveError');
    }
    final reference = _collection(pathAppointments).doc(id),
        audit = _collection(pathAuditLogs).doc();
    await _db.runTransaction((tx) async {
      final snapshot = await tx.get(reference);
      if (_activeClinicId != clinicId ||
          _authService.currentUser?.uid != actor) {
        throw const PatientEntryException('clinicChanged');
      }
      final data = snapshot.data(), at = snapshot.data()?['scheduled_at'];
      if (data == null ||
          data['arrival_at'] != null ||
          !['booked', 'pending'].contains(data['status']) ||
          at is! Timestamp ||
          at.toDate().isAfter(DateTime.now())) {
        throw const PatientEntryException('saveError');
      }
      tx.update(reference, {
        'status': 'no_show',
        'updated_at': FieldValue.serverTimestamp(),
      });
      tx.set(audit, {
        'action': 'appointment_no_show_review',
        'appointment_id': id,
        'actor_id': actor,
        'reason': reason.trim(),
        'created_at': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> removeAppointment(String id) {
    final document = _collection(pathAppointments).doc(id);
    return _writeWithAudit(
      'appointment.deleted',
      document,
      (batch) => batch.delete(document),
    );
  }

  Stream<List<FinanceEntry>> streamFinanceEntries() {
    return _collection(pathFinance).snapshots().map((snapshot) {
      final entries = snapshot.docs
          .map((doc) => FinanceEntry.fromMap(doc.data(), doc.id))
          .toList();
      entries.sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
      return entries;
    });
  }

  Future<void> saveFinanceEntry(FinanceEntry entry) async {
    final document = entry.id.isEmpty
        ? _collection(pathFinance).doc()
        : _collection(pathFinance).doc(entry.id);
    await _queueWrite(document.set(entry.toMap(), SetOptions(merge: true)));
  }

  Future<void> removeFinanceEntry(String id) =>
      _queueWrite(_collection(pathFinance).doc(id).delete());

  Stream<ClinicProfile> streamActiveClinic() => _db
      .collection('clinics')
      .doc(_activeClinicId)
      .snapshots()
      .map((doc) => ClinicProfile.fromMap(doc.data() ?? const {}, doc.id));

  Stream<List<ClinicProfile>> streamClinics(List<String> clinicIds) {
    if (clinicIds.isEmpty) return const Stream.empty();
    return _db
        .collection('clinics')
        .where(FieldPath.documentId, whereIn: clinicIds.take(30).toList())
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => ClinicProfile.fromMap(doc.data(), doc.id))
              .toList(),
        );
  }

  Stream<List<ClinicProfile>> streamAllClinics() =>
      _db.collection('clinics').snapshots().map((snapshot) {
        final clinics = snapshot.docs
            .where((doc) => doc.data()['deleted_at'] == null)
            .map((doc) => ClinicProfile.fromMap(doc.data(), doc.id))
            .toList();
        clinics.sort((a, b) => a.name.compareTo(b.name));
        return clinics;
      });

  Stream<PlatformNotificationSettings> streamPlatformNotificationSettings() =>
      _db
          .collection('platform_settings')
          .doc('notifications')
          .snapshots()
          .map(
            (snapshot) => PlatformNotificationSettings.fromMap(
              snapshot.data() ?? const <String, dynamic>{},
            ),
          );

  Future<void> savePlatformNotificationSettings(
    PlatformNotificationSettings settings,
  ) => _queueWrite(
    _db
        .collection('platform_settings')
        .doc('notifications')
        .set(settings.toMap(), SetOptions(merge: true)),
  );

  Stream<PlatformModuleSettings> streamPlatformModuleSettings() => _db
      .collection('platform_settings')
      .doc('modules')
      .snapshots()
      .map(
        (snapshot) =>
            PlatformModuleSettings.fromMap(snapshot.data() ?? const {}),
      );

  Future<void> savePlatformModuleSettings(PlatformModuleSettings settings) =>
      _queueWrite(
        _db
            .collection('platform_settings')
            .doc('modules')
            .set(settings.toMap(), SetOptions(merge: true)),
      );

  static String moduleCollectionPath(ClinicModule module) => switch (module) {
    ClinicModule.patients => pathPatients,
    ClinicModule.reception || ClinicModule.appointments => pathAppointments,
    ClinicModule.clinical => pathPrescriptions,
    ClinicModule.pharmacy => pathStock,
    ClinicModule.vaccination => pathVaccinations,
    ClinicModule.reminders => pathReminders,
    ClinicModule.billing => pathInvoices,
    ClinicModule.expenses => pathFinance,
    ClinicModule.laboratory => 'laboratory',
    ClinicModule.reports || ClinicModule.dataExchange => '',
  };

  Stream<List<PlatformModuleRecord>> streamAllModuleRecords(
    ClinicModule module,
  ) {
    final path = moduleCollectionPath(module);
    if (path.isEmpty) return Stream.value(const []);
    return _db
        .collectionGroup(path)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .where(
                (doc) => isClinicModuleRecordPath(doc.reference.path, path),
              )
              .map(
                (doc) => PlatformModuleRecord(
                  id: doc.id,
                  clinicId: doc.reference.parent.parent?.id ?? '',
                  data: doc.data(),
                ),
              )
              .toList(),
        );
  }

  Future<void> deletePlatformModuleRecord(
    ClinicModule module,
    PlatformModuleRecord record,
  ) {
    final path = moduleCollectionPath(module);
    final document = _db
        .collection('clinics')
        .doc(record.clinicId)
        .collection(path)
        .doc(record.id);
    return _writeWithAudit(
      '$path.deleted',
      document,
      (batch) => batch.delete(document),
      clinicId: record.clinicId,
    );
  }

  /// Without [clinicId] every clinic in [onlyClinics] is cleared. Deleted
  /// clinics stay as they are, so they can still be restored.
  Future<int> deleteModuleData(
    ClinicModule module, {
    String? clinicId,
    Set<String>? onlyClinics,
  }) async {
    final path = moduleCollectionPath(module);
    if (path.isEmpty) return 0;
    final snapshot = clinicId == null
        ? await _db.collectionGroup(path).get()
        : await _db.collection('clinics').doc(clinicId).collection(path).get();
    final records = snapshot.docs
        .where(
          (doc) =>
              isClinicModuleRecordPath(doc.reference.path, path) &&
              (onlyClinics == null ||
                  onlyClinics.contains(doc.reference.parent.parent?.id)),
        )
        .toList();
    // Two writes for each record, under the limit of 500 in one batch.
    for (var offset = 0; offset < records.length; offset += 200) {
      final batch = _db.batch();
      for (final doc in records.skip(offset).take(200)) {
        batch.delete(doc.reference);
        batch.set(
          _auditDocument(doc.reference.parent.parent?.id),
          _auditEntry('$path.deleted', doc.id),
        );
      }
      await batch.commit();
    }
    return records.length;
  }

  Stream<List<TeamInvitation>> streamTeamInvitations({
    bool allClinics = false,
  }) =>
      (allClinics
              ? _db.collectionGroup(pathTeamInvites).snapshots()
              : _collection(pathTeamInvites).snapshots())
          .map((snapshot) {
            final invitations = snapshot.docs
                .map(
                  (doc) => TeamInvitation.fromMap(
                    doc.data(),
                    doc.id,
                    clinicId:
                        doc.reference.parent.parent?.id ?? _activeClinicId,
                  ),
                )
                .toList();
            invitations.sort(
              (a, b) => (b.createdAt ?? DateTime(1970)).compareTo(
                a.createdAt ?? DateTime(1970),
              ),
            );
            return invitations;
          });

  Future<void> approveTeamInvitation(TeamInvitation invitation) async {
    final clinicId = invitation.clinicId.isEmpty
        ? _activeClinicId
        : invitation.clinicId;
    await _queueWrite(
      _db
          .collection('clinics')
          .doc(clinicId)
          .collection(pathTeamInvites)
          .doc(invitation.id)
          .update({
            'approval_status': 'processing',
            'approval_error': FieldValue.delete(),
            'approval_requested_at': FieldValue.serverTimestamp(),
            'approval_requested_by': ClinicAuth.instance.currentUser?.uid ?? '',
          }),
    );
  }

  Future<void> deleteTeamInvitation(TeamInvitation invitation) {
    final clinicId = invitation.clinicId.isEmpty
        ? _activeClinicId
        : invitation.clinicId;
    return _queueWrite(
      _db
          .collection('clinics')
          .doc(clinicId)
          .collection(pathTeamInvites)
          .doc(invitation.id)
          .delete(),
    );
  }

  Future<void> resendTeamInvitation(TeamInvitation invitation) {
    final clinicId = invitation.clinicId.isEmpty
        ? _activeClinicId
        : invitation.clinicId;
    return _queueWrite(
      _db
          .collection('clinics')
          .doc(clinicId)
          .collection(pathTeamInvites)
          .doc(invitation.id)
          .update({
            'notification_status': 'queued',
            'notification_error': FieldValue.delete(),
            'resend_requested_at': FieldValue.serverTimestamp(),
            'resend_requested_by': ClinicAuth.instance.currentUser?.uid ?? '',
          }),
    );
  }

  Future<String> createClinic(
    String name, {
    bool sharePrescriptionsWithPatients = false,
  }) async {
    await _ensureUniqueClinicName(name);
    final document = _db.collection('clinics').doc();
    await saveClinic(
      ClinicProfile(
        id: document.id,
        name: name,
        enabledModules: ClinicProfile.newClinicModules,
        sharePrescriptionsWithPatients: sharePrescriptionsWithPatients,
      ),
    );
    return document.id;
  }

  Future<String> createClinicForApproval(String name) async {
    await _ensureUniqueClinicName(name);
    final document = _db.collection('clinics').doc();
    final clinic = ClinicProfile(
      id: document.id,
      name: name,
      enabledModules: ClinicProfile.newClinicModules,
    );
    await _saveClinicWithUniqueName(clinic);
    return document.id;
  }

  /// Reasons an invitation is refused, as catalog keys in `team.*`.
  static const alreadyMember = 'alreadyMember';
  static const alreadyInvited = 'alreadyInvited';

  /// The clinic name is used by another clinic (catalog key in `admin.*`).
  static const clinicNameTaken = 'clinicNameTaken';

  Future<void> inviteTeamMember(
    String email,
    AppRole role, {
    String? clinicId,
    List<AppRole>? roles,
    String name = '',
    String phone = '',
    String locale = 'en',
  }) async {
    final targetClinicId = clinicId ?? _activeClinicId;
    final normalizedEmail = email.trim().toLowerCase();
    final selectedRoles = (roles ?? [role]).toSet().toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    // Clinic admins may only list their own clinic's people, so look for the
    // address there instead of across every account.
    final members = await _db
        .collection(pathUser)
        .where('clinic_ids', arrayContains: targetClinicId)
        .get();
    if (members.docs.any(
      (doc) =>
          (doc.data()['email_normalized'] ?? doc.data()['email'])
              ?.toString()
              .trim()
              .toLowerCase() ==
          normalizedEmail,
    )) {
      throw StateError(alreadyMember);
    }
    final document = _db
        .collection('clinics')
        .doc(targetClinicId)
        .collection(pathTeamInvites)
        .doc(
          base64Url.encode(utf8.encode(normalizedEmail)).replaceAll('=', ''),
        );
    final existingInvitation = await document.get();
    if (existingInvitation.exists &&
        existingInvitation.data()?['status'] == 'pending') {
      throw StateError(alreadyInvited);
    }
    await _queueWrite(
      document.set({
        'email': normalizedEmail,
        'name': name.trim(),
        'phone': phone.trim(),
        'locale': locale,
        'role': selectedRoles.first.storageValue,
        'roles': selectedRoles.map((item) => item.storageValue).toList(),
        'status': 'pending',
        'notification_status': 'queued',
        'invited_by': ClinicAuth.instance.currentUser?.uid ?? '',
        'created_at': FieldValue.serverTimestamp(),
      }),
    );
    await _writeAuditToClinic(targetClinicId, 'team.invited', document.id);
  }

  Future<void> _ensureUniqueClinicName(
    String name, {
    String excludeClinicId = '',
  }) async {
    final normalized = name.trim().toLowerCase();
    final matches = await _db
        .collection('clinics')
        .where('name_normalized', isEqualTo: normalized)
        .limit(1)
        .get();
    final duplicate =
        matches.docs.any((doc) => doc.id != excludeClinicId) ||
        (matches.docs.isEmpty &&
            (await _db.collection('clinics').get()).docs.any(
              (doc) =>
                  doc.id != excludeClinicId &&
                  doc.data()['name']?.toString().trim().toLowerCase() ==
                      normalized,
            ));
    if (duplicate) {
      throw StateError(clinicNameTaken);
    }
  }

  /// Turns features on or off for a clinic. Unlike [saveClinic] it leaves the
  /// rest of the profile alone and does not take the owner into the clinic.
  Future<void> saveClinicModules(
    String clinicId,
    Set<ClinicModule> modules,
  ) async {
    await _db.collection('clinics').doc(clinicId).update({
      'enabled_modules': modules.map((m) => m.storageValue).toList(),
    });
    await _writeAuditToClinic(clinicId, 'clinic.updated', clinicId);
  }

  Future<void> saveClinic(ClinicProfile clinic) async {
    final previous = await _db
        .collection('clinics')
        .doc(clinic.id)
        .get(const GetOptions(source: Source.server));
    final previouslyShared =
        previous.data()?['share_prescriptions_with_patients'] == true;
    final owner = await _isPlatformOwner();
    // Only the owner may search every clinic. A clinic admin's new name is
    // checked against its reserved name when the clinic is saved.
    if (owner) {
      await _ensureUniqueClinicName(clinic.name, excludeClinicId: clinic.id);
    }
    // Clean up an interrupted withdrawal before enabling sharing again. The
    // rules only permit this administrative cleanup while sharing is disabled.
    if (clinic.shareClinicalArtifactsWithPatients &&
        previous.data()?['share_clinical_artifacts_with_patients'] != true) {
      await _withdrawArtifactCopies(clinic.id);
    }
    if (owner) {
      await _saveClinicWithUniqueName(clinic);
    } else {
      await _saveOwnClinic(clinic, previous.data() ?? const {});
    }
    if (previouslyShared && !clinic.sharePrescriptionsWithPatients) {
      await _revokePatientPrescriptionSharing(clinic.id);
    }
    if (!clinic.shareClinicalArtifactsWithPatients) {
      await _withdrawArtifactCopies(clinic.id);
    }
    final user = ClinicAuth.instance.currentUser;
    if (user != null) {
      await _queueWrite(
        _db.collection(pathUser).doc(user.uid).set({
          'active_clinic_id': clinic.id,
          'clinic_ids': FieldValue.arrayUnion([clinic.id]),
        }, SetOptions(merge: true)),
      );
    }
    await _writeAuditToClinic(clinic.id, 'clinic.updated', clinic.id);
  }

  Future<void> _withdrawArtifactCopies(String clinicId) async {
    final copies = await _db
        .collection('clinics')
        .doc(clinicId)
        .collection('clinical_artifact_copies')
        .where('shared', isEqualTo: true)
        .get(const GetOptions(source: Source.server));
    for (var offset = 0; offset < copies.docs.length; offset += 400) {
      final batch = _db.batch();
      for (final doc in copies.docs.skip(offset).take(400)) {
        batch.update(doc.reference, {
          'shared': false,
          'updated_at': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit().timeout(const Duration(seconds: 30));
    }
  }

  Future<void> _revokePatientPrescriptionSharing(String clinicId) async {
    final snapshot = await _db
        .collection('clinics')
        .doc(clinicId)
        .collection(pathPrescriptions)
        .where('shared_with_patient', isEqualTo: true)
        .get();
    for (var offset = 0; offset < snapshot.docs.length; offset += 400) {
      final batch = _db.batch();
      for (final doc in snapshot.docs.skip(offset).take(400)) {
        batch.update(doc.reference, {
          'shared_with_patient': false,
          'updated_at': FieldValue.serverTimestamp(),
        });
      }
      await _queueWrite(batch.commit());
    }
  }

  String _clinicNameKey(String name) => base64Url
      .encode(utf8.encode(name.trim().toLowerCase()))
      .replaceAll('=', '');

  Future<bool> _isPlatformOwner() async {
    final uid = ClinicAuth.instance.currentUser?.uid;
    if (uid == null) return false;
    final profile = await _db.collection(pathUser).doc(uid).get();
    return AppRole.fromValue(profile.data()?['role']?.toString()) ==
        AppRole.platformOwner;
  }

  /// Saves the clinic as one of its administrators, who may change only the
  /// profile, hours and sharing (see `match /clinics` in firestore.rules).
  Future<void> _saveOwnClinic(
    ClinicProfile clinic,
    Map<String, dynamic> previous,
  ) async {
    final reference = _db.collection('clinics').doc(clinic.id);
    final data = clinic.toMap()
      ..remove('enabled_modules')
      ..remove('active');
    // Access rules are deployed by hand. Older ones refuse these fields, so
    // unchanged ones must not block saving the rest of the profile.
    for (final (field, unset) in [
      ('upi_id', ''),
      ('doctors_collect_payment', false),
    ]) {
      if (data[field] == (previous[field] ?? unset)) data.remove(field);
    }
    final oldName = previous['name']?.toString().trim() ?? '';
    if (oldName == clinic.name.trim()) {
      data
        ..remove('name')
        ..remove('name_normalized');
      await _queueWrite(reference.update(data));
      return;
    }
    final keys = _db.collection('clinic_name_keys');
    final newKey = keys.doc(_clinicNameKey(clinic.name));
    final oldKey = oldName.isEmpty ? null : keys.doc(_clinicNameKey(oldName));
    await _db.runTransaction((transaction) async {
      final taken = await transaction.get(newKey);
      final previousKey = oldKey == null || oldKey.id == newKey.id
          ? null
          : await transaction.get(oldKey);
      if (taken.exists && taken.data()?['clinic_id'] != clinic.id) {
        throw StateError(clinicNameTaken);
      }
      if (previousKey != null &&
          previousKey.exists &&
          previousKey.data()?['clinic_id'] == clinic.id) {
        transaction.delete(previousKey.reference);
      }
      transaction.update(reference, data);
      transaction.set(newKey, {
        'clinic_id': clinic.id,
        'name_normalized': clinic.name.trim().toLowerCase(),
        'updated_at': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> _saveClinicWithUniqueName(ClinicProfile clinic) async {
    final clinicReference = _db.collection('clinics').doc(clinic.id);
    final newKey = _clinicNameKey(clinic.name);
    final keyReference = _db.collection('clinic_name_keys').doc(newKey);
    await _db.runTransaction((transaction) async {
      final existingClinic = await transaction.get(clinicReference);
      final existingKey = await transaction.get(keyReference);
      if (existingKey.exists &&
          existingKey.data()?['clinic_id']?.toString() != clinic.id) {
        throw StateError(clinicNameTaken);
      }
      final previousName = existingClinic.data()?['name']?.toString() ?? '';
      final previousKey = previousName.isEmpty
          ? ''
          : _clinicNameKey(previousName);
      if (previousKey.isNotEmpty && previousKey != newKey) {
        transaction.delete(_db.collection('clinic_name_keys').doc(previousKey));
      }
      transaction.set(clinicReference, clinic.toMap(), SetOptions(merge: true));
      transaction.set(keyReference, {
        'clinic_id': clinic.id,
        'name_normalized': clinic.name.trim().toLowerCase(),
        'updated_at': FieldValue.serverTimestamp(),
      });
    });
  }

  Stream<List<ClinicInvoice>> streamInvoices() =>
      _collection(pathInvoices).snapshots().map((snapshot) {
        final items = snapshot.docs
            .map((doc) => ClinicInvoice.fromMap(doc.data(), doc.id))
            .toList();
        items.sort((a, b) => b.issuedAt.compareTo(a.issuedAt));
        return items;
      });

  Future<void> saveInvoice(ClinicInvoice invoice) async {
    final document = invoice.id.isEmpty
        ? _collection(pathInvoices).doc()
        : _collection(pathInvoices).doc(invoice.id);
    await _queueWrite(document.set(invoice.toMap(), SetOptions(merge: true)));
    await logAudit('invoice.saved', document.id);
  }

  Stream<List<VaccinationRecord>> streamVaccinations() =>
      _collection(pathVaccinations).snapshots().map((snapshot) {
        final items = snapshot.docs
            .map((doc) => VaccinationRecord.fromMap(doc.data(), doc.id))
            .toList();
        items.sort((a, b) => b.administeredAt.compareTo(a.administeredAt));
        return items;
      });

  Future<void> saveVaccination(VaccinationRecord record) async {
    final document = record.id.isEmpty
        ? _collection(pathVaccinations).doc()
        : _collection(pathVaccinations).doc(record.id);
    await _writeWithAudit(
      'vaccination.saved',
      document,
      (batch) => batch.set(document, record.toMap(), SetOptions(merge: true)),
      patientId: record.patientId,
    );
  }

  Stream<List<ClinicReminder>> streamReminders() =>
      _collection(pathReminders).snapshots().map((snapshot) {
        final items = snapshot.docs
            .map((doc) => ClinicReminder.fromMap(doc.data(), doc.id))
            .toList();
        items.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
        return items;
      });

  Future<void> saveReminder(ClinicReminder reminder) async {
    final document = reminder.id.isEmpty
        ? _collection(pathReminders).doc()
        : _collection(pathReminders).doc(reminder.id);
    await _queueWrite(document.set(reminder.toMap(), SetOptions(merge: true)));
    await logAudit('reminder.saved', document.id);
  }

  Future<void> correctVaccination(
    VaccinationRecord before,
    VaccinationRecord after, {
    required String reason,
    required String by,
  }) => _correctRecord(
    'vaccination.corrected',
    _collection(pathVaccinations).doc(before.id),
    before.toMap(),
    after.toMap(),
    patientId: before.patientId,
    reason: reason,
    by: by,
  );

  Future<void> correctLabObservation(
    LabObservation before,
    LabObservation after, {
    required String reason,
    required String by,
  }) => _correctRecord(
    'lab_result.corrected',
    _collection('laboratory').doc(before.id),
    before.toMap(),
    after.toMap(),
    patientId: before.patientId,
    reason: reason,
    by: by,
  );

  /// Changes a saved record and keeps what it said before in two places: on
  /// the record, for the people who use it, and in the activity log, which
  /// nobody can edit.
  Future<void> _correctRecord(
    String action,
    DocumentReference<Map<String, dynamic>> document,
    Map<String, dynamic> before,
    Map<String, dynamic> after, {
    required String patientId,
    required String reason,
    required String by,
  }) {
    final changed = RecordCorrection.changes(before, after);
    if (changed.isEmpty) return Future.value();
    final old = {for (final key in changed) key: before[key]};
    return _writeWithAudit(
      action,
      document,
      (batch) => batch.update(document, {
        for (final key in changed) key: after[key],
        'updated_at': FieldValue.serverTimestamp(),
        'corrections': FieldValue.arrayUnion([
          {
            'at': Timestamp.now(),
            'by': by,
            'by_uid': _authService.currentUser?.uid ?? '',
            'reason': reason.trim(),
            'before': old,
          },
        ]),
      }),
      patientId: patientId,
      details: {
        'reason': reason.trim(),
        'before': old,
        'after': {for (final key in changed) key: after[key]},
      },
    );
  }

  /// Only a reminder that has not gone out can be cancelled; the access rules
  /// refuse it once the sender has picked it up.
  Future<void> cancelReminder(ClinicReminder reminder) {
    final document = _collection(pathReminders).doc(reminder.id);
    return _writeWithAudit(
      'reminder.cancelled',
      document,
      (batch) => batch.update(document, {
        'status': 'cancelled',
        'updated_at': FieldValue.serverTimestamp(),
      }),
      patientId: reminder.patientId,
    );
  }

  Future<void> logAudit(String action, String recordId) async {
    await _writeAuditToClinic(_activeClinicId, action, recordId);
  }

  Future<void> _writeAuditToClinic(
    String clinicId,
    String action,
    String recordId,
  ) async {
    await _queueWrite(
      _auditDocument(clinicId).set(_auditEntry(action, recordId)),
    );
  }

  //---------------------------

  // Fetch Collection with State Management
  Future<UserModel?> fetchUser(String id) async {
    _isLoading = true;
    notifyListeners();
    try {
      return await getDocument(
        path: pathUser,
        id: id,
        builder: (data, documentId) => UserModel.fromMap(data, documentId),
      );
    } catch (e, stacktrace) {
      debugPrint(stacktrace.toString());
      debugPrint('Error fetching users: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
    return null;
  }

  // Fetch Collection with State Management
  Future<void> fetchAllUsers() async {
    _isLoading = true;
    notifyListeners();

    try {
      _users = await getCollection(
        path: pathUser,
        builder: (data, documentId) => UserModel.fromMap(data, documentId),
      );
    } catch (e) {
      debugPrint('Error fetching users: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Add a new User
  Future<void> addUser(UserModel user) async {
    try {
      await setSpecificDocument(
        path: pathUser,
        docId: user.id,
        data: user.toMap(),
      );
      // await _db.collection(pathUser).add(user.toMap());
      //await fetchUsers(); // Refresh data after adding a new user
    } catch (e) {
      debugPrint('Error adding user: $e');
    }
  }

  // Update a User
  Future<void> updateUser(String id, UserModel user) async {
    try {
      await updateDocument(path: pathUser, id: id, data: user.toMap());
      //await fetchUsers(); // Refresh data after updating a user
    } catch (e) {
      debugPrint('Error updating user: $e');
    }
  }

  Future<void> updateUserRole(String id, String role) async {
    return updateUserClinicRole(id, _activeClinicId, role);
  }

  Future<void> updateUserClinicRole(
    String id,
    String clinicId,
    String role,
  ) async {
    return updateUserClinicRoles(id, clinicId, [AppRole.fromValue(role)]);
  }

  Future<void> updateUserClinicRoles(
    String id,
    String clinicId,
    List<AppRole> roles,
  ) async {
    if (roles.isEmpty) throw StateError('Select at least one role.');
    final orderedRoles = roles.toSet().toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    final values = orderedRoles.map((role) => role.storageValue).toList();
    // Only the platform owner decides about an account's status.
    final owner = await _isPlatformOwner();
    await _queueWrite(
      _db.collection(pathUser).doc(id).update({
        'clinic_roles.$clinicId': values.first,
        'clinic_role_lists.$clinicId': values,
        'clinic_ids': FieldValue.arrayUnion([clinicId]),
        if (owner) 'status': 'approved',
        'updated_at': FieldValue.serverTimestamp(),
      }),
    );
  }

  Future<void> updateMemberDetails(
    String id, {
    required String name,
    required String phone,
  }) => _queueWrite(
    _db.collection(pathUser).doc(id).update({
      'name': name.trim(),
      'phone': phone.trim(),
      'updated_at': FieldValue.serverTimestamp(),
    }),
  );

  Future<void> removeUserFromClinic(String id, String clinicId) async {
    final snapshot = await _db.collection(pathUser).doc(id).get();
    final remainingClinics =
        (snapshot.data()?['clinic_ids'] as Iterable? ?? const [])
            .map((value) => value.toString())
            .where((value) => value != clinicId)
            .toList();
    await _queueWrite(
      _db.collection(pathUser).doc(id).update({
        'clinic_ids': FieldValue.arrayRemove([clinicId]),
        'clinic_roles.$clinicId': FieldValue.delete(),
        'clinic_role_lists.$clinicId': FieldValue.delete(),
        'active_clinic_id': remainingClinics.isEmpty
            ? ''
            : remainingClinics.first,
        'updated_at': FieldValue.serverTimestamp(),
      }),
    );
  }

  Future<void> approveUser(String id) => _queueWrite(
    _db.collection(pathUser).doc(id).update({
      'status': 'approved',
      'updated_at': FieldValue.serverTimestamp(),
    }),
  );

  Future<void> approveUserForClinic(String id, String clinicId, AppRole role) =>
      _queueWrite(
        _db.collection(pathUser).doc(id).update({
          'role': role.storageValue,
          'clinic_ids': FieldValue.arrayUnion([clinicId]),
          'clinic_roles.$clinicId': role.storageValue,
          'clinic_role_lists.$clinicId': [role.storageValue],
          'active_clinic_id': clinicId,
          'status': 'approved',
          'approved_by': ClinicAuth.instance.currentUser?.uid ?? '',
          'approved_at': FieldValue.serverTimestamp(),
          'updated_at': FieldValue.serverTimestamp(),
        }),
      );

  // Delete a User
  Future<void> deleteUser(String id) async {
    try {
      await deleteDocument(path: pathUser, id: id);
      //await fetchUsers(); // Refresh data after deleting a user
    } catch (e) {
      debugPrint('Error deleting user: $e');
    }
  }

  // Listen to Firestore Changes in Real-Time (Optional)
  Stream<List<UserModel>> streamUsers({bool allClinics = false}) {
    final query = allClinics
        ? _db.collection(pathUser)
        : _db
              .collection(pathUser)
              .where('clinic_ids', arrayContains: _activeClinicId);
    return query.snapshots().map(
      (snapshot) => snapshot.docs
          .map((doc) => UserModel.fromMap(doc.data(), doc.id))
          .toList(),
    );
    /*return _db.collection(pathUser).snapshots().map((snapshot) {
      return snapshot.docs
          .map((doc) =>
              UserModel.fromMap(doc.data() as Map<String, dynamic>, doc.id))
          .toList();
    });*/
  }

  //---------------------------

  // Fetch data from a collection
  Future<List<T>> getCollection<T>({
    required String path,
    required T Function(Map<String, dynamic> data, String documentId) builder,
  }) async {
    final snapshot = await _collection(path).get();
    return snapshot.docs.map((doc) => builder(doc.data(), doc.id)).toList();
  }

  // Fetch a single document by ID
  Future<T?> getDocument<T>({
    required String path,
    required String id,
    required T Function(Map<String, dynamic> data, String documentId) builder,
  }) async {
    final doc = await _collection(path).doc(id).get();
    return doc.exists ? builder(doc.data()!, doc.id) : null;
  }

  Future<void> setSpecificDocument({
    required String path,
    required String docId,
    required Map<String, dynamic> data,
  }) async {
    await _collection(path).doc(docId).set(data);
  }

  // Update a document by ID
  Future<void> updateDocument({
    required String path,
    required String id,
    required Map<String, dynamic> data,
  }) async {
    await _collection(path).doc(id).update(data);
  }

  // Delete a document by ID
  Future<void> deleteDocument({
    required String path,
    required String id,
  }) async {
    await _collection(path).doc(id).delete();
  }

  // Get a real-time stream of collection updates
  Stream<List<T>> collectionStream<T>({
    required String path,
    required T Function(Map<String, dynamic> data, String documentId) builder,
  }) {
    return _collection(path).snapshots().map((snapshot) {
      return snapshot.docs.map((doc) => builder(doc.data(), doc.id)).toList();
    });
  }

  // Get a real-time stream of document updates
  Stream<T?> documentStream<T>({
    required String path,
    required String id,
    required T Function(Map<String, dynamic> data, String documentId) builder,
  }) {
    return _collection(path).doc(id).snapshots().map((snapshot) {
      return snapshot.exists
          ? builder(snapshot.data() as Map<String, dynamic>, snapshot.id)
          : null;
    });
  }
}
