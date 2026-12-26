import 'package:clinic_solution/core/store/store.dart';
import '../../core/text/doctor_title.dart';

DateTime? _dateTimeFrom(dynamic value) {
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) {
    final iso = DateTime.tryParse(value);
    if (iso != null) return iso;
    final parts = value.split(RegExp(r'[-/]'));
    if (parts.length == 3) {
      final day = int.tryParse(parts[0]);
      final month = int.tryParse(parts[1]);
      final year = int.tryParse(parts[2]);
      if (day != null && month != null && year != null) {
        return DateTime(year, month, day);
      }
    }
  }
  return null;
}

double _doubleFrom(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

class PatientModel {
  const PatientModel({
    this.id = '',
    required this.firstName,
    this.middleName = '',
    this.lastName = '',
    this.gender = '',
    this.phone = '',
    this.address = '',
    this.age,
    this.createdAt,
    this.updatedAt,
    this.userId = '',
    this.email,
    this.notificationConsent,
    this.locale,
    this.dateOfBirth,
    this.ageUnit = 'years',
    this.abhaId = '',
    this.allergies = const [],
  });

  final String id;
  final String firstName;
  final String middleName;
  final String lastName;
  final String gender;
  final String phone;
  final String address;
  final int? age;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String userId;
  final String? email;
  final bool? notificationConsent;
  final String? locale;
  final DateTime? dateOfBirth;
  final String ageUnit;
  final String abhaId;
  final List<String> allergies;

  double? ageInYearsAt(DateTime now) {
    final birth = dateOfBirth;
    if (birth != null) {
      if (birth.isAfter(now)) return null;
      var years = now.year - birth.year;
      if (now.month < birth.month ||
          (now.month == birth.month && now.day < birth.day)) {
        years--;
      }
      return years.toDouble();
    }
    if (age == null) return null;
    return switch (ageUnit) {
      'months' => age! / 12,
      'weeks' => age! / 52.1775,
      'days' => age! / 365.25,
      _ => age!.toDouble(),
    };
  }

  String get fullName => [
    firstName,
    middleName,
    lastName,
  ].where((part) => part.trim().isNotEmpty).join(' ');

  factory PatientModel.fromMap(Map<String, dynamic> data, String id) {
    return PatientModel(
      id: id,
      firstName: data['first_name']?.toString() ?? '',
      middleName: data['middle_name']?.toString() ?? '',
      lastName: data['last_name']?.toString() ?? '',
      gender: data['gender']?.toString() ?? '',
      phone: data['phone']?.toString() ?? data['mobile']?.toString() ?? '',
      address: data['address']?.toString() ?? '',
      age: int.tryParse(data['age']?.toString() ?? ''),
      createdAt: _dateTimeFrom(data['created_at']),
      updatedAt: _dateTimeFrom(data['updated_at']),
      userId: data['user_id']?.toString() ?? '',
      email: data['email'] as String?,
      notificationConsent: data['notification_consent'] as bool?,
      locale: data['locale'] as String?,
      dateOfBirth: _dateTimeFrom(data['date_of_birth']),
      ageUnit: ['years', 'months', 'weeks', 'days'].contains(data['age_unit'])
          ? data['age_unit'].toString()
          : 'years',
      abhaId: data['abha_id']?.toString() ?? '',
      allergies: (data['allergies'] as Iterable? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  Map<String, dynamic> toMap() => {
    'first_name': firstName.trim(),
    'middle_name': middleName.trim(),
    'last_name': lastName.trim(),
    'full_name_search': fullName.toLowerCase(),
    'gender': gender,
    'phone': phone.trim(),
    'address': address.trim(),
    'age': age,
    'age_unit': ageUnit,
    'date_of_birth': dateOfBirth == null
        ? null
        : Timestamp.fromDate(dateOfBirth!),
    'abha_id': abhaId.trim(),
    'allergies': allergies,
    'user_id': userId,
    if (email != null) 'email': email!.trim(),
    if (notificationConsent != null)
      'notification_consent': notificationConsent,
    if (locale != null) 'locale': locale,
    'created_at': createdAt == null
        ? FieldValue.serverTimestamp()
        : Timestamp.fromDate(createdAt!),
    'updated_at': FieldValue.serverTimestamp(),
  };

  PatientModel copyWith({String? id}) => PatientModel(
    id: id ?? this.id,
    firstName: firstName,
    middleName: middleName,
    lastName: lastName,
    gender: gender,
    phone: phone,
    address: address,
    age: age,
    createdAt: createdAt,
    updatedAt: updatedAt,
    userId: userId,
    email: email,
    notificationConsent: notificationConsent,
    locale: locale,
    dateOfBirth: dateOfBirth,
    ageUnit: ageUnit,
    abhaId: abhaId,
    allergies: allergies,
  );
}

class MedicineLine {
  const MedicineLine({
    this.name = '',
    this.dosage = '',
    this.frequency = '',
    this.duration = '',
    this.instructions = '',
  });

  final String name;
  final String dosage;
  final String frequency;
  final String duration;
  final String instructions;

  bool get isEmpty => name.trim().isEmpty;

  factory MedicineLine.fromMap(Map<String, dynamic> data) => MedicineLine(
    name: data['name']?.toString() ?? '',
    dosage: data['dosage']?.toString() ?? '',
    frequency: data['frequency']?.toString() ?? '',
    duration: data['duration']?.toString() ?? '',
    instructions: data['instructions']?.toString() ?? '',
  );

  Map<String, dynamic> toMap() => {
    'name': name.trim(),
    'dosage': dosage.trim(),
    'frequency': frequency.trim(),
    'duration': duration.trim(),
    'instructions': instructions.trim(),
  };
}

class PrescriptionModel {
  const PrescriptionModel({
    this.id = '',
    required this.patient,
    this.diagnoses = const [],
    this.complaints = '',
    this.vitals = '',
    this.investigation = '',
    this.advice = '',
    this.medicines = const [],
    this.status = 'pending',
    this.visitDate,
    this.followUpDate,
    this.createdAt,
    this.updatedAt,
    this.sharedWithPatient = false,
    this.patientUserId = '',
    this.clinicId = '',
    this.appointmentId = '',
    this.clinicalState = '',
    this.clinicalVersion = 0,
    this.clinicalAuthorId = '',
    this.clinicalPrintContext = const {},
  });

  final String id;
  final PatientModel patient;
  final List<String> diagnoses;
  final String complaints;
  final String vitals;
  final String investigation;
  final String advice;
  final List<MedicineLine> medicines;
  final String status;
  final DateTime? visitDate;
  final DateTime? followUpDate;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final bool sharedWithPatient;
  final String patientUserId;
  final String clinicId;
  final String appointmentId;
  final String clinicalState;
  final int clinicalVersion;
  final String clinicalAuthorId;
  final Map<String, dynamic> clinicalPrintContext;

  /// Nothing clinical was written, so there is nothing to sign or print.
  bool get isBlank =>
      diagnoses.every((d) => d.trim().isEmpty) &&
      medicines.every((m) => m.name.trim().isEmpty) &&
      '$complaints$vitals$investigation$advice'.trim().isEmpty;

  DateTime get visitTimestamp => createdAt ?? visitDate ?? DateTime.now();

  bool canStartNewVisitAt(DateTime now) =>
      now.difference(visitTimestamp) >= const Duration(hours: 4);

  factory PrescriptionModel.fromMap(Map<String, dynamic> data, String id) {
    final patientData = data['patient'] is Map
        ? Map<String, dynamic>.from(data['patient'] as Map)
        : <String, dynamic>{
            'first_name': data['first_name'],
            'middle_name': data['middle_name'],
            'last_name': data['last_name'] ?? data['surname'],
            'phone': data['phone'] ?? data['mobile'],
            'address': data['address'],
            'age': data['age'],
          };
    final medicineData = data['medicines'];
    return PrescriptionModel(
      id: id,
      patient: PatientModel.fromMap(
        patientData,
        data['patient_id']?.toString() ?? '',
      ),
      diagnoses:
          (data['diagnoses'] as Iterable?)
              ?.map((item) => item.toString())
              .toList() ??
          const [],
      complaints: data['complaints']?.toString() ?? '',
      vitals: data['vitals']?.toString() ?? '',
      investigation: data['investigation']?.toString() ?? '',
      advice: data['advice']?.toString() ?? '',
      medicines: medicineData is Iterable
          ? medicineData
                .whereType<Map>()
                .map(
                  (item) =>
                      MedicineLine.fromMap(Map<String, dynamic>.from(item)),
                )
                .toList()
          : const [],
      status: data['status']?.toString() ?? 'pending',
      visitDate: _dateTimeFrom(data['visit_date']),
      followUpDate: _dateTimeFrom(data['follow_up_date']),
      createdAt: _dateTimeFrom(data['created_at']),
      updatedAt: _dateTimeFrom(data['updated_at']),
      sharedWithPatient: data['shared_with_patient'] == true,
      patientUserId:
          data['patient_user_id']?.toString() ??
          patientData['user_id']?.toString() ??
          '',
      clinicId: data['_clinic_id']?.toString() ?? '',
      appointmentId: data['appointment_id']?.toString() ?? '',
      clinicalState: data['clinical_state']?.toString() ?? '',
      clinicalVersion: (data['clinical_version'] as num?)?.toInt() ?? 0,
      clinicalAuthorId: data['clinical_author_id']?.toString() ?? '',
      clinicalPrintContext: data['clinical_print_context'] is Map
          ? Map<String, dynamic>.from(data['clinical_print_context'] as Map)
          : const {},
    );
  }

  Map<String, dynamic> toMap(String patientId) => {
    'patient_id': patientId,
    'appointment_id': appointmentId,
    'patient': patient.toMap()
      ..remove('created_at')
      ..remove('updated_at'),
    'patient_name_search': patient.fullName.toLowerCase(),
    'patient_phone_search': patient.phone.toLowerCase(),
    'diagnoses': diagnoses,
    'complaints': complaints.trim(),
    'vitals': vitals.trim(),
    'investigation': investigation.trim(),
    'advice': advice.trim(),
    'medicines': medicines
        .where((medicine) => !medicine.isEmpty)
        .map((medicine) => medicine.toMap())
        .toList(),
    'status': status,
    'shared_with_patient': sharedWithPatient,
    'patient_user_id': patientUserId.isEmpty ? patient.userId : patientUserId,
    'visit_date': Timestamp.fromDate(visitDate ?? DateTime.now()),
    'follow_up_date': followUpDate == null
        ? null
        : Timestamp.fromDate(followUpDate!),
    'created_at': createdAt == null
        ? FieldValue.serverTimestamp()
        : Timestamp.fromDate(createdAt!),
    'updated_at': FieldValue.serverTimestamp(),
  };
}

class AppointmentModel {
  const AppointmentModel({
    this.id = '',
    required this.patientName,
    required this.phone,
    required this.scheduledAt,
    this.patientId = '',
    this.reason = '',
    this.notes = '',
    this.status = 'booked',
    this.createdBy = '',
    this.patient,
    this.doctorFee = 0,
    this.clinicFee = 0,
    this.amountPaid = 0,
    this.createdAt,
    this.clinicId = '',
    this.email = '',
    this.notificationConsent = false,
    this.locale = 'en',
    this.practitionerId = '',
    this.practitionerName = '',
    this.durationMinutes = 15,
    this.arrivalAt,
    this.arrivalBy = '',
    this.calledAt,
    this.visitMode = 'in_person',
    this.videoReady = false,
    this.videoFeePaise = 0,
    this.videoFeeStatus = 'none',
    this.videoFeeMode = '',
    this.videoFeeUpiLink = '',
  });

  final String id;
  final String patientId;
  final String patientName;
  final String phone;
  final DateTime scheduledAt;
  final String reason;
  final String notes;
  final String status;
  final String createdBy;
  final PatientModel? patient;
  final double doctorFee;
  final double clinicFee;
  final double amountPaid;
  final DateTime? createdAt;
  final String clinicId;
  final String email;
  final bool notificationConsent;
  final String locale;
  final String practitionerId, practitionerName;

  /// The doctor's name as shown to people, with "Dr.".
  String get doctorName => doctorTitle(practitionerName);
  final int durationMinutes;
  final DateTime? arrivalAt;
  final String arrivalBy;

  /// When staff last called this patient on the waiting-room token screen.
  final DateTime? calledAt;

  /// 'video' once staff set the visit up as a video consult.
  final String visitMode;

  /// The video room is open for joining. Set and cleared by the server.
  final bool videoReady;
  bool get isVideo => visitMode == 'video';

  /// Video consult fee fixed by the server when the visit became a video
  /// visit, and its state: none, due, paid or refunded. Display only: the
  /// server checks its own payment record before a patient joins.
  final int videoFeePaise;
  final String videoFeeStatus;
  bool get videoFeeDue => videoFeePaise > 0 && videoFeeStatus == 'due';

  /// 'upi' when the patient pays the clinic's own UPI ID and staff confirm
  /// it; 'route' for a Razorpay page; empty for a free visit.
  final String videoFeeMode;

  /// The clinic's UPI QR address for this fee (upi:// link), from the server.
  final String videoFeeUpiLink;
  bool get videoFeeByUpi => videoFeeMode == 'upi';

  factory AppointmentModel.fromMap(Map<String, dynamic> data, String id) {
    return AppointmentModel(
      id: id,
      patientId: data['patient_id']?.toString() ?? '',
      patientName: data['patient_name']?.toString() ?? '',
      phone: data['phone']?.toString() ?? '',
      scheduledAt: _dateTimeFrom(data['scheduled_at']) ?? DateTime.now(),
      reason: data['reason']?.toString() ?? '',
      notes: data['notes']?.toString() ?? '',
      status: data['status']?.toString() ?? 'booked',
      createdBy: data['created_by']?.toString() ?? '',
      patient: data['patient'] is Map
          ? PatientModel.fromMap(
              Map<String, dynamic>.from(data['patient'] as Map),
              data['patient_id']?.toString() ?? '',
            )
          : null,
      doctorFee: _doubleFrom(data['doctor_fee']),
      clinicFee: _doubleFrom(data['clinic_fee']),
      amountPaid: _doubleFrom(data['amount_paid']),
      createdAt: _dateTimeFrom(data['created_at']),
      clinicId: data['_clinic_id']?.toString() ?? '',
      email: data['email']?.toString() ?? '',
      notificationConsent: data['notification_consent'] == true,
      locale: data['locale']?.toString() ?? 'en',
      practitionerId: data['practitioner_id']?.toString() ?? '',
      practitionerName: data['practitioner_name']?.toString() ?? '',
      durationMinutes: int.tryParse('${data['duration_minutes']}') ?? 15,
      arrivalAt: _dateTimeFrom(data['arrival_at']),
      arrivalBy: data['arrival_by']?.toString() ?? '',
      calledAt: _dateTimeFrom(data['called_at']),
      visitMode: data['visit_mode'] == 'video' ? 'video' : 'in_person',
      videoReady: data['video_ready'] == true,
      videoFeePaise: (data['video_fee_paise'] as num?)?.toInt() ?? 0,
      videoFeeStatus: data['video_fee_status']?.toString() ?? 'none',
      videoFeeMode: data['video_fee_mode']?.toString() ?? '',
      videoFeeUpiLink: data['video_fee_upi_link']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
    'patient_id': patientId,
    'patient_name': patientName.trim(),
    if (arrivalAt != null) 'arrival_at': Timestamp.fromDate(arrivalAt!),
    if (arrivalBy.isNotEmpty) 'arrival_by': arrivalBy,
    if (practitionerId.isNotEmpty) ...{
      'practitioner_id': practitionerId,
      'practitioner_name': practitionerName,
      'duration_minutes': durationMinutes,
    },
    'patient_name_search': patientName.toLowerCase().trim(),
    'phone': phone.trim(),
    'email': email.trim(),
    'notification_consent': notificationConsent,
    'locale': locale,
    'scheduled_at': Timestamp.fromDate(scheduledAt),
    'reason': reason.trim(),
    'notes': notes.trim(),
    'status': status,
    'created_by': createdBy,
    if (patient != null)
      'patient': patient!.toMap()
        ..remove('created_at')
        ..remove('updated_at'),
    'doctor_fee': doctorFee,
    'clinic_fee': clinicFee,
    'amount_paid': amountPaid,
    'created_at': createdAt == null
        ? FieldValue.serverTimestamp()
        : Timestamp.fromDate(createdAt!),
    'updated_at': FieldValue.serverTimestamp(),
  };

  AppointmentModel copyWith({String? status}) => AppointmentModel(
    id: id,
    patientId: patientId,
    patientName: patientName,
    phone: phone,
    scheduledAt: scheduledAt,
    reason: reason,
    notes: notes,
    status: status ?? this.status,
    createdBy: createdBy,
    patient: patient,
    doctorFee: doctorFee,
    clinicFee: clinicFee,
    amountPaid: amountPaid,
    createdAt: createdAt,
    clinicId: clinicId,
    email: email,
    notificationConsent: notificationConsent,
    locale: locale,
    practitionerId: practitionerId,
    practitionerName: practitionerName,
    durationMinutes: durationMinutes,
    arrivalAt: arrivalAt,
    arrivalBy: arrivalBy,
    calledAt: calledAt,
    visitMode: visitMode,
    videoReady: videoReady,
    videoFeePaise: videoFeePaise,
    videoFeeStatus: videoFeeStatus,
    videoFeeMode: videoFeeMode,
    videoFeeUpiLink: videoFeeUpiLink,
  );
}

class InventoryItem {
  const InventoryItem({
    this.id = '',
    required this.name,
    required this.invoiceNumber,
    required this.quantityIn,
    required this.remainingQuantity,
    this.unit = 'units',
    this.batchNumber = '',
    this.supplier = '',
    this.manufacturer = '',
    this.purchaseRate = 0,
    this.mrp = 0,
    this.minimumLevel = 0,
    this.purchaseDate,
    this.expiryDate,
    this.notes = '',
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String invoiceNumber;
  final String batchNumber;
  final String supplier;
  final String manufacturer;
  final double quantityIn;
  final double remainingQuantity;
  final String unit;
  final double purchaseRate;
  final double mrp;
  final double minimumLevel;
  final DateTime? purchaseDate;
  final DateTime? expiryDate;
  final String notes;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  double get usedQuantity =>
      (quantityIn - remainingQuantity).clamp(0, double.infinity).toDouble();
  bool get isLowStock => remainingQuantity <= minimumLevel;
  bool get isExpired =>
      expiryDate != null && expiryDate!.isBefore(DateTime.now());
  bool get expiresSoon =>
      expiryDate != null &&
      !isExpired &&
      expiryDate!.isBefore(DateTime.now().add(const Duration(days: 60)));

  factory InventoryItem.fromMap(Map<String, dynamic> data, String id) {
    final quantity = _doubleFrom(
      data['quantity_in'] ?? data['quantity_medicine'] ?? data['quantity'],
    );
    return InventoryItem(
      id: id,
      name:
          data['name']?.toString() ??
          data['brand_name']?.toString() ??
          data['short_name']?.toString() ??
          '',
      invoiceNumber:
          data['invoice_number']?.toString() ??
          data['bill_number']?.toString() ??
          '',
      batchNumber: data['batch_number']?.toString() ?? '',
      supplier:
          data['supplier']?.toString() ??
          data['purchasing_person']?.toString() ??
          '',
      manufacturer:
          data['manufacturer']?.toString() ??
          data['manufacturer_name']?.toString() ??
          '',
      quantityIn: quantity,
      remainingQuantity: data.containsKey('remaining_quantity')
          ? _doubleFrom(data['remaining_quantity'])
          : quantity,
      unit: data['unit']?.toString() ?? 'units',
      purchaseRate: _doubleFrom(
        data['purchase_rate'] ?? data['rate_of_purchase'],
      ),
      mrp: _doubleFrom(data['mrp']),
      minimumLevel: _doubleFrom(
        data['minimum_level'] ?? data['minimum_availability'],
      ),
      purchaseDate: _dateTimeFrom(
        data['purchase_date'] ?? data['date_of_purchase'],
      ),
      expiryDate: _dateTimeFrom(data['expiry_date']),
      notes: data['notes']?.toString() ?? '',
      createdAt: _dateTimeFrom(data['created_at']),
      updatedAt: _dateTimeFrom(data['updated_at']),
    );
  }

  Map<String, dynamic> toMap() => {
    'name': name.trim(),
    'name_search': name.toLowerCase().trim(),
    'invoice_number': invoiceNumber.trim(),
    'batch_number': batchNumber.trim(),
    'supplier': supplier.trim(),
    'manufacturer': manufacturer.trim(),
    'quantity_in': quantityIn,
    'remaining_quantity': remainingQuantity,
    'unit': unit,
    'purchase_rate': purchaseRate,
    'mrp': mrp,
    'minimum_level': minimumLevel,
    'purchase_date': purchaseDate == null
        ? null
        : Timestamp.fromDate(purchaseDate!),
    'expiry_date': expiryDate == null ? null : Timestamp.fromDate(expiryDate!),
    'notes': notes.trim(),
    'created_at': createdAt == null
        ? FieldValue.serverTimestamp()
        : Timestamp.fromDate(createdAt!),
    'updated_at': FieldValue.serverTimestamp(),
  };

  InventoryItem copyWith({double? remainingQuantity}) => InventoryItem(
    id: id,
    name: name,
    invoiceNumber: invoiceNumber,
    quantityIn: quantityIn,
    remainingQuantity: remainingQuantity ?? this.remainingQuantity,
    unit: unit,
    batchNumber: batchNumber,
    supplier: supplier,
    manufacturer: manufacturer,
    purchaseRate: purchaseRate,
    mrp: mrp,
    minimumLevel: minimumLevel,
    purchaseDate: purchaseDate,
    expiryDate: expiryDate,
    notes: notes,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

enum FinanceEntryType {
  income,
  expense;

  static FinanceEntryType fromValue(dynamic value) =>
      value?.toString().toLowerCase() == 'expense'
      ? FinanceEntryType.expense
      : FinanceEntryType.income;
}

class FinanceEntry {
  const FinanceEntry({
    this.id = '',
    required this.type,
    required this.amount,
    required this.category,
    required this.occurredAt,
    this.description = '',
    this.paymentMethod = 'cash',
    this.createdBy = '',
    this.createdAt,
  });

  final String id;
  final FinanceEntryType type;
  final double amount;
  final String category;
  final DateTime occurredAt;
  final String description;
  final String paymentMethod;
  final String createdBy;
  final DateTime? createdAt;

  factory FinanceEntry.fromMap(Map<String, dynamic> data, String id) =>
      FinanceEntry(
        id: id,
        type: FinanceEntryType.fromValue(data['type']),
        amount: _doubleFrom(data['amount']),
        category: data['category']?.toString() ?? '',
        occurredAt: _dateTimeFrom(data['occurred_at']) ?? DateTime.now(),
        description: data['description']?.toString() ?? '',
        paymentMethod: data['payment_method']?.toString() ?? 'cash',
        createdBy: data['created_by']?.toString() ?? '',
        createdAt: _dateTimeFrom(data['created_at']),
      );

  Map<String, dynamic> toMap() => {
    'type': type.name,
    'amount': amount,
    'category': category.trim(),
    'occurred_at': Timestamp.fromDate(occurredAt),
    'description': description.trim(),
    'payment_method': paymentMethod,
    'created_by': createdBy,
    'created_at': createdAt == null
        ? FieldValue.serverTimestamp()
        : Timestamp.fromDate(createdAt!),
    'updated_at': FieldValue.serverTimestamp(),
  };
}
