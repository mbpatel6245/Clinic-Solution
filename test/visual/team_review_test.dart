import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/data/datasources/user_model.dart';
import 'package:clinic_solution/services/auth_services.dart';
import 'package:clinic_solution/services/firestore_services.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:clinic_solution/ui/views/home/team/team_roles_screen.dart';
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

final _now = Timestamp.fromDate(DateTime(2026, 10, 20));

class _Store extends FirebaseFireStore {
  _Store()
    : super(
        firestore: _Unused(),
        authService: AuthService(auth: _NoAuth()),
      );
  @override
  Stream<List<ClinicProfile>> streamClinics(List<String> clinicIds) =>
      Stream.value(const [
        ClinicProfile(
          id: 'default-clinic',
          name: 'Aarogya Clinic',
          code: 'cln-2048',
          address: '24, 12th Main Road, Indiranagar, Bengaluru',
        ),
        ClinicProfile(id: 'second', name: 'Aarogya Whitefield'),
      ]);
  @override
  Stream<List<UserModel>> streamUsers({bool allClinics = false}) =>
      Stream.value([
        UserModel(
          id: 'u1',
          name: 'Dr. Ananya Mehta',
          email: 'ananya@example.com',
          phone: '',
          role: 'doctor',
          clinicIds: const ['default-clinic'],
          clinicRoleLists: const {
            'default-clinic': ['doctor', 'clinic_admin'],
          },
          createdAt: _now,
        ),
        UserModel(
          id: 'u2',
          name: 'Priya Nair',
          email: 'priya@example.com',
          phone: '',
          role: 'receptionist',
          clinicIds: const ['default-clinic'],
          clinicRoleLists: const {
            'default-clinic': ['receptionist'],
          },
          createdAt: _now,
        ),
      ]);
  @override
  Stream<List<TeamInvitation>> streamTeamInvitations({
    bool allClinics = false,
  }) => Stream.value(const []);
}

void main() {
  testWidgets('28 clinics and team', (tester) async {
    if (!figmaReview) return;
    ClinicAuth.instance = _NoAuth();
    addTearDown(ClinicAuth.resetForTesting);
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '28-team-${width.toInt()}',
        MultiProvider(
          providers: [
            ChangeNotifierProvider<FirebaseFireStore>(create: (_) => _Store()),
            ChangeNotifierProvider<SessionController>(
              create: (_) =>
                  SessionController(auth: _NoAuth(), firestore: _Unused()),
            ),
          ],
          child: reviewApp(const Scaffold(body: TeamRolesScreen())),
        ),
        width: width,
        height: width > 500 ? 1500 : 3200,
      );
    }
  });
}
