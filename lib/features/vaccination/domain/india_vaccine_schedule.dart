import '../../../data/datasources/enterprise_models.dart';

/// Vaccines recommended in India, by age. Checked on 2026-12-26 against:
///
/// * National programme (free at government centres): Ministry of Health
///   Universal Immunization Programme schedule and the PIB notes of March 2026.
///   The third fIPV dose at 9 months was added in January 2023; ministry pages
///   that list two doses repeat the older table. The single HPV dose for girls
///   aged 14 began as a campaign on 2026-02-28 and stays available on routine
///   immunization days after it (ministry HPV booklet, May 2026).
/// * IAP: Indian Academy of Pediatrics recommendations 2025, Indian Pediatrics
///   2026;63:311-324.
///
/// Both change. Check them again before editing a row.
enum VaccineProgramme { national, iap, pregnancy }

enum VaccineAgeUnit { weeks, months, years }

/// An age such as "6 weeks". Birth is 0 weeks.
class VaccineAge {
  const VaccineAge(this.value, this.unit);
  final int value;
  final VaccineAgeUnit unit;

  bool get isBirth => value == 0;

  /// This long after [start]. A month too short for the day ends on its last
  /// day, so 31 August plus 6 months is the end of February.
  DateTime after(DateTime start) {
    if (unit == VaccineAgeUnit.weeks) {
      return DateTime(start.year, start.month, start.day + value * 7);
    }
    final months = unit == VaccineAgeUnit.years ? value * 12 : value;
    final lastDay = DateTime(start.year, start.month + months + 1, 0).day;
    return DateTime(
      start.year,
      start.month + months,
      start.day < lastDay ? start.day : lastDay,
    );
  }
}

/// One dose on the schedule. [vaccine] is stored on the patient's record, so
/// it stays in English like a medicine name.
class ScheduledDose {
  const ScheduledDose(
    this.vaccine,
    this.age, {
    this.dose = 1,
    this.limitDays,
    this.note,
    this.girlsOnly = false,
  });

  final String vaccine;
  final int dose;

  /// Null for doses in pregnancy, which do not follow age.
  final VaccineAge? age;

  /// Last day of age on which the national programme starts this vaccine.
  final int? limitDays;

  /// A key in the `vaccineSchedule` labels.
  final String? note;
  final bool girlsOnly;

  String get label =>
      vaccine.contains('birth dose') ? vaccine : '$vaccine $dose';
}

const _birth = VaccineAge(0, VaccineAgeUnit.weeks);
const _w6 = VaccineAge(6, VaccineAgeUnit.weeks);
const _w10 = VaccineAge(10, VaccineAgeUnit.weeks);
const _w14 = VaccineAge(14, VaccineAgeUnit.weeks);
const _m6 = VaccineAge(6, VaccineAgeUnit.months);
const _m7 = VaccineAge(7, VaccineAgeUnit.months);
const _m9 = VaccineAge(9, VaccineAgeUnit.months);
const _m12 = VaccineAge(12, VaccineAgeUnit.months);
const _m15 = VaccineAge(15, VaccineAgeUnit.months);
const _m16 = VaccineAge(16, VaccineAgeUnit.months);
const _m18 = VaccineAge(18, VaccineAgeUnit.months);
const _y4 = VaccineAge(4, VaccineAgeUnit.years);
const _y5 = VaccineAge(5, VaccineAgeUnit.years);
const _y9 = VaccineAge(9, VaccineAgeUnit.years);
const _y10 = VaccineAge(10, VaccineAgeUnit.years);
const _y14 = VaccineAge(14, VaccineAgeUnit.years);
const _y16 = VaccineAge(16, VaccineAgeUnit.years);

const _year = 365;
const _fiveYears = 5 * 365;

