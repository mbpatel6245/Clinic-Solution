import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';

/// Fictional sample data matching the Figma frames, for visual review only.
final reviewNow = DateTime(2026, 10, 20, 10, 55);
const reviewClinic = ClinicProfile(
  id: 'demo',
  name: 'Aarogya Clinic',
  address: 'Indiranagar, Bengaluru',
);

List<PatientModel> reviewPatients() => [
  for (final (i, n) in const [
    ('MDF-2034', 'Kavita Rao'),
    ('MDF-2056', 'Arjun Nair'),
    ('MDF-2072', 'Meera Iyer'),
    ('MDF-2091', 'Vikram Singh'),
    ('MDF-2083', 'Priya Sharma'),
    ('MDF-2104', 'Suresh Patel'),
    ('MDF-2118', 'Neha Desai'),
    ('MDF-2126', 'Amit Joshi'),
  ].indexed)
    PatientModel(
      id: n.$1,
      firstName: n.$2,
      age: 30 + i,
      gender: i.isEven ? 'female' : 'male',
      phone: '98450${10000 + i * 137}',
      createdAt: DateTime(2026, 9, 1 + i),
    ),
];

List<AppointmentModel> reviewAppointments() {
  final patients = reviewPatients();
  const reasons = [
    'Routine review',
    'Consultation',
    'Follow-up',
    'Consultation',
    'Follow-up',
    'Consultation',
    'Consultation',
    'Follow-up',
  ];
  const statuses = [
    'completed',
    'completed',
    'completed',
    'completed',
    'confirmed',
    'confirmed',
    'booked',
    'booked',
  ];
  return [
    for (final (i, p) in patients.indexed)
      AppointmentModel(
        id: 'a$i',
        patientName: p.firstName,
        phone: p.phone,
        patientId: p.id,
        patient: p,
        reason: reasons[i],
        scheduledAt: DateTime(2026, 10, 20, 9 + i ~/ 2, i.isEven ? 0 : 30),
        arrivalAt: i < 6
            ? DateTime(2026, 10, 20, 8 + (i + 1) ~/ 2, i.isEven ? 45 : 20)
            : null,
        status: statuses[i],
        practitionerId: 'dr-1',
        practitionerName: 'Dr. Ananya Mehta',
      ),
  ];
}

/// Three synthetic visits for the first review patient, newest first.
List<PrescriptionModel> reviewVisits() {
  final patient = reviewPatients().first;
  return [
    PrescriptionModel(
      id: 'rx-3',
      patient: patient,
      diagnoses: const ['Type 2 diabetes mellitus', 'Essential hypertension'],
      complaints: 'Routine review, occasional headaches',
      vitals: 'BP 128/82, Pulse 76, Wt 78.4 kg, SpO2 98',
      advice: 'Continue medicines, walk 30 minutes daily',
      medicines: const [
        MedicineLine(
          name: 'Metformin 500 mg',
          dosage: 'Tablet',
          frequency: '1-0-1',
          duration: '30 days',
          instructions: 'After meals',
        ),
        MedicineLine(
          name: 'Telmisartan 40 mg',
          dosage: 'Tablet',
          frequency: '1-0-0',
          duration: '30 days',
          instructions: 'Morning, before breakfast',
        ),
      ],
      visitDate: reviewNow.subtract(const Duration(days: 4)),
      followUpDate: reviewNow.add(const Duration(days: 26)),
    ),
    PrescriptionModel(
      id: 'rx-2',
      patient: patient,
      diagnoses: const ['Acute pharyngitis'],
      complaints: 'Sore throat for three days',
      vitals: 'BP 132/84, Pulse 82, Temp 99.1',
      advice: 'Warm saline gargles',
      visitDate: reviewNow.subtract(const Duration(days: 52)),
    ),
    PrescriptionModel(
      id: 'rx-1',
      patient: patient,
      diagnoses: const ['Type 2 diabetes mellitus'],
      complaints: 'New patient assessment',
      visitDate: reviewNow.subtract(const Duration(days: 140)),
    ),
  ];
}
