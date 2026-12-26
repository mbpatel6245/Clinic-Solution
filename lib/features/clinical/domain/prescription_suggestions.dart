import '../../../data/datasources/clinical_models.dart';

/// What to offer so a doctor can choose instead of type. Clinical wording
/// stays in English, as on the prescriptions themselves.
const commonComplaints = [
  'Fever',
  'Cough',
  'Cold',
  'Sore throat',
  'Headache',
  'Body ache',
  'Stomach pain',
  'Vomiting',
  'Loose motions',
  'Acidity',
  'Weakness',
  'Back pain',
  'Joint pain',
  'Knee pain',
  'Chest pain',
  'Breathlessness',
  'Giddiness',
  'Itching',
  'Skin rash',
  'Constipation',
  'Loss of appetite',
  'Burning while passing urine',
  'Ear pain',
  'Toothache',
  'Eye redness',
  'Poor sleep',
  'Palpitations',
  'Swelling of feet',
  'Neck pain',
  'Injury',
  'Follow-up visit',
];

const commonDurationsOfIllness = [
  'for 1 day',
  'for 2 days',
  'for 3 days',
  'for 1 week',
  'for 2 weeks',
  'for 1 month',
];

const commonInvestigations = [
  'CBC',
  'Fasting blood sugar',
  'Post-meal blood sugar',
  'HbA1c',
  'Urine routine and microscopy',
  'Thyroid profile (TSH)',
  'Lipid profile',
  'Liver function test',
  'Kidney function test',
  'Serum creatinine',
  'Serum electrolytes',
  'Malaria test',
  'Dengue NS1',
  'Widal test',
  'CRP',
  'ESR',
  'Vitamin D',
  'Vitamin B12',
  'Uric acid',
  'Urine culture',
  'Stool routine',
  'ECG',
  'Chest X-ray',
  'Ultrasound abdomen',
  'X-ray knee',
  'X-ray lumbar spine',
];

/// Diagnoses are saved as a comma-separated list, so none may hold a comma.
const commonDiagnoses = [
  'Viral fever',
  'Upper respiratory tract infection',
  'Acute pharyngitis',
  'Acute bronchitis',
  'Allergic rhinitis',
  'Bronchial asthma',
  'Acid peptic disease',
  'Acute gastroenteritis',
  'Essential hypertension',
  'Type 2 diabetes mellitus',
  'Hypothyroidism',
  'Dyslipidaemia',
  'Iron deficiency anaemia',
  'Vitamin D deficiency',
  'Urinary tract infection',
  'Migraine',
  'Tension headache',
  'Low back pain',
  'Osteoarthritis',
  'Cervical spondylosis',
  'Urticaria',
  'Fungal skin infection',
  'Eczema',
  'Dengue fever',
  'Malaria',
  'Typhoid fever',
  'Conjunctivitis',
  'Otitis media',
  'Constipation',
  'Anxiety',
];

const commonAdvice = [
  'Drink plenty of fluids and rest',
  'Come back if not better in 3 days',
  'Complete the full course of medicines',
  'Avoid spicy and oily food',
  'Reduce salt in food',
  'Avoid sugar and sweet drinks',
  'Walk 30 minutes daily',
  'Steam inhalation twice a day',
  'Warm salt water gargles',
  'Eat light home-cooked food',
  'Drink boiled or filtered water',
  'Do not stop medicines without asking the doctor',
  'Avoid heavy lifting',
  'Hot fomentation twice a day',
  'Stop smoking and tobacco',
  'Avoid alcohol',
  'Sleep and eat on time',
  'Bring the test reports to the next visit',
];

/// Labels only: the doctor writes the measured value after one.
const vitalLabels = ['BP', 'Pulse', 'Temp', 'SpO2', 'Wt', 'Ht'];

/// Generic names only, and never a dose: that stays the doctor's decision.
const commonMedicines = [
  'Paracetamol 500 mg tablet',
  'Paracetamol 650 mg tablet',
  'Ibuprofen 400 mg tablet',
  'Diclofenac 50 mg tablet',
  'Aceclofenac 100 mg tablet',
  'Cetirizine 10 mg tablet',
  'Levocetirizine 5 mg tablet',
  'Montelukast 10 mg tablet',
  'Fexofenadine 120 mg tablet',
  'Pantoprazole 40 mg tablet',
  'Omeprazole 20 mg capsule',
  'Rabeprazole 20 mg tablet',
  'Domperidone 10 mg tablet',
  'Ondansetron 4 mg tablet',
  'Dicyclomine 10 mg tablet',
  'ORS sachet',
  'Zinc 20 mg tablet',
  'Loperamide 2 mg capsule',
  'Amoxicillin 500 mg capsule',
  'Amoxicillin + clavulanic acid 625 mg tablet',
  'Azithromycin 500 mg tablet',
  'Cefixime 200 mg tablet',
  'Ciprofloxacin 500 mg tablet',
  'Doxycycline 100 mg capsule',
  'Metronidazole 400 mg tablet',
  'Nitrofurantoin 100 mg capsule',
  'Albendazole 400 mg tablet',
  'Fluconazole 150 mg tablet',
  'Metformin 500 mg tablet',
  'Glimepiride 1 mg tablet',
  'Sitagliptin 100 mg tablet',
  'Amlodipine 5 mg tablet',
  'Telmisartan 40 mg tablet',
  'Losartan 50 mg tablet',
  'Metoprolol 25 mg tablet',
  'Atorvastatin 10 mg tablet',
  'Rosuvastatin 10 mg tablet',
  'Aspirin 75 mg tablet',
  'Clopidogrel 75 mg tablet',
  'Levothyroxine 50 mcg tablet',
  'Ferrous ascorbate + folic acid tablet',
  'Folic acid 5 mg tablet',
  'Calcium + vitamin D3 tablet',
  'Vitamin D3 60000 IU capsule',
  'Vitamin B complex tablet',
  'Methylcobalamin 1500 mcg tablet',
  'Salbutamol 100 mcg inhaler',
  'Clotrimazole 1% cream',
  'Mupirocin 2% ointment',
  'Paracetamol 250 mg/5 ml syrup',
  'Cetirizine 5 mg/5 ml syrup',
];

