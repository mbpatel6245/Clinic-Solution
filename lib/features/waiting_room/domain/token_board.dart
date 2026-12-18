import '../../../data/datasources/clinical_models.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../data/datasources/patient_intake.dart';

/// One patient on the waiting-room screen.
class TokenEntry {
  const TokenEntry({required this.token, required this.appointment});
  final int token;
  final AppointmentModel appointment;
  String get doctor => appointment.practitionerName;
}

/// What the waiting-room screen shows for one clinic day.
///
/// Token numbers follow check-in order: the first patient checked in today
/// is token 1. A token never changes once given, because arrival times are
/// written once by the server and later check-ins only add higher numbers.
/// Nothing new is stored to number tokens.
class TokenBoard {
  const TokenBoard({
    required this.tokens,
    required this.nowServing,
    required this.waiting,
  });

  /// Token number for every appointment checked in today, by appointment id.
  final Map<String, int> tokens;

  /// Most recently called patients still in the clinic, newest first. At most
  /// one per doctor, so each consulting room shows who it is seeing.
  final List<TokenEntry> nowServing;

  /// Checked-in patients not yet called, in token order.
  final List<TokenEntry> waiting;

  static Map<String, int> tokensFor(
    Iterable<AppointmentModel> items,
    ClinicProfile clinic,
    DateTime now,
  ) {
    final arrived =
        items
            .where(
              (a) =>
                  a.arrivalAt != null &&
                  ClinicSchedule.sameDay(clinic, a.scheduledAt, now),
            )
            .toList()
          ..sort((a, b) {
            final byTime = a.arrivalAt!.compareTo(b.arrivalAt!);
            return byTime != 0 ? byTime : a.id.compareTo(b.id);
          });
    return {for (final (i, a) in arrived.indexed) a.id: i + 1};
  }

  factory TokenBoard.from(
    Iterable<AppointmentModel> items,
    ClinicProfile clinic,
    DateTime now,
  ) {
    final list = items.toList();
    final tokens = tokensFor(list, clinic, now);
    TokenEntry entry(AppointmentModel a) =>
        TokenEntry(token: tokens[a.id]!, appointment: a);
    final present = list
        .where((a) => a.status == 'confirmed' && tokens.containsKey(a.id))
        .toList();
    final called = present.where((a) => a.calledAt != null).toList()
      ..sort((a, b) => b.calledAt!.compareTo(a.calledAt!));
    final seenDoctors = <String>{};
    final serving = <TokenEntry>[];
    for (final a in called) {
      // Unassigned visits each count as their own room.
      final room = a.practitionerId.isEmpty
          ? 'visit:${a.id}'
          : a.practitionerId;
      if (seenDoctors.add(room)) serving.add(entry(a));
    }
    final waiting = present.where((a) => a.calledAt == null).map(entry).toList()
      ..sort((a, b) => a.token.compareTo(b.token));
    return TokenBoard(tokens: tokens, nowServing: serving, waiting: waiting);
  }
}

/// A name the waiting room may see: first name and last initial only.
/// Phone numbers, patient ids and reasons never reach the screen.
String waitingRoomName(String fullName) {
  final parts = fullName
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '';
  if (parts.length == 1) return parts.first;
  final last = parts.last.characters.first.toUpperCase();
  return '${parts.first} $last.';
}

extension on String {
  Iterable<String> get characters => runes.map(String.fromCharCode);
}
