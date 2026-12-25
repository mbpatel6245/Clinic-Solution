import 'dart:async';

import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/data/datasources/merge_visits.dart';
import 'package:clinic_solution/features/appointments/data/operational_repository.dart';
import 'package:clinic_solution/features/front_desk/presentation/complete_booking_dialog.dart';
import 'package:clinic_solution/ui/views/home/appointment/tab_appointments.dart';
import 'package:clinic_solution/ui/views/home/new_prescription/prescription_history.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz;

AppointmentModel _visit(String id, DateTime at, {String clinic = 'c'}) =>
    AppointmentModel(
      id: id,
      clinicId: clinic,
      patientId: '',
      patientName: 'Asha',
      phone: '9811122233',
      scheduledAt: at,
      reason: '',
      notes: '',
      status: 'booked',
      createdBy: '',
    );

class _Repository implements OperationalRepository {
  _Repository({this.failure});
  final OperationalFailure? failure;
  final calls = <Map<String, Object?>>[];
  @override
  Future<List<Practitioner>> practitioners() async => const [
    Practitioner('d1', 'Dr Mehta'),
  ];
  @override
  Stream<List<AppointmentModel>> appointments({String? doctorId}) =>
      const Stream.empty();
  @override
  Future<void> command(Map<String, Object?> input) async {
    calls.add(input);
    if (failure != null) throw failure!;
  }

  @override
  String newOperationId() => 'op';
}

void main() {
  setUpAll(tz.initializeTimeZones);

  group('BookingHours', () {
    const hours = BookingHours(
      opens: '09:00',
      closes: '10:00',
      days: [1, 2, 3, 4, 5],
    );
    // Wednesday.
    final day = DateTime(2026, 12, 23);

    test('offers only times inside opening hours that have not passed', () {
      expect(hours.times(day, DateTime(2026, 12, 23, 9, 20)), const [
        TimeOfDay(hour: 9, minute: 30),
        TimeOfDay(hour: 9, minute: 45),
      ]);
      expect(hours.times(DateTime(2026, 12, 26), day), isEmpty);
    });

    test('moves on to the next working day once the clinic has closed', () {
      expect(
        hours.firstDay(DateTime(2026, 12, 25, 18)),
        DateTime(2026, 12, 28),
      );
    });

    test('unusable hours leave the form with a free choice', () {
      expect(
        const BookingHours(opens: '', closes: '10:00', days: [1]).usable,
        isFalse,
      );
    });
  });

  test('a visit booked by the clinic joins the patient own bookings', () async {
    final own = _visit('own', DateTime(2026, 12, 23));
    final later = _visit('later', DateTime(2026, 12, 24));
    final merged = await mergeVisits(
      Stream.value([own]),
      Stream.value([later, own]),
    ).firstWhere((v) => v.length > 1);
    expect(merged.map((v) => v.id), ['later', 'own']);
  });

  test('own bookings survive when the clinic list cannot be read', () async {
    expect(
      await mergeVisits(
        Stream.value([_visit('own', DateTime(2026))]),
        Stream.error(StateError('denied')),
      ).first,
      hasLength(1),
    );
  });

  test('history keeps to one patient, newest first', () {
    PrescriptionModel rx(String id, String patient, int day) =>
        PrescriptionModel(
          id: id,
          patient: PatientModel(id: patient, firstName: 'P'),
          visitDate: DateTime(2026, 1, day),
        );
    expect(
      visitsOf('a', [
        rx('1', 'a', 1),
        rx('2', 'b', 2),
        rx('3', 'a', 3),
      ]).map((v) => v.id),
      ['3', '1'],
    );
    expect(visitsOf('', [rx('1', '', 1)]), isEmpty);
  });

  Future<void> open(WidgetTester tester, _Repository repository) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CompleteBookingDialog(
            appointment: _visit('v', DateTime.utc(2026, 12, 24, 5)),
            clinic: const ClinicProfile(id: 'c', name: 'Clinic'),
            repository: repository,
            patients: Stream.value(const [
              PatientModel(
                id: 'p1',
                firstName: 'Asha Rao',
                phone: '+919811122233',
              ),
            ]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('reception links an online request to a record and a doctor', (
    tester,
  ) async {
    final repository = _Repository();
    await open(tester, repository);
    final save = find.byKey(const ValueKey('complete-save'));
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    // The record with the same phone number is offered straight away.
    await tester.tap(find.text('Asha Rao'));
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repository.calls.single, {
      'kind': 'assign',
      'operationId': 'op',
      'doctorId': 'd1',
      'patientId': 'p1',
      'appointmentId': 'v',
      'start': '2026-12-24T05:00:00.000Z',
    });
  });

  testWidgets('a busy doctor is explained, not hidden', (tester) async {
    await open(
      tester,
      _Repository(failure: const OperationalFailure('ALREADY_EXISTS')),
    );
    await tester.tap(find.text('Asha Rao'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('complete-save')));
    await tester.pumpAndSettle();
    expect(find.textContaining('already has a visit'), findsOneWidget);
    // Picking another time answers the message, so it goes away.
    await tester.tap(find.byKey(const ValueKey('complete-time')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already has a visit'), findsNothing);
  });
}
