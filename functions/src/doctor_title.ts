/**
 * A doctor's name with "Dr." in front, written once however it was typed.
 * Same rules as `doctorTitle` in lib/core/text/doctor_title.dart.
 */
export function doctorTitle(name: string): string {
  const typed = name.trim();
  if (!typed || typed.includes("@") || TITLED.test(typed)) return typed;
  const bare = typed.replace(/^(?:dr|doctor)\b[.\s]*/i, "").replace(/^(?:mr|mrs|ms)\.\s*/i, "");
  return bare ? `Dr. ${bare}` : typed;
}

/** "Prof.", or "Dr." written in one of the app's languages. */
const TITLED = new RegExp(
  "^(?:prof|professor)\\b" +
  "|^(?:डॉ|डा|डॉक्टर|ડૉ|ડો|ડૉક્ટર|ડોક્ટર|ডা|ডাঃ|ড|ডঃ|ডক্টর|ডাক্তার|ਡਾ|ਡਾਕਟਰ" +
  "|ଡା|ଡାଃ|ଡକ୍ଟର|டாக்டர்|டாக்|மரு|డా|డాక్టర్|ಡಾ|ಡಾಕ್ಟರ್|ഡോ|ഡോക്ടർ|ڈاکٹر)[.\\s]", "i");
