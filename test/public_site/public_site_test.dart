import 'package:clinic_solution/features/public_site/data/public_clinic_repository.dart';
import 'package:clinic_solution/features/public_site/presentation/clinic_page_publisher.dart';
import 'package:clinic_solution/core/platform/public_booking_client.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const page = {
    'code': 'maruti-surat',
    'name': 'Maruti Clinic',
    'city': 'Surat',
    'specialties': ['Paediatrics'],
    'working_days': [1, 2, 3],
    'accepting_bookings': true,
    'doctors': [
      {'id': 'd1', 'name': 'Dr Mehta', 'specialty': 'Paediatrics'},
    ],
    'search': 'maruti clinic surat paediatrics dr mehta paediatrics',
  };

  test('pages parse and search by clinic, city, doctor or specialty', () {
    final clinic = PublicClinic.fromMap(page, 'c1');
    expect(clinic.doctors.single.name, 'Dr Mehta');
    expect(clinic.acceptingBookings, isTrue);
    for (final q in ['', 'surat', 'Mehta', 'paed maruti']) {
      expect(clinic.matches(q), isTrue, reason: q);
    }
    expect(clinic.matches('cardiology'), isFalse);
  });

  test('QR links use hash routes on the public site', () {
    expect(publicClinicUrl('maruti-surat'), endsWith('/#/c/maruti-surat'));
  });

  test('bookings name the clinic only when one is chosen', () {
    final visit = AppointmentModel(
      patientName: ' Asha ',
      phone: '+919000000001',
      scheduledAt: DateTime.utc(2026, 12, 20, 5),
    );
    expect(PublicBookingClient.payload(visit).containsKey('clinicId'), isFalse);
    expect(
      PublicBookingClient.payload(visit, clinicId: 'c1')['clinicId'],
      'c1',
    );
  });

  test('publisher reports problems from a refused publish', () async {
    final publisher = ClinicPagePublisher(
      'c1',
      command: (input) async {
        expect(input['code'], 'maruti-surat');
        expect(input['specialties'], ['Paediatrics']);
        return {
          'status': 'preview',
          'problems': ['address', 'doctors'],
          'page': page,
        };
      },
    );
    final outcome = await publisher.run(
      'preview',
      code: ' Maruti-Surat ',
      specialties: ['Paediatrics'],
    );
    expect(outcome.problems, ['address', 'doctors']);
    expect(outcome.page?.name, 'Maruti Clinic');
    final unpublish = ClinicPagePublisher(
      'c1',
      command: (input) async {
        expect(input.keys, unorderedEquals(['clinicId', 'action']));
        return {'status': 'unpublished'};
      },
    );
    expect((await unpublish.run('unpublish')).status, 'unpublished');
  });

  test('the poster PDF builds with a QR code', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final bytes = await bookingPosterPdf(
      clinicName: 'Maruti Clinic',
      url: publicClinicUrl('maruti-surat'),
      headline: 'Book your visit online',
      instruction: 'Scan with your phone camera',
      language: 'en',
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
