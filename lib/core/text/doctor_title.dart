/// How doctors' names are shown. Names are saved as typed and get "Dr." only
/// when shown, so nobody has to edit a profile. Keep `doctorTitle` in
/// functions/src/doctor_title.ts in step.
final _doctor = RegExp(r'^(?:dr|doctor)\b[.\s]*', caseSensitive: false);

/// Everyday titles that "Dr." replaces. The dot is required, so initials such
/// as "MS Shah" are left alone.
final _civil = RegExp(r'^(?:mr|mrs|ms)\.\s*', caseSensitive: false);

/// Already titled: "Prof.", or "Dr." written in one of the app's languages.
final _titled = RegExp(
  r'^(?:prof|professor)\b'
  r'|^(?:डॉ|डा|डॉक्टर|ડૉ|ડો|ડૉક્ટર|ડોક્ટર|ডা|ডাঃ|ড|ডঃ|ডক্টর|ডাক্তার|ਡਾ|ਡਾਕਟਰ'
  r'|ଡା|ଡାଃ|ଡକ୍ଟର|டாக்டர்|டாக்|மரு|డా|డాక్టర్|ಡಾ|ಡಾಕ್ಟರ್|ഡോ|ഡോക്ടർ|ڈاکٹر)[.\s]',
  caseSensitive: false,
);

/// [name] with "Dr." in front, written once however the doctor typed it.
/// Empty names and email addresses are returned unchanged.
String doctorTitle(String name) {
  final typed = name.trim();
  if (typed.isEmpty || typed.contains('@') || _titled.hasMatch(typed)) {
    return typed;
  }
  final bare = typed.replaceFirst(_doctor, '').replaceFirst(_civil, '');
  return bare.isEmpty ? typed : 'Dr. $bare';
}

/// The first name for a greeting. A typed "Dr." stays with it, so nobody is
/// greeted as just "Dr.".
String greetingName(String name) {
  final typed = name.trim();
  final bare = typed.replaceFirst(_doctor, '');
  final first = (bare.isEmpty ? typed : bare).split(RegExp(r'\s+')).first;
  return bare.isEmpty || bare == typed ? first : 'Dr. $first';
}
