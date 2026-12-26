import 'package:clinic_solution/features/public_site/data/public_clinic_repository.dart';
import 'package:clinic_solution/features/public_site/presentation/clinic_page_publisher.dart';
import 'package:clinic_solution/core/platform/app_store_links.dart';
import 'package:clinic_solution/core/platform/public_booking_client.dart';
import 'package:clinic_solution/core/platform/scoped_clinic_callable.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:clinic_solution/ui/views/home/appointment/tab_appointments.dart';
import 'package:flutter/material.dart';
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
    expect(publicClinicUrl('maruti-surat'), 'https://uvilo.in/c/maruti-surat');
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
    expect(
      PublicBookingClient.payload(
        visit,
        clinicId: 'c1',
        doctorId: 'd1',
      )['doctorId'],
      'd1',
    );
    // A doctor is never sent without its clinic.
    expect(
      PublicBookingClient.payload(
        visit,
        doctorId: 'd1',
      ).containsKey('doctorId'),
      isFalse,
    );
  });

  testWidgets('clinic booking offers its doctors, any doctor by default', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final clinic = PublicClinic.fromMap(page, 'c1');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => bookingFormForTesting(
                clinicId: clinic.id,
                doctors: clinic.doctors,
                submit: (_) async {},
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Preferred doctor'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('public-booking-doctor')),
        matching: find.text('Any available doctor'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('public-booking-doctor')));
    await tester.pumpAndSettle();
    expect(find.text('Dr. Mehta · Paediatrics'), findsWidgets);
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

  test('a new clinic is offered a random address, none when offline', () async {
    final online = ClinicPagePublisher(
      'c1',
      command: (input) async {
        expect(input, {'clinicId': 'c1', 'action': 'address'});
        return {'status': 'address', 'code': 'k7m3pq9x'};
      },
    );
    expect(await online.suggestCode(), 'k7m3pq9x');
    final offline = ClinicPagePublisher(
      'c1',
      command: (_) async => throw const ClinicCallableFailure('unavailable'),
    );
    expect(await offline.suggestCode(), isNull);
  });

  test('stores are named only once the app is listed there', () {
    expect(liveStoreNames(play: '', apple: ''), isEmpty);
    expect(liveStoreNames(play: 'https://p', apple: ''), ['Google Play']);
    expect(
      liveStoreNames(play: 'https://p', apple: 'https://a', appleApp: true),
      ['App Store'],
      reason: 'the iPhone app never names Google Play (App Review 2.3.10)',
    );
    expect(storeUrlFor(TargetPlatform.iOS, play: 'p', apple: 'a'), 'a');
    expect(storeUrlFor(TargetPlatform.android, play: 'p', apple: 'a'), 'p');
    expect(storeUrlFor(TargetPlatform.windows, play: 'p', apple: 'a'), '');
  });

  test('the poster PDF builds with a QR code', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final bytes = await bookingPosterPdf(
      clinicName: 'Maruti Clinic',
      url: publicClinicUrl('maruti-surat'),
      headline: 'Book your visit online',
      instruction: 'Scan with your phone camera',
      appTitle: 'Get the Uvilo app',
      appBody: 'Download it free: Google Play · App Store.',
      poweredBy: 'Online booking by Uvilo',
      language: 'en',
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
