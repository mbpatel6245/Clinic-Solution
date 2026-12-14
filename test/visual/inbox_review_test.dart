import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/features/patient_portal/data/patient_portal_repository.dart';
import 'package:clinic_solution/features/patient_portal/presentation/patient_inbox_screen.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'visual_harness.dart';

class _Unused implements ClinicStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoAuth implements ClinicAuth {
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
  @override
  User? get currentUser => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Repo extends PatientPortalRepository {
  _Repo() : super('c1', store: _Unused(), command: (_) async => const {});

  @override
  Stream<List<PortalConversation>> conversations() => Stream.value([
    PortalConversation(
      patientId: 'p1',
      patientName: 'Rohan Iyer',
      lastMessageAt: DateTime(2026, 10, 20, 9, 42),
      unreadForStaff: 2,
      hasClinical: true,
      lastFromPatient: true,
    ),
    PortalConversation(
      patientId: 'p2',
      patientName: 'Meera Shah',
      lastMessageAt: DateTime(2026, 10, 19, 17, 5),
    ),
    PortalConversation(
      patientId: 'p3',
      patientName: 'Kabir Singh',
      lastMessageAt: DateTime(2026, 10, 18, 11, 20),
      lastFromPatient: true,
    ),
  ]);

  @override
  Stream<List<PortalMessage>> messages(
    String patientId, {
    bool logisticsOnly = false,
  }) => Stream.value([
    PortalMessage(
      id: 'm1',
      text: 'My fever is lower since yesterday but the cough is still there.',
      topic: 'clinical',
      fromPatient: true,
      senderName: 'Rohan Iyer',
      sentAt: DateTime(2026, 10, 20, 9, 40),
    ),
  ]);

  @override
  Future<void> markRead({String? patientId}) async {}

  @override
  Stream<List<PortalRequest>> pendingRequests({
    bool logisticsOnly = false,
    String? scope,
  }) => Stream.value(const []);
}

void main() {
  testWidgets('42 clinical inbox', (tester) async {
    if (!figmaReview) return;
    ClinicAuth.instance = _NoAuth();
    addTearDown(ClinicAuth.resetForTesting);
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '42-inbox-${width.toInt()}',
        ChangeNotifierProvider<SessionController>(
          create: (_) =>
              SessionController(auth: _NoAuth(), firestore: _Unused()),
          child: reviewApp(
            Scaffold(body: PatientInboxScreen(repository: _Repo())),
          ),
        ),
        width: width,
        height: 1100,
        beforeCapture: width > 500
            ? (tester) async {
                await tester.tap(find.text('Rohan Iyer').first);
                await tester.pump();
              }
            : null,
      );
    }
  });
}
