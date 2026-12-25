/// A prescribed medicine that touches an allergy on the patient's record.
class AllergyMatch {
  const AllergyMatch(this.medicine, this.allergy, {this.related = false});
  final String medicine, allergy;

  /// A different family that can still cause a reaction, such as a
  /// cephalosporin for a patient allergic to penicillin.
  final bool related;
}

class _Family {
  const _Family({
    required this.said,
    this.endings = const [],
    this.beginnings = const [],
    this.names = const {},
    this.related,
  });

  /// How the family is written as an allergy.
  final List<String> said;

  /// Medicine names that end or begin like this belong to the family.
  final List<String> endings, beginnings;

  /// Other medicines and common Indian brands of the family.
  final Set<String> names;
  final String? related;

  /// Salts such as ferrous sulfate are not sulfa medicines.
  bool holds(String word) =>
      !_plainWords.contains(word) &&
      (names.contains(word) ||
          endings.any(word.endsWith) ||
          beginnings.any(word.startsWith));
}

/// Common families only. The screens say so, because a medicine missing here
/// gives no warning.
const _families = {
  'penicillin': _Family(
    said: ['penicillin', 'penicillins'],
    endings: ['cillin'],
    names: {
      'amoxyclav',
      'amoxiclav',
      'clavulanate',
      'clavulanic',
      'augmentin',
      'mox',
      'novamox',
      'moxikind',
      'moxclav',
      'clavam',
      'blumox',
      'wymox',
      'almox',
      'ampilox',
      'megapen',
      'pentids',
      'penidure',
      'piptaz',
      'zosyn',
    },
    related: 'cephalosporin',
  ),
  'cephalosporin': _Family(
    said: ['cephalosporin', 'cephalosporins'],
    beginnings: ['cef', 'ceph'],
    names: {
      'taxim',
      'zifi',
      'monocef',
      'mahacef',
      'gudcef',
      'cepodem',
      'sporidex',
      'phexin',
      'zocef',
    },
    related: 'penicillin',
  ),
  'sulfa': _Family(
    said: ['sulfa', 'sulpha', 'sulfonamide', 'sulfonamides', 'sulphonamide'],
    beginnings: ['sulfa', 'sulpha'],
    names: {
      'cotrimoxazole',
      'trimoxazole',
      'septran',
      'bactrim',
      'ciplin',
      'oriprim',
      'saaz',
      'silverex',
    },
  ),
  'nsaid': _Family(
    said: ['nsaid', 'nsaids', 'painkiller', 'painkillers'],
    endings: ['profen', 'fenac', 'oxicam', 'coxib'],
    names: {
      'aspirin',
      'acetylsalicylic',
      'naproxen',
      'ketorolac',
      'indomethacin',
      'mefenamic',
      'nimesulide',
      'etodolac',
      'brufen',
      'combiflam',
      'voveran',
      'zerodol',
      'hifenac',
      'disprin',
      'ecosprin',
      'nise',
      'meftal',
      'naprosyn',
      'ketorol',
      'dolonex',
      'nucoxia',
      'sumo',
      'flexon',
      'voltaren',
      'advil',
    },
  ),
  'quinolone': _Family(
    said: ['quinolone', 'quinolones', 'fluoroquinolone', 'fluoroquinolones'],
    endings: ['floxacin'],
    names: {'ciplox', 'zanocin', 'levomac', 'levoflox', 'oflox'},
  ),
  'macrolide': _Family(
    said: ['macrolide', 'macrolides'],
    endings: ['thromycin'],
    names: {'azithral', 'azee', 'zithromax', 'claribid', 'althrocin'},
  ),
  'tetracycline': _Family(
    said: ['tetracycline', 'tetracyclines'],
    endings: ['cycline'],
    names: {'doxy', 'minoz'},
  ),
};

/// Words that say nothing about which medicine is meant.
const _plainWords = {
  'acid',
  'allergic',
  'allergies',
  'allergy',
  'capsule',
  'capsules',
  'cream',
  'drops',
  'drug',
  'drugs',
  'forte',
  'injection',
  'known',
  'medicine',
  'medicines',
  'ointment',
  'reaction',
  'severe',
  'sulfate',
  'sulphate',
  'syrup',
  'tablet',
  'tablets',
  'with',
};

/// True for entries such as "None known" that record there is no allergy.
bool isNoAllergy(String value) => RegExp(
  r'^(none|none known|nil|no|na|n/a|nkda|nka|no known.*|no (drug )?allerg.*)$',
).hasMatch(value.trim().toLowerCase());

List<String> knownAllergies(Iterable<String> allergies) => [
  for (final item in allergies)
    if (item.trim().isNotEmpty && !isNoAllergy(item)) item.trim(),
];

Set<String> _words(String text) => {
  for (final word
      in text
          .toLowerCase()
          .replaceAll('co-trimoxazole', 'cotrimoxazole')
          .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)))
    if (word.isNotEmpty) word,
};

/// Medicines that match an allergy by name, by family or by related family.
List<AllergyMatch> checkAllergies(
  Iterable<String> allergies,
  Iterable<String> medicines,
) {
  final matches = <AllergyMatch>[];
  for (final medicine in medicines) {
    final name = _words(medicine);
    if (name.isEmpty) continue;
    for (final allergy in knownAllergies(allergies)) {
      final said = _words(allergy);
      final families = [
        for (final family in _families.values)
          if (said.any((w) => family.said.contains(w) || family.holds(w)))
            family,
      ];
      final sameName = said.any(
        (w) => w.length > 3 && !_plainWords.contains(w) && name.contains(w),
      );
      if (sameName || families.any((f) => name.any(f.holds))) {
        matches.add(AllergyMatch(medicine.trim(), allergy));
      } else if (families.any(
        (f) => f.related != null && name.any(_families[f.related]!.holds),
      )) {
        matches.add(AllergyMatch(medicine.trim(), allergy, related: true));
      }
    }
  }
  return matches;
}
