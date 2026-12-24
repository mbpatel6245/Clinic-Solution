import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/features/account/presentation/account_security_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/accessibility.dart';

class _User extends Fake implements User {
  _User(this.log);
  final List<String> log;
  @override
  String? get email => 'dr@example.com';
  @override
  bool get emailVerified => false;
  @override
  Future<void> updatePassword(String newPassword) async =>
      log.add('update:$newPassword');
  @override
  Future<void> sendEmailVerification() async => log.add('verify');
}

class _Auth extends Fake implements ClinicAuth {
  final log = <String>[];
  late final User user = _User(log);
  @override
  User? get currentUser => user;
  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    log.add('signIn:$email:$password');
    if (password != 'Current1') {
      throw const AuthException(code: 'wrong-password');
    }
    return UserCredential(user);
  }
}

Widget _app(_Auth auth, {List<String>? calls}) => MaterialApp.router(
  routerConfig: GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => AccountSecurityScreen(
          auth: auth,
          call: (input) async {
            calls?.add('${input['action']}');
            return {'status': 'signedOut'};
          },
          onSignedOut: (context) async => context.go('/login'),
        ),
      ),
      GoRoute(path: '/login', builder: (_, _) => const Text('login page')),
    ],
  ),
);

Finder _field(String label) => find.widgetWithText(TextField, label);

void main() {
  testWidgets('password change checks strength and the current password', (
    tester,
  ) async {
    final auth = _Auth();
    await tester.pumpWidget(_app(auth));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    expect(find.text('Not verified yet'), findsOneWidget);

    await tester.enterText(_field('New password'), 'short');
    await tester.tap(find.text('Save password'));
    await tester.pumpAndSettle();
    expect(auth.log, isEmpty);

    await tester.enterText(_field('Current password'), 'Wrong1');
    await tester.enterText(_field('New password'), 'Better123');
    await tester.enterText(_field('Confirm new password'), 'Better123');
    await tester.tap(find.text('Save password'));
    await tester.pumpAndSettle();
    expect(find.text('The current password is not correct.'), findsOneWidget);
    expect(auth.log, ['signIn:dr@example.com:Wrong1']);

    await tester.enterText(_field('Current password'), 'Current1');
    await tester.tap(find.text('Save password'));
    await tester.pumpAndSettle();
    expect(auth.log.last, 'update:Better123');
    expect(find.text('Password changed'), findsOneWidget);
  });

  testWidgets('sign out everywhere confirms identity, then signs out', (
    tester,
  ) async {
    final auth = _Auth(), calls = <String>[];
    await tester.pumpWidget(_app(auth, calls: calls));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    await tester.ensureVisible(find.text('Sign out on all devices'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out on all devices'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Current1',
    );
    await tester.tap(find.text('Sign out everywhere'));
    await tester.pumpAndSettle();
    expect(auth.log, ['signIn:dr@example.com:Current1']);
    expect(calls, ['signOutEverywhere']);
    expect(find.text('login page'), findsOneWidget);
  });

  testWidgets('deletion is requested after the password, then signs out', (
    tester,
  ) async {
    final auth = _Auth(), calls = <String>[];
    await tester.pumpWidget(_app(auth, calls: calls));
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    final button = find.widgetWithText(OutlinedButton, 'Delete my account');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Current1',
    );
    await tester.tap(find.text('Request deletion'));
    await tester.pumpAndSettle();
    expect(calls, ['requestDeletion']);
    expect(find.text('Deletion requested'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('login page'), findsOneWidget);
  });
}
