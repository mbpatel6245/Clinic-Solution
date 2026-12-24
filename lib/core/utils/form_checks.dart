/// A phone number somebody can be reached on: 8 to 15 digits, with an optional
/// country code. The booking server applies the same rule.
bool isPhoneNumber(String value) => RegExp(
  r'^\+?[0-9]{8,15}$',
).hasMatch(value.replaceAll(RegExp(r'[\s().-]'), ''));

bool isEmailAddress(String value) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim());

final _clock = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

/// Two 24-hour times such as 09:00 and 18:00, the first before the second.
bool isOpeningHours(String opens, String closes) =>
    _clock.hasMatch(opens.trim()) &&
    _clock.hasMatch(closes.trim()) &&
    opens.trim().compareTo(closes.trim()) < 0;
