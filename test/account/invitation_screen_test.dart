import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/platform/scoped_clinic_callable.dart';
import 'package:clinic_solution/features/account/presentation/invitation_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/accessibility.dart';

class _User extends Fake implements User {}

class _Auth extends Fake implements ClinicAuth {
  _Auth({this.fail = false});
  final bool fail;
  User? user;
  String? email;
  @override
  User? get currentUser => user;
  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    if (fail) throw const AuthException(code: 'wrong-password');
    this.email = email;
    user = _User();
    return UserCredential(user);
  }

  @override
  Future<void> signOut() async => user = null;
}

Map<String, dynamic> _invite({
  String status = 'pending',
  String response = '',
}) => {
  'invitations': [
    {
      'id': 'inv1',
      'clinicId': 'maruti',
      'clinicName': 'Maruti Clinic',
      'roles': ['doctor'],
      'status': status,
      'response': response,
    },
  ],
};

Widget _app(ClinicAuth auth, InvitationCall call) => MaterialApp.router(
  routerConfig: GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => InvitationScreen(auth: auth, call: call),
      ),
      GoRoute(path: '/home', builder: (_, _) => const Text('clinic page')),
      GoRoute(path: '/login', builder: (_, _) => const Text('login page')),
      GoRoute(path: '/forgot', builder: (_, _) => const Text('forgot page')),
    ],
  ),
);

void main() {
  testWidgets('signs in, lists the invite and accepts it', (tester) async {
    final auth = _Auth();
    final calls = <String>[];
    var status = 'pending';
    Future<Map<String, dynamic>> call(
      String clinic,
      Map<String, Object?> i,
    ) async {
      calls.add('$clinic:${i['action']}:${i['inviteId'] ?? ''}');
      if (i['action'] == 'accept') {
        status = 'approved';
        return {'status': 'approved'};
      }
      return _invite(status: status);
    }

    await tester.pumpWidget(_app(auth, call));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, ' dr@example.com ');
    await tester.enterText(find.byType(TextField).last, 'secret123');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(auth.email, 'dr@example.com');
    expect(find.text('Maruti Clinic'), findsOneWidget);
    expect(find.text('Waiting for your answer'), findsOneWidget);

    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(calls, [':list:', 'maruti:accept:inv1', ':list:']);
    expect(find.text('Accept'), findsNothing);
    expect(find.text('Decline'), findsNothing);
    await tester.tap(find.text('Open clinic'));
    await tester.pumpAndSettle();
    expect(find.text('clinic page'), findsOneWidget);
  });

  testWidgets('a full plan explains the wait and can be tried again', (
    tester,
  ) async {
    var response = '';
    await tester.pumpWidget(
      _app(_Auth()..user = _User(), (_, i) async {
        if (i['action'] == 'accept') {
          response = 'accepted';
          return {'status': 'waiting', 'reason': 'plan-limit'};
        }
        return _invite(response: response);
      }),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(find.textContaining('plan has no free place'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Open clinic'), findsNothing);
    await expectAccessible(tester);
  });

  testWidgets('an unconfirmed email is asked to confirm first', (tester) async {
    await tester.pumpWidget(
      _app(_Auth()..user = _User(), (_, i) async {
        if (i['action'] == 'accept') {
          throw const ClinicCallableFailure(
            'failed-precondition',
            details: {'reason': 'verify-email'},
          );
        }
        return _invite();
      }),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accept'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Confirm that this email is yours first'),
      findsOneWidget,
    );
    expect(find.text('Accept'), findsOneWidget);
  });

  testWidgets('a wrong password shows a sign-in error', (tester) async {
    await tester.pumpWidget(
      _app(_Auth(fail: true), (_, _) async => throw StateError('unused')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(
      find.text('Sign-in failed. Check your email and password.'),
      findsOneWidget,
    );
  });
}
