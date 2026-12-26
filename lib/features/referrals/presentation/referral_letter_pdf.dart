import 'dart:typed_data';

import '../../../core/text/doctor_title.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../data/datasources/patient_intake.dart';
import '../../../data/datasources/prescription_print_settings.dart';
import '../../../l10n/catalog/label_catalog.dart';
import '../../../services/prescription_document.dart';
import '../domain/referral_letter.dart';

/// Prints a referral letter on the clinic's prescription letterhead, in any
/// of the app's languages. Patient-entered text is printed as written.
abstract final class ReferralLetterPdf {
  static String label(String language, String key) =>
      LabelCatalog.text('referral', key, language);

  static List<(String, String)> sections(
    ReferralLetter letter,
    String language,
  ) {
    String l(String key) => label(language, key);
    final to = [
      letter.toName,
      letter.toSpecialty,
      letter.toFacility,
      letter.toContact,
    ].where((v) => v.trim().isNotEmpty).join('\n');
    return [
      (l('to'), to),
      (l('urgency'), l('urgency_${letter.urgency}')),
      (l('reason'), letter.reason),
      if (letter.summary.trim().isNotEmpty) (l('summary'), letter.summary),
      if (letter.medicines.trim().isNotEmpty)
        (l('medicines'), letter.medicines),
      if (letter.investigations.trim().isNotEmpty)
        (l('investigations'), letter.investigations),
      ('', l('closing')),
      (
        '',
        [
          '\n____________________________',
          if (letter.authorName.trim().isNotEmpty)
            doctorTitle(letter.authorName),
          if (letter.qualifications.trim().isNotEmpty) letter.qualifications,
          if (letter.registration.trim().isNotEmpty)
            '${l('registration')}: ${letter.registration}',
        ].join('\n'),
      ),
    ];
  }

  static Future<Uint8List> build(
    ReferralLetter letter,
    ClinicProfile clinic,
    String language,
  ) async {
    await LabelCatalog.load(language);
    final date = letter.createdAt == null
        ? null
        : ClinicSchedule.local(clinic, letter.createdAt!);
    return PrescriptionDocument.build(
      record: PrescriptionModel(patient: letter.patient, visitDate: date),
      clinic: clinic,
      settings: PrescriptionPrintSettings(
        clinicianName: letter.authorName,
        qualifications: letter.qualifications,
        registration: letter.registration,
        showDiagnoses: false,
        showVitals: false,
        showPhone: true,
      ),
      language: language,
      documentTitle: label(language, 'title'),
      documentSections: sections(letter, language),
    );
  }
}
