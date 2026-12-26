import '../../../data/datasources/clinical_models.dart';
import '../../../data/datasources/workflow_models.dart';
import '../../../services/firestore_services.dart';

/// Ready-made templates every clinic has from its first patient.
///
/// They live in the app, so nothing is written for a clinic until it changes
/// one. The changed copy is then saved under the same id and replaces ours.
/// Clinical wording stays in English, as on the prescriptions themselves.
///
/// Written for adults. No antibiotics, no painkillers other than paracetamol,
/// and no medicines for long-term conditions: the doctor chooses those.
const starterTemplates = [
  PrescriptionTemplate(
    id: 'uvilo_fever',
    readyMade: true,
    name: 'Fever',
    diagnoses: ['Acute febrile illness'],
    complaints: 'Fever, Body ache',
    investigation: 'CBC, Malaria test, Dengue NS1',
    advice:
        'Drink plenty of fluids and rest\n'
        'Come back if fever lasts more than 3 days',
    medicines: [
      MedicineLine(
        name: 'Paracetamol 650 mg tablet',
        dosage: '1 tablet',
        frequency: 'Up to 3 times a day, only if needed',
        duration: '3 days',
        instructions: 'After food, at least 6 hours apart',
      ),
    ],
  ),
  PrescriptionTemplate(
    id: 'uvilo_cold_cough',
    readyMade: true,
    name: 'Cold and cough',
    diagnoses: ['Upper respiratory tract infection'],
    complaints: 'Runny nose, Cough, Sore throat',
    advice:
        'Steam inhalation twice a day\n'
        'Warm salt water gargles\n'
        'Come back at once if breathing is difficult',
    medicines: [
      MedicineLine(
        name: 'Cetirizine 10 mg tablet',
        dosage: '1 tablet',
        frequency: '0-0-1 (night)',
        duration: '5 days',
        instructions: 'May cause drowsiness',
      ),
    ],
  ),
  PrescriptionTemplate(
    id: 'uvilo_acidity',
    readyMade: true,
    name: 'Acidity',
    diagnoses: ['Acid peptic disease'],
    complaints: 'Burning in the stomach, Acidity',
    advice:
        'Avoid spicy and oily food\n'
        'Eat small meals on time\n'
        'Do not lie down for 2 hours after food',
    medicines: [
      MedicineLine(
        name: 'Pantoprazole 40 mg tablet',
        dosage: '1 tablet',
        frequency: '1-0-0 (morning)',
        duration: '2 weeks',
        instructions: '30 minutes before breakfast',
      ),
    ],
  ),
  PrescriptionTemplate(
    id: 'uvilo_loose_motions',
    readyMade: true,
    name: 'Loose motions',
    diagnoses: ['Acute gastroenteritis'],
    complaints: 'Loose motions, Stomach pain',
    advice:
        'Eat light home-cooked food\n'
        'Drink boiled or filtered water\n'
        'Come back at once if there is blood in stool or very little urine',
    medicines: [
      MedicineLine(
        name: 'ORS sachet',
        dosage: '1 sachet in 1 litre of water',
        frequency: 'Sip after each loose motion',
        duration: '3 days',
        instructions: 'Use within 24 hours of mixing',
      ),
    ],
  ),
  PrescriptionTemplate(
    id: 'uvilo_headache',
    readyMade: true,
    name: 'Headache',
    diagnoses: ['Headache'],
    complaints: 'Headache',
    investigation: 'Blood pressure check',
    advice:
        'Sleep and eat on time\n'
        'Come back at once for sudden severe headache, vomiting or weakness',
    medicines: [
      MedicineLine(
        name: 'Paracetamol 650 mg tablet',
        dosage: '1 tablet',
        frequency: 'Up to 3 times a day, only if needed',
        duration: '3 days',
        instructions: 'After food, at least 6 hours apart',
      ),
    ],
  ),
  PrescriptionTemplate(
    id: 'uvilo_back_pain',
    readyMade: true,
    name: 'Back or muscle pain',
    diagnoses: ['Musculoskeletal pain'],
    complaints: 'Back pain',
    advice:
        'Hot fomentation twice a day\n'
        'Avoid heavy lifting\n'
        'Come back at once for numbness, weakness or trouble passing urine',
    medicines: [
      MedicineLine(
        name: 'Paracetamol 650 mg tablet',
        dosage: '1 tablet',
        frequency: 'Up to 3 times a day, only if needed',
        duration: '5 days',
        instructions: 'After food, at least 6 hours apart',
      ),
    ],
  ),
  PrescriptionTemplate(
    id: 'uvilo_skin_allergy',
    readyMade: true,
    name: 'Itching or skin allergy',
    diagnoses: ['Urticaria'],
    complaints: 'Itching, Skin rash',
    advice:
        'Avoid what started the rash, if known\n'
        'Come back at once for swelling of the face or trouble breathing',
    medicines: [
      MedicineLine(
        name: 'Cetirizine 10 mg tablet',
        dosage: '1 tablet',
        frequency: '0-0-1 (night)',
        duration: '5 days',
        instructions: 'May cause drowsiness',
      ),
    ],
  ),
  PrescriptionTemplate(
    id: 'uvilo_urine_burning',
    readyMade: true,
    name: 'Burning while passing urine',
    diagnoses: ['Suspected urinary tract infection'],
    complaints: 'Burning while passing urine, Frequent urination',
    investigation: 'Urine routine and microscopy, Urine culture',
    advice:
        'Drink plenty of water\n'
        'Come back at once for fever, chills or back pain',
  ),
  PrescriptionTemplate(
    id: 'uvilo_bp_follow_up',
    readyMade: true,
    name: 'High blood pressure follow-up',
    diagnoses: ['Essential hypertension'],
    complaints: 'Blood pressure follow-up',
    investigation: 'Serum creatinine, Serum electrolytes, Lipid profile, ECG',
    advice:
        'Reduce salt in food\n'
        'Walk 30 minutes daily\n'
        'Do not stop medicines without asking the doctor',
  ),
  PrescriptionTemplate(
    id: 'uvilo_diabetes_follow_up',
    readyMade: true,
    name: 'Diabetes follow-up',
    diagnoses: ['Type 2 diabetes mellitus'],
    complaints: 'Diabetes follow-up',
    investigation:
        'Fasting blood sugar, Post-meal blood sugar, HbA1c, '
        'Serum creatinine, Lipid profile',
    advice:
        'Avoid sugar and sweet drinks\n'
        'Walk 30 minutes daily\n'
        'Check feet daily for wounds\n'
        'Do not stop medicines without asking the doctor',
  ),
];

final _starterIds = {for (final t in starterTemplates) t.id};

/// Our own wording of a template, also after the clinic changed its copy.
PrescriptionTemplate? starterTemplate(String id) =>
    starterTemplates.where((t) => t.id == id).firstOrNull;

/// True for our templates and for the clinic's changed copies of them.
bool startedFromUvilo(PrescriptionTemplate template) =>
    _starterIds.contains(template.id);

/// The clinic's own templates first, then ours that it has not changed.
List<PrescriptionTemplate> withStarterTemplates(
  List<PrescriptionTemplate> saved,
) {
  final changed = {for (final t in saved) t.id};
  return [
    ...saved,
    for (final t in starterTemplates)
      if (!changed.contains(t.id)) t,
  ];
}

Stream<List<PrescriptionTemplate>> clinicTemplates(FirebaseFireStore service) =>
    service.streamPrescriptionTemplates().map(withStarterTemplates);