const indiaVaccineSchedule = <VaccineProgramme, List<ScheduledDose>>{
  VaccineProgramme.national: [
    ScheduledDose('BCG', _birth, limitDays: _year),
    ScheduledDose(
      'Hepatitis B birth dose',
      _birth,
      limitDays: 1,
      note: 'within24Hours',
    ),
    ScheduledDose(
      'OPV birth dose',
      _birth,
      limitDays: 15,
      note: 'within15Days',
    ),
    ScheduledDose('OPV', _w6, limitDays: _fiveYears),
    ScheduledDose('Pentavalent', _w6, limitDays: _year, note: 'pentavalent'),
    ScheduledDose('Rotavirus', _w6, limitDays: _year),
    ScheduledDose('fIPV', _w6),
    ScheduledDose('PCV', _w6),
    ScheduledDose('OPV', _w10, dose: 2, limitDays: _fiveYears),
    ScheduledDose('Pentavalent', _w10, dose: 2, limitDays: _year),
    ScheduledDose('Rotavirus', _w10, dose: 2, limitDays: _year),
    ScheduledDose('OPV', _w14, dose: 3, limitDays: _fiveYears),
    ScheduledDose('Pentavalent', _w14, dose: 3, limitDays: _year),
    ScheduledDose('Rotavirus', _w14, dose: 3, limitDays: _year),
    ScheduledDose('fIPV', _w14, dose: 2),
    ScheduledDose('PCV', _w14, dose: 2),
    ScheduledDose('MR', _m9, limitDays: _fiveYears),
    ScheduledDose('fIPV', _m9, dose: 3),
    ScheduledDose('PCV booster', _m9),
    ScheduledDose('JE', _m9, note: 'endemicOnly'),
    ScheduledDose('MR', _m16, dose: 2, limitDays: _fiveYears),
    ScheduledDose('DTP booster', _m16),
    ScheduledDose('OPV booster', _m16, limitDays: _fiveYears),
    ScheduledDose('JE', _m16, dose: 2, note: 'endemicOnly'),
    ScheduledDose('DTP booster', _y5, dose: 2),
    ScheduledDose('Td', _y10),
    ScheduledDose(
      'HPV',
      _y14,
      limitDays: 15 * 365 + 3,
      note: 'hpvNational',
      girlsOnly: true,
    ),
    ScheduledDose('Td', _y16, dose: 2),
  ],
  VaccineProgramme.iap: [
    ScheduledDose('BCG', _birth),
    ScheduledDose('Hepatitis B birth dose', _birth, note: 'within24Hours'),
    ScheduledDose('OPV birth dose', _birth),
    ScheduledDose('DTwP/DTaP', _w6),
    ScheduledDose('IPV', _w6),
    ScheduledDose('Hib', _w6),
    ScheduledDose('Hepatitis B', _w6, dose: 2, note: 'countsBirthDose'),
    ScheduledDose('Rotavirus', _w6),
    ScheduledDose('PCV', _w6),
    ScheduledDose('DTwP/DTaP', _w10, dose: 2),
    ScheduledDose('IPV', _w10, dose: 2),
    ScheduledDose('Hib', _w10, dose: 2),
    ScheduledDose('Hepatitis B', _w10, dose: 3),
    ScheduledDose('Rotavirus', _w10, dose: 2),
    ScheduledDose('PCV', _w10, dose: 2),
    ScheduledDose('DTwP/DTaP', _w14, dose: 3),
    ScheduledDose('IPV', _w14, dose: 3),
    ScheduledDose('Hib', _w14, dose: 3),
    ScheduledDose('Hepatitis B', _w14, dose: 4),
    ScheduledDose('Rotavirus', _w14, dose: 3, note: 'rotavirusBrand'),
    ScheduledDose('PCV', _w14, dose: 3),
    ScheduledDose('Influenza', _m6, note: 'influenzaYearly'),
    ScheduledDose('Typhoid conjugate', _m6, note: 'typhoid'),
    ScheduledDose('Influenza', _m7, dose: 2),
    ScheduledDose('MMR', _m9),
    ScheduledDose('Hepatitis A', _m12, note: 'hepatitisALive'),
    ScheduledDose('MMR', _m15, dose: 2),
    ScheduledDose('Varicella', _m15),
    ScheduledDose('PCV booster', _m15),
    ScheduledDose('DTP booster', _m16),
    ScheduledDose('Hib booster', _m16),
    ScheduledDose('IPV booster', _m16),
    ScheduledDose('Hepatitis A', _m18, dose: 2, note: 'hepatitisAInactivated'),
    ScheduledDose('Varicella', _m18, dose: 2),
    ScheduledDose('DTP booster', _y4, dose: 2),
    ScheduledDose('IPV booster', _y4, dose: 2),
    ScheduledDose('MMR', _y4, dose: 3),
    ScheduledDose('HPV', _y9, note: 'hpvIap'),
    ScheduledDose('Tdap', _y10),
    ScheduledDose('Td', _y16, dose: 2, note: 'tdOrTdap'),
  ],
  VaccineProgramme.pregnancy: [
    ScheduledDose('Td in pregnancy', null, note: 'tdEarly'),
    ScheduledDose('Td in pregnancy', null, dose: 2, note: 'tdSecond'),
    ScheduledDose('Td booster in pregnancy', null, note: 'tdBooster'),
  ],
};

