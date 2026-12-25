import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/patient_intake.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 25, 18);
  AppointmentModel visit(
    String id, {
    String status = 'confirmed',
    String doctor = '',
    DateTime? arrival,
  }) => AppointmentModel(
    id: id,
    patientId: 'p',
    patientName: 'Demo',
    phone: '',
    practitionerId: doctor,
    scheduledAt: now,
    arrivalAt: arrival,
    status: status,
  );
  final noon = DateTime(2026, 12, 25, 12);
  String? found(List<AppointmentModel> visits) =>
      arrivedVisitToday(visits, 'me', now: now)?.id;

  test('the waiting visit of this doctor or of nobody is found', () {
    expect(found([visit('a', arrival: noon)]), 'a');
    expect(
      found([
        visit('a', arrival: noon),
        visit('b', doctor: 'me', arrival: noon.add(const Duration(hours: 1))),
      ]),
      'b',
    );
  });

  test('other doctors, other days and closed visits are left alone', () {
    expect(
      found([
        visit('other', doctor: 'them', arrival: noon),
        visit('old', arrival: noon.subtract(const Duration(days: 1))),
        visit('done', status: 'completed', arrival: noon),
        visit('booked', status: 'booked'),
      ]),
      isNull,
    );
  });
}
