import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/services/auth_services.dart';
import 'package:clinic_solution/services/firestore_services.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:clinic_solution/ui/views/home/new_prescription/tab_new_prescription.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'review_fixtures.dart';
import 'visual_harness.dart';

class _Unused implements ClinicStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoAuth implements ClinicAuth {
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('08 consultation workspace', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    final patient = reviewPatients().first;
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '08-consultation-${width.toInt()}',
        MultiProvider(
          providers: [
            ChangeNotifierProvider<FirebaseFireStore>(
              create: (_) => FirebaseFireStore(
                firestore: _Unused(),
                authService: AuthService(auth: _NoAuth()),
              ),
            ),
            ChangeNotifierProvider<SessionController>(
              create: (_) =>
                  SessionController(auth: _NoAuth(), firestore: _Unused()),
            ),
          ],
          child: reviewApp(
            Scaffold(
              body: TabNewPrescription(
                initialPatient: patient,
                history: reviewVisits(),
                practitionerName: 'Dr. Ananya Mehta',
                queueAppointmentId: 'ENC-261020-048',
              ),
            ),
          ),
        ),
        width: width,
        height: width > 500 ? 1700 : 3600,
      );
    }
  });
}