/// What a recorded or scheduled dose protects against, so a dose recorded from
/// one schedule also counts on the other: Pentavalent 1 is DTP 1, Hib 1 and
/// the second hepatitis B dose.
Set<String> _parts(String vaccine, int dose) {
  final name = vaccine.trim().toLowerCase();
  return switch (name) {
    'pentavalent' => {
      'dtwp/dtap|$dose',
      'hib|$dose',
      'hepatitis b|${dose + 1}',
    },
    'mmr' => {'mmr|$dose', 'mr|$dose'},
    _ => {'$name|$dose'},
  };
}

/// Works out where one patient stands on the schedule.
class VaccinePlan {
  VaccinePlan({
    required this.today,
    this.birth,
    String gender = '',
    Iterable<VaccinationRecord> records = const [],
  }) : _male = gender.trim().toLowerCase() == 'male' {
    for (final record in records) {
      _given.addAll(_parts(record.vaccine, record.doseNumber));
    }
  }

  final DateTime today;
  final DateTime? birth;
  final bool _male;
  final _given = <String>{};

  List<ScheduledDose> doses(VaccineProgramme programme) => [
    for (final dose in indiaVaccineSchedule[programme]!)
      if (!(_male &&
          (dose.girlsOnly || programme == VaccineProgramme.pregnancy)))
        dose,
  ];

  VaccineStatus statusOf(ScheduledDose dose) {
    if (_given.containsAll(_parts(dose.vaccine, dose.dose))) {
      return VaccineStatus.recorded;
    }
    final due = dueDate(dose);
    if (due == null) return VaccineStatus.unknown;
    if (due.isAfter(today)) return VaccineStatus.upcoming;
    final limit = dose.limitDays;
    final last = limit == null
        ? const VaccineAge(18, VaccineAgeUnit.years).after(birth!)
        : DateTime(birth!.year, birth!.month, birth!.day + limit);
    return today.isAfter(last) ? VaccineStatus.pastAge : VaccineStatus.due;
  }

  DateTime? dueDate(ScheduledDose dose) =>
      birth == null ? null : dose.age?.after(birth!);

  /// When the next dose of the same vaccine is due if [dose] is given on
  /// [given]. A late dose keeps the full gap the schedule leaves between the
  /// two, so the date is never too early.
  DateTime? nextDose(
    ScheduledDose dose,
    VaccineProgramme programme,
    DateTime given,
  ) {
    final next = doses(programme)
        .where((d) => d.vaccine == dose.vaccine && d.dose == dose.dose + 1)
        .firstOrNull;
    if (next == null || statusOf(next) == VaccineStatus.recorded) return null;
    if (dose.age == null) {
      return DateTime(given.year, given.month, given.day + 28);
    }
    final from = DateTime(2000);
    final gap = _days(dose.age!.after(from), next.age!.after(from));
    final spaced = DateTime(given.year, given.month, given.day + gap);
    final scheduled = dueDate(next);
    return scheduled != null && scheduled.isAfter(spaced) ? scheduled : spaced;
  }
}

/// Whole days between two dates, also where the clocks change.
int _days(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

enum VaccineStatus { due, upcoming, unknown, pastAge, recorded }
