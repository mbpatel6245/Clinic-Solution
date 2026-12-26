import 'package:clinic_solution/core/store/rest/rest_codec.dart';
import 'package:clinic_solution/core/store/rest/rest_store.dart';
import 'package:clinic_solution/core/store/rest/rest_transport.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/features/patient_portal/data/patient_portal_repository.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/features/patient_portal/presentation/patient_portal_pages.dart';
import 'package:clinic_solution/features/patient_portal/presentation/portal_chat.dart';
import 'package:clinic_solution/features/patient_portal/presentation/patient_inbox_screen.dart';
import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../linux/fake_firestore_rest.dart';

void main() {
  late FakeFirestoreRest server;
  late RestClinicStore store;
  final commands = <Map<String, Object?>>[];

  setUp(() async {
    server = FakeFirestoreRest();
    commands.clear();
    store = RestClinicStore(
      transport: RestTransport(
        codec: RestCodec(projectId: 'demo-clinic'),
        idToken: ({force = false}) async => 'token',
        client: server.client,
      ),
      persistence: MemoryRestPersistence(),
      documentPollInterval: const Duration(seconds: 5),
      queryPollInterval: const Duration(seconds: 5),
    );
    addTearDown(store.dispose);
  });

  PatientPortalRepository repo([
    Future<Map<String, dynamic>> Function(Map<String, Object?>)? command,
  ]) => PatientPortalRepository(
    'c1',
    store: store,
    command:
        command ??
        (input) async {
          commands.add(input);
          return {'status': 'ok'};
        },
  );

  Future<void> seed(String path, Map<String, dynamic> data) async {
    final parts = path.split('/');
    var ref = store.collection(parts[0]).doc(parts[1]);
    for (var i = 2; i < parts.length; i += 2) {
      ref = ref.collection(parts[i]).doc(parts[i + 1]);
    }
    await ref.set(data);
    await store.waitForPendingWrites();
  }

  test('an open visit reads as missed or not seen once its day is over', () {
    final day = DateTime(2026, 12, 20, 11);
    String status(String stored, DateTime now, {DateTime? arrived}) =>
        patientVisitStatus(
          AppointmentModel(
            id: 'a',
            patientName: 'Asha',
            phone: '',
            scheduledAt: day,
            status: stored,
            arrivalAt: arrived,
          ),
          now,
        );
    final sameDay = DateTime(2026, 12, 20, 23, 59);
    final nextDay = DateTime(2026, 12, 21);
    expect(status('booked', sameDay), 'booked');
    expect(status('booked', nextDay), 'no_show');
    expect(status('confirmed', sameDay, arrived: day), 'confirmed');
    expect(status('confirmed', nextDay, arrived: day), 'not_seen');
    for (final closed in ['completed', 'cancelled', 'no_show']) {
      expect(status(closed, nextDay), closed);
    }
  });

  test('a time counts as taken only when the server says so', () async {
    final start = DateTime.utc(2026, 12, 20, 5, 30);
    expect(
      await repo((input) async {
        commands.add(input);
        return {'status': 'taken'};
      }).timeTaken(start),
      isTrue,
    );
    expect(commands.single['start'], '2026-12-20T05:30:00.000Z');
    expect(await repo((_) async => {'status': 'free'}).timeTaken(start), false);
    // Offline, or a server that does not know the question yet.
    expect(
      await repo((_) async => throw StateError('offline')).timeTaken(start),
      false,
    );
  });

  test(
    'messages come oldest first and reception reads logistics only',
    () async {
      const base = 'clinics/c1/patient_conversations/p1/messages';
      await seed('$base/a', {
        'text': 'When is my visit?',
        'topic': 'appointment',
        'sender_role': 'patient',
        'sent_at': Timestamp.fromDate(DateTime.utc(2026, 12, 1, 9)),
      });
      await seed('$base/b', {
        'text': 'Is the rash normal?',
        'topic': 'clinical',
        'sender_role': 'patient',
        'sent_at': Timestamp.fromDate(DateTime.utc(2026, 12, 1, 10)),
      });
      await seed('$base/c', {
        'text': 'Tomorrow at 10',
        'topic': 'appointment',
        'sender_role': 'staff',
        'sender_name': 'Front desk',
        'sent_at': Timestamp.fromDate(DateTime.utc(2026, 12, 1, 11)),
      });
      final all = await repo().messages('p1').first;
      expect(all.map((m) => m.id), ['a', 'b', 'c']);
      expect(all.first.fromPatient, isTrue);
      expect(all.last.fromPatient, isFalse);
      final logistics = await repo().messages('p1', logisticsOnly: true).first;
      expect(logistics.map((m) => m.id), ['a', 'c']);
    },
  );

  test('requests are scoped and newest first', () async {
    await seed('clinics/c1/patient_requests/r1', {
      'kind': 'cancel',
      'scope': 'logistics',
      'status': 'pending',
      'patient_id': 'p1',
      'created_at': Timestamp.fromDate(DateTime.utc(2026, 12, 1)),
    });
    await seed('clinics/c1/patient_requests/r2', {
      'kind': 'correction',
      'scope': 'clinical',
      'status': 'pending',
      'patient_id': 'p1',
      'field': 'clinical_record',
      'created_at': Timestamp.fromDate(DateTime.utc(2026, 12, 2)),
    });
    await seed('clinics/c1/patient_requests/r3', {
      'kind': 'cancel',
      'scope': 'logistics',
      'status': 'approved',
      'patient_id': 'p2',
      'created_at': Timestamp.fromDate(DateTime.utc(2026, 12, 3)),
    });
    expect((await repo().pendingRequests().first).map((r) => r.id), [
      'r2',
      'r1',
    ]);
    expect(
      (await repo().pendingRequests(logisticsOnly: true).first).map(
        (r) => r.id,
      ),
      ['r1'],
    );
    expect((await repo().requestsForPatient('p1').first).map((r) => r.id), [
      'r2',
      'r1',
    ]);
  });

  test('commands carry the clinic, kind and operation ID only', () async {
    final r = repo();
    await r.sendMessage(operationId: 'op1', topic: 'general', text: '  hi  ');
    await r.requestChange(
      operationId: 'op2',
      appointmentId: 'v1',
      cancel: false,
      reason: 'Work',
      start: DateTime.utc(2026, 12, 20, 5, 30),
    );
    await r.updateConsent(
      'op3',
      const PortalConsents(sms: true, shareRecords: true),
    );
    expect(commands[0], {
      'topic': 'general',
      'text': 'hi',
      'kind': 'sendMessage',
      'operationId': 'op1',
      'clinicId': 'c1',
    });
    expect(commands[1]['start'], '2026-12-20T05:30:00.000Z');
    expect(commands[1]['change'], 'reschedule');
    expect(commands[2]['consents'], {
      'sms': true,
      'whatsapp': false,
      'email': false,
      'share_records': true,
    });
  });

  test('reception is limited to logistics; clinicians are not', () {
    expect(portalLogisticsOnly({AppRole.receptionist}), isTrue);
    expect(
      portalLogisticsOnly({AppRole.receptionist, AppRole.doctor}),
      isFalse,
    );
    expect(portalLogisticsOnly({AppRole.clinicAdmin}), isFalse);
    expect(AppRole.patient.can(AppFeature.patientInbox), isFalse);
    expect(AppRole.pharmacyOperator.can(AppFeature.patientInbox), isFalse);
    expect(AppRole.receptionist.can(AppFeature.patientInbox), isTrue);
  });

  testWidgets('a failed send keeps the text and retries with the same ID', (
    tester,
  ) async {
    var fail = true;
    final r = _OfflineChatRepository(store, (input) async {
      if (input['kind'] != 'sendMessage') return {};
      commands.add(input);
      if (fail) {
        fail = false;
        throw const PortalFailure('unknown', uncertain: true);
      }
      return {'status': 'stored'};
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PortalChatView(repository: r, patientId: 'p1'),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Can I come at 5?');
    await tester.tap(find.byIcon(Icons.send_outlined));
    await tester.pump();
    await tester.pump();
    expect(find.text('Can I come at 5?'), findsOneWidget);
    expect(find.textContaining('could not be reached'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.send_outlined));
    await tester.pump();
    await tester.pump();
    expect(commands, hasLength(2));
    expect(commands[0]['operationId'], commands[1]['operationId']);
    expect(find.text('Can I come at 5?'), findsNothing);
  });
}

/// Keeps the widget test off the network-backed store.
class _OfflineChatRepository extends PatientPortalRepository {
  _OfflineChatRepository(ClinicStore store, PortalCommand command)
    : super('c1', store: store, command: command);
  @override
  Stream<List<PortalMessage>> messages(
    String patientId, {
    bool logisticsOnly = false,
  }) => Stream.value(const []);
}
