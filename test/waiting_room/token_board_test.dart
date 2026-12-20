import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/waiting_room/domain/token_board.dart';
import 'package:clinic_solution/features/waiting_room/presentation/token_display_screen.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const clinic = ClinicProfile(id: 'c', name: 'Maruti Clinic');
// 10:00 IST on 18 Dec 2026.
final day = DateTime.utc(2026, 12, 18, 4, 30);

AppointmentModel visit(
  String id, {
  String status = 'confirmed',
  int? arrivedMinute,
  int? calledMinute,
  String doctor = '',
  String name = 'Asha Patel',
}) => AppointmentModel(
  id: id,
  patientName: name,
  phone: '9800000000',
  scheduledAt: day,
  status: status,
  practitionerId: doctor,
  practitionerName: doctor.isEmpty ? '' : 'Dr $doctor',
  arrivalAt: arrivedMinute == null
      ? null
      : day.add(Duration(minutes: arrivedMinute)),
  calledAt: calledMinute == null
      ? null
      : day.add(Duration(minutes: calledMinute)),
);

void main() {
  final now = DateTime(2026, 12, 18, 11);

  test('tokens follow check-in order and never renumber', () {
    final items = [
      visit('late', arrivedMinute: 30),
      visit('early', arrivedMinute: 5),
      visit('booked', status: 'booked'),
      visit('done', status: 'completed', arrivedMinute: 1),
    ];
    final tokens = TokenBoard.tokensFor(items, clinic, now);
    expect(tokens, {'done': 1, 'early': 2, 'late': 3});
    // A later check-in only adds a higher number.
    final more = TokenBoard.tokensFor(
      [...items, visit('new', arrivedMinute: 40)],
      clinic,
      now,
    );
    expect(more['late'], 3);
    expect(more['new'], 4);
  });

  test('now serving shows the latest call per doctor; waiting is in order', () {
    final board = TokenBoard.from(
      [
        visit('a', arrivedMinute: 1, calledMinute: 10, doctor: 'x'),
        visit('b', arrivedMinute: 2, calledMinute: 20, doctor: 'x'),
        visit('c', arrivedMinute: 3, calledMinute: 15, doctor: 'y'),
        visit('d', arrivedMinute: 5),
        visit('e', arrivedMinute: 4),
        visit('f', status: 'completed', arrivedMinute: 0, calledMinute: 30),
      ],
      clinic,
      now,
    );
    expect(board.nowServing.map((e) => e.appointment.id), ['b', 'c']);
    expect(board.waiting.map((e) => e.token), [5, 6]);
    expect(board.waiting.map((e) => e.appointment.id), ['e', 'd']);
  });

  test('the waiting room sees first name and last initial only', () {
    expect(waitingRoomName('Asha Kumari Patel'), 'Asha P.');
    expect(waitingRoomName('  Ravi '), 'Ravi');
    expect(waitingRoomName(''), '');
  });

  testWidgets('display hides names and phone numbers by default', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget app(bool names) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: TokenDisplayView(
        clinic: clinic,
        now: now,
        showNames: names,
        appointments: [
          visit('a', arrivedMinute: 1, calledMinute: 10, doctor: 'x'),
          visit('b', arrivedMinute: 2, name: 'Ravi Shah'),
        ],
        onToggleNames: () {},
      ),
    );
    await tester.pumpWidget(app(false));
    expect(find.text('Now serving'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.textContaining('Asha'), findsNothing);
    expect(find.textContaining('9800000000'), findsNothing);
    await tester.pumpWidget(app(true));
    expect(find.text('Asha P.'), findsOneWidget);
    expect(find.textContaining('Ravi S.'), findsOneWidget);
    expect(find.textContaining('9800000000'), findsNothing);
  });
}
