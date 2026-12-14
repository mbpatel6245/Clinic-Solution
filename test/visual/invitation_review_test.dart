import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/features/account/presentation/invitation_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

class _User extends Fake implements User {}

class _Auth extends Fake implements ClinicAuth {
  _Auth(this.user);
  final User? user;
  @override
  User? get currentUser => user;
}

Future<Map<String, dynamic>> _call(String _, Map<String, Object?> _) async => {
  'invitations': [
    {
      'id': 'inv1',
      'clinicId': 'c',
      'clinicName': 'Aarogya Clinic',
      'roles': ['receptionist'],
      'status': 'pending',
      'response': '',
    },
  ],
};

void main() {
  testWidgets('32 accept clinic invitation', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final (signedIn, suffix) in [(false, 'sign-in'), (true, 'review')]) {
      for (final width in [1512.0, 390.0]) {
        await captureScreen(
          tester,
          '32-invitation-$suffix-${width.toInt()}',
          reviewApp(
            InvitationScreen(
              auth: _Auth(signedIn ? _User() : null),
              call: _call,
            ),
          ),
          width: width,
          height: width > 500 ? 900 : 1500,
        );
      }
    }
  });
}