const commonDosages = [
  '1 tablet',
  '½ tablet',
  '2 tablets',
  '1 capsule',
  '2.5 ml',
  '5 ml',
  '10 ml',
  '1 sachet',
  '1 drop',
  '2 drops',
  '1 puff',
  '2 puffs',
  'Thin layer',
];

const commonFrequencies = [
  '1-0-1 (morning and night)',
  '1-1-1 (morning, afternoon and night)',
  '1-0-0 (morning)',
  '0-0-1 (night)',
  '0-1-0 (afternoon)',
  '1-1-1-1 (4 times a day)',
  'Every 6 hours',
  'Every 8 hours',
  'Only if needed',
  'Once a week',
];

const commonDurations = [
  '3 days',
  '5 days',
  '7 days',
  '10 days',
  '2 weeks',
  '1 month',
  '2 months',
  '3 months',
];

const commonInstructions = [
  'After food',
  'Before food',
  'With food',
  '30 minutes before breakfast',
  'At bedtime',
  'With a full glass of water',
  'Apply on the affected area',
];

/// Medicines are dosed by weight for children, so an adult's dose is never
/// offered for them. An unknown age counts as a child.
bool isAdult(double? years) => years != null && years >= 18;

/// A medicine this clinic prescribed before, with how it was last given.
class UsedMedicine {
  const UsedMedicine(this.line, this.times);
  final MedicineLine line;
  final int times;
}

class PrescriptionSuggestions {
  PrescriptionSuggestions._({
    required this.complaints,
    required this.investigations,
    required this.diagnoses,
    required this.advice,
    required this.medicines,
  });

  final List<String> complaints, investigations, diagnoses, advice;

  /// Most prescribed first.
  final List<UsedMedicine> medicines;

  /// Learns from [visits] (newest first) of the whole clinic, without
  /// reading anything more than the page already has.
  ///
  /// Free text can name a person, so a phrase is offered to other patients
  /// only after it was written for at least two of them. [patientId]'s own
  /// diagnoses always come first.
  factory PrescriptionSuggestions.from(
    List<PrescriptionModel> visits, {
    String patientId = '',
    DateTime? now,
  }) {
    final complaints = _Phrases(), investigations = _Phrases();
    final diagnoses = _Phrases(), advice = _Phrases();
    final own = <String>[];
    final lines = <String, MedicineLine>{};
    final times = <String, int>{};
    final today = now ?? DateTime.now();
    for (final visit in visits) {
      final who = visit.patient.id;
      complaints.add(who, visit.complaints.split(_listBreak));
      investigations.add(who, visit.investigation.split(_listBreak));
      diagnoses.add(who, visit.diagnoses);
      advice.add(who, visit.advice.split('\n'));
      if (patientId.isNotEmpty && who == patientId) own.addAll(visit.diagnoses);
      final at = visit.visitDate ?? visit.createdAt ?? today;
      if (!isAdult(visit.patient.ageInYearsAt(at))) continue;
      for (final m in visit.medicines.where((m) => !m.isEmpty)) {
        final key = suggestionKey(m.name);
        lines.putIfAbsent(key, () => m);
        times[key] = (times[key] ?? 0) + 1;
      }
    }
    final used = [
      for (final e in lines.entries) UsedMedicine(e.value, times[e.key]!),
    ];
    return PrescriptionSuggestions._(
      complaints: _distinct([...complaints.shared, ...commonComplaints]),
      investigations: _distinct([
        ...investigations.shared,
        ...commonInvestigations,
      ]),
      diagnoses: _distinct([...own, ...diagnoses.shared, ...commonDiagnoses]),
      advice: _distinct([...advice.shared, ...commonAdvice]),
      medicines: _byUse(used, (m) => m.times),
    );
  }
}

final _listBreak = RegExp(r'[,\n;]');

String suggestionKey(String text) =>
    text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

List<String> _distinct(Iterable<String> values) {
  final seen = <String>{};
  return [
    for (final v in values)
      if (v.trim().isNotEmpty && seen.add(suggestionKey(v))) v.trim(),
  ];
}

/// Most used first; equal counts keep their order (newest first).
List<T> _byUse<T>(List<T> items, int Function(T) times) {
  final order = {for (final (i, item) in items.indexed) item: i};
  return [...items]..sort((a, b) {
    final byTimes = times(b).compareTo(times(a));
    return byTimes != 0 ? byTimes : order[a]!.compareTo(order[b]!);
  });
}

class _Phrases {
  static const _longest = 60;
  final _wording = <String, String>{};
  final _patients = <String, Set<String>>{};

  void add(String patient, Iterable<String> phrases) {
    if (patient.isEmpty) return;
    for (final phrase in phrases) {
      final text = phrase.trim();
      if (text.length < 2 || text.length > _longest) continue;
      final key = suggestionKey(text);
      _wording.putIfAbsent(key, () => text);
      (_patients[key] ??= {}).add(patient);
    }
  }

  List<String> get shared => _byUse([
    for (final key in _wording.keys)
      if (_patients[key]!.length >= 2) key,
  ], (key) => _patients[key]!.length).map((key) => _wording[key]!).toList();
}
