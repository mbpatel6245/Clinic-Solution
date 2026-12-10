import 'dart:convert';

import 'package:clinic_solution/core/platform/app_check_setup.dart';
import 'package:clinic_solution/core/platform/public_booking_client.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/services/local/secure_data_viewmodel.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

AppointmentModel _appointment() => AppointmentModel(
  id: '',
  patientId: '',
  patientName: ' Asha Patel ',
  phone: '+91 98765 43210',
  email: 'asha@example.com',
  notificationConsent: true,
  locale: 'gu',
  scheduledAt: DateTime.utc(2026, 12, 11, 5, 30),
  reason: 'Fever',
  notes: '',
  status: 'booked',
  createdBy: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('public booking client', () {
    test('sends only the allowed fields, with the App Check token', () async {
      late http.Request sent;
      final client = PublicBookingClient(
        projectId: 'demo-project',
        appCheckToken: () async => 'check-token',
        client: MockClient((request) async {
          sent = request;
          return http.Response(
            jsonEncode({
              'result': {'ok': true, 'appointmentId': 'abc'},
            }),
            200,
          );
        }),
      );
      expect(await client.submit(_appointment()), 'abc');
      expect(
        sent.url.toString(),
        'https://asia-south1-demo-project.cloudfunctions.net/submitPublicBooking',
      );
      expect(sent.headers['X-Firebase-AppCheck'], 'check-token');
      expect(sent.headers.containsKey('Authorization'), isFalse);
      final data = (jsonDecode(sent.body) as Map)['data'] as Map;
      expect(data.keys.toSet(), {
        'patientName',
        'phone',
        'email',
        'notificationConsent',
        'locale',
        'scheduledAt',
        'reason',
        'notes',
      });
      expect(data['patientName'], 'Asha Patel');
      expect(data['scheduledAt'], '2026-12-11T05:30:00.000Z');
    });

    test('omits the App Check header when no token is available', () async {
      late http.Request sent;
      final client = PublicBookingClient(
        projectId: 'demo-project',
        client: MockClient((request) async {
          sent = request;
          return http.Response('{"result":{"appointmentId":"x"}}', 200);
        }),
      );
      await client.submit(_appointment());
      expect(sent.headers.containsKey('X-Firebase-AppCheck'), isFalse);
    });

    test('surfaces the server message when a booking is throttled', () async {
      final client = PublicBookingClient(
        projectId: 'demo-project',
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'error': {
                'status': 'RESOURCE_EXHAUSTED',
                'message': 'Too many booking requests. Please try again later.',
              },
            }),
            429,
          ),
        ),
      );
      await expectLater(
        client.submit(_appointment()),
        throwsA(
          isA<PublicBookingFailure>()
              .having((e) => e.code, 'code', 'resource-exhausted')
              .having((e) => e.message, 'message', contains('Too many')),
        ),
      );
    });

    test('never reports success when the network fails', () async {
      final client = PublicBookingClient(
        projectId: 'demo-project',
        client: MockClient((_) async => throw http.ClientException('offline')),
      );
      await expectLater(
        client.submit(_appointment()),
        throwsA(isA<PublicBookingFailure>()),
      );
    });
  });

  group('device data', () {
    test('session hints are stored per account', () {
      expect(
        SessionController.scopedKey('SESSION_ROLE', 'user-a'),
        isNot(SessionController.scopedKey('SESSION_ROLE', 'user-b')),
      );
    });

    test(
      'profile is kept in memory and old plain-text copies are removed',
      () async {
        SharedPreferences.setMockInitialValues({
          for (final key in SecureDataViewModel.legacyKeys) key: 'old',
        });
        final model = SecureDataViewModel();
        await model.saveData('uid', 'a@example.com', 'Asha', 'photo', '+91');
        final prefs = await SharedPreferences.getInstance();
        for (final key in SecureDataViewModel.legacyKeys) {
          expect(prefs.containsKey(key), isFalse, reason: key);
        }
        expect(await model.getProfile(), ['a@example.com', 'Asha']);
        await model.clearData();
        expect(await model.getProfile(), ['', '']);
      },
    );
  });

  group('App Check platforms', () {
    test('web needs a site key; desktop without attestation stays off', () {
      expect(
        AppCheckSetup.supportedOn(
          web: true,
          platform: TargetPlatform.linux,
          siteKey: '',
        ),
        isFalse,
      );
      expect(
        AppCheckSetup.supportedOn(
          web: true,
          platform: TargetPlatform.linux,
          siteKey: 'key',
        ),
        isTrue,
      );
      for (final platform in [
        TargetPlatform.android,
        TargetPlatform.iOS,
        TargetPlatform.macOS,
      ]) {
        expect(
          AppCheckSetup.supportedOn(
            web: false,
            platform: platform,
            siteKey: '',
          ),
          isTrue,
        );
      }
      for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
        expect(
          AppCheckSetup.supportedOn(
            web: false,
            platform: platform,
            siteKey: '',
          ),
          isFalse,
        );
      }
    });
  });
}
