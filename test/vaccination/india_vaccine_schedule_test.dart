import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/vaccination/domain/india_vaccine_schedule.dart';
import 'package:clinic_solution/l10n/catalog/label_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

ScheduledDose find(VaccineProgramme programme, String label) =>
    indiaVaccineSchedule[programme]!.singleWhere((d) => d.label == label);

VaccinationRecord record(String vaccine, [int dose = 1]) => VaccinationRecord(
  patientName: 'Asha',
  vaccine: vaccine,
  doseNumber: dose,
  administeredAt: DateTime(2026, 6, 1),
);

void main() {
  const national = VaccineProgramme.national;
  const iap = VaccineProgramme.iap;

  test('every dose is listed once and every note has words', () {
    for (final doses in indiaVaccineSchedule.values) {
      expect({for (final d in doses) d.label}.length, doses.length);
      for (final d in doses) {
        if (d.note == null) continue;
        final text = LabelCatalog.text('vaccineSchedule', d.note!, 'en');
        expect(text, contains(' '), reason: d.note);
      }
    }
  });

  test('a baby of 7 weeks is due the 6-week doses', () {
    final plan = VaccinePlan(
      today: DateTime(2026, 12, 26),
      birth: DateTime(2026, 11, 7),
      records: [record('BCG')],
    );
    final due = [
      for (final d in plan.doses(national))
        if (plan.statusOf(d) == VaccineStatus.due) d.label,
    ];
    expect(due, ['OPV 1', 'Pentavalent 1', 'Rotavirus 1', 'fIPV 1', 'PCV 1']);
    expect(plan.statusOf(find(national, 'BCG 1')), VaccineStatus.recorded);
    expect(
      plan.statusOf(find(national, 'OPV birth dose')),
      VaccineStatus.pastAge,
    );
    expect(plan.statusOf(find(national, 'OPV 2')), VaccineStatus.upcoming);
  });

  test('an adult is not told that childhood vaccines are due', () {
    final plan = VaccinePlan(
      today: DateTime(2026, 12, 26),
      birth: DateTime(1986, 1, 1),
    );
    for (final programme in [national, iap]) {
      for (final d in plan.doses(programme)) {
        expect(plan.statusOf(d), VaccineStatus.pastAge, reason: d.label);
      }
    }
  });

  test('combined vaccines count on both schedules', () {
    final five = VaccinePlan(
      today: DateTime(2026, 12, 26),
      records: [record('Pentavalent'), record('MMR')],
    );
    for (final label in ['DTwP/DTaP 1', 'Hib 1', 'Hepatitis B 2']) {
      expect(five.statusOf(find(iap, label)), VaccineStatus.recorded);
    }
    expect(five.statusOf(find(national, 'MR 1')), VaccineStatus.recorded);

    final part = VaccinePlan(
      today: DateTime(2026, 12, 26),
      records: [record('DTwP/DTaP'), record('Hib'), record('MR')],
    );
    expect(
      part.statusOf(find(national, 'Pentavalent 1')),
      VaccineStatus.unknown,
    );
    expect(part.statusOf(find(iap, 'MMR 1')), VaccineStatus.unknown);
  });

  test('the next dose keeps the gap after a late dose', () {
    final plan = VaccinePlan(
      today: DateTime(2026, 12, 26),
      birth: DateTime(2026, 1, 1),
    );
    final first = find(national, 'OPV 1');
    // On time: 10 weeks old. Late: 4 weeks later.
    expect(
      plan.nextDose(first, national, DateTime(2026, 2, 12)),
      DateTime(2026, 3, 12),
    );
    expect(
      plan.nextDose(first, national, DateTime(2026, 12, 1)),
      DateTime(2026, 12, 29),
    );
    expect(
      plan.nextDose(find(national, 'BCG 1'), national, DateTime(2026, 1, 1)),
      isNull,
    );
  });

  test('male patients are not offered the girls and pregnancy doses', () {
    final plan = VaccinePlan(today: DateTime(2026), gender: 'Male');
    expect(plan.doses(VaccineProgramme.pregnancy), isEmpty);
    expect(plan.doses(national).any((d) => d.vaccine == 'HPV'), isFalse);
    expect(plan.doses(iap).any((d) => d.vaccine == 'HPV'), isTrue);
  });

  test('a month too short for the day ends on its last day', () {
    expect(
      const VaccineAge(6, VaccineAgeUnit.months).after(DateTime(2026, 8, 31)),
      DateTime(2027, 2, 28),
    );
  });
}
