import 'package:clinic_solution/core/store/store.dart';

import '../../../data/datasources/clinical_models.dart';

const referralUrgencies = ['routine', 'soon', 'urgent'];

/// A referral letter from a clinic doctor to another doctor or hospital.
///
/// The letter keeps a copy of the patient details it was written with, so a
/// reprint matches what was sent even if the patient record changes later.
/// Letters are never edited: a doctor withdraws a wrong one and writes again.
class ReferralLetter {
  const ReferralLetter({
    this.id = '',
    required this.patient,
    required this.toName,
    this.toSpecialty = '',
    this.toFacility = '',
    this.toContact = '',
    this.urgency = 'routine',
    required this.reason,
    this.summary = '',
    this.medicines = '',
    this.investigations = '',
    this.authorId = '',
    this.authorName = '',
    this.qualifications = '',
    this.registration = '',
    this.status = 'issued',
    this.createdAt,
  });

  factory ReferralLetter.fromMap(Map<String, dynamic> d, String id) {
    final p = d['patient'] is Map
        ? Map<String, dynamic>.from(d['patient'] as Map)
        : <String, dynamic>{};
    return ReferralLetter(
      id: id,
      patient: PatientModel(
        id: '${d['patient_id'] ?? ''}',
        firstName: '${p['name'] ?? ''}',
        age: p['age'] is num ? (p['age'] as num).toInt() : null,
        ageUnit: '${p['age_unit'] ?? 'years'}',
        gender: '${p['gender'] ?? ''}',
        phone: '${p['phone'] ?? ''}',
        allergies: [
          for (final v in (p['allergies'] as List? ?? const [])) '$v',
        ],
      ),
      toName: '${d['to_name'] ?? ''}',
      toSpecialty: '${d['to_specialty'] ?? ''}',
      toFacility: '${d['to_facility'] ?? ''}',
      toContact: '${d['to_contact'] ?? ''}',
      urgency: referralUrgencies.contains(d['urgency'])
          ? '${d['urgency']}'
          : 'routine',
      reason: '${d['reason'] ?? ''}',
      summary: '${d['summary'] ?? ''}',
      medicines: '${d['medicines'] ?? ''}',
      investigations: '${d['investigations'] ?? ''}',
      authorId: '${d['author_id'] ?? ''}',
      authorName: '${d['author_name'] ?? ''}',
      qualifications: '${d['qualifications'] ?? ''}',
      registration: '${d['registration'] ?? ''}',
      status: d['status'] == 'withdrawn' ? 'withdrawn' : 'issued',
      createdAt: d['created_at'] is Timestamp
          ? (d['created_at'] as Timestamp).toDate()
          : null,
    );
  }

  final String id;

  /// Snapshot of the patient at the time of writing.
  final PatientModel patient;
  final String toName, toSpecialty, toFacility, toContact, urgency;
  final String reason, summary, medicines, investigations;
  final String authorId, authorName, qualifications, registration, status;
  final DateTime? createdAt;

  bool get withdrawn => status == 'withdrawn';

  /// The fields a new letter is created with. The store adds the time.
  Map<String, Object?> toCreateMap() => {
    'patient_id': patient.id,
    'patient': {
      'name': patient.fullName,
      'age': ?patient.age,
      'age_unit': patient.ageUnit,
      'gender': patient.gender,
      'phone': patient.phone,
      'allergies': patient.allergies.take(30).toList(),
    },
    'to_name': toName.trim(),
    'to_specialty': toSpecialty.trim(),
    'to_facility': toFacility.trim(),
    'to_contact': toContact.trim(),
    'urgency': urgency,
    'reason': reason.trim(),
    'summary': summary.trim(),
    'medicines': medicines.trim(),
    'investigations': investigations.trim(),
    'author_id': authorId,
    'author_name': authorName.trim(),
    'qualifications': qualifications.trim(),
    'registration': registration.trim(),
    'status': 'issued',
  };

  /// Medicines from the patient's latest visit, one per line, to start the
  /// letter with. The doctor reviews them before sending.
  static String medicinesFrom(PrescriptionModel? visit) => [
    for (final m in visit?.medicines ?? const <MedicineLine>[])
      if (!m.isEmpty)
        [
          m.name,
          m.dosage,
          m.frequency,
          m.duration,
        ].where((v) => v.trim().isNotEmpty).join(' · '),
  ].join('\n');

  /// Diagnoses and complaints from the latest visit, as a starting summary.
  static String summaryFrom(PrescriptionModel? visit) => [
    if (visit?.diagnoses.isNotEmpty == true) visit!.diagnoses.join(', '),
    if (visit?.complaints.trim().isNotEmpty == true) visit!.complaints.trim(),
    if (visit?.vitals.trim().isNotEmpty == true) visit!.vitals.trim(),
  ].join('\n');
}
