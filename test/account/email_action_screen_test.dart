import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/features/account/presentation/email_action_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _Auth extends Fake implements ClinicAuth {
  _Auth(this.info, {this.checkError});
  final EmailActionInfo info;
  final Object? checkError;
  final calls = <String>[];
  @override
  Future<EmailActionInfo> checkActionCode(String code) async {
    calls.add('check:$code');
    if (checkError != null) throw checkError!;
    return info;
  }

  @override
  Future<void> applyActionCode(String code) async => calls.add('apply:$code');
  @override
  Future<void> confirmPasswordReset({
    required String code,
    required String newPassword,
  }) async => calls.add('reset:$code:$newPassword');
}

Widget _app(ClinicAuth auth, String code, {String mode = ''}) =>
    MaterialApp.router(
      routerConfig: GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) =>
                EmailActionScreen(code: code, mode: mode, auth: auth),
          ),
          GoRoute(path: '/login', builder: (_, _) => const Text('login page')),
          GoRoute(
            path: '/forgot',
            builder: (_, _) => const Text('forgot page'),
          ),
        ],
      ),
    );

void main() {
  testWidgets('expired links say so and offer a new one', (tester) async {
    final auth = _Auth(
      const EmailActionInfo(EmailActionKind.resetPassword, ''),
      checkError: const AuthException(code: 'expired-action-code'),
    );
    await tester.pumpWidget(_app(auth, 'old'));
    await tester.pumpAndSettle();
    expect(find.textContaining('expired'), findsWidgets);
    await tester.tap(find.byType(OutlinedButton));
    await tester.pumpAndSettle();
    expect(find.text('forgot page'), findsOneWidget);
  });

  testWidgets('reset needs a strong matching password, then confirms', (
    tester,
  ) async {
    final auth = _Auth(
      const EmailActionInfo(EmailActionKind.resetPassword, 'a@example.com'),
    );
    await tester.pumpWidget(_app(auth, 'code1'));
    await tester.pumpAndSettle();
    expect(find.text('a@example.com'), findsOneWidget);
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'short');
    await tester.enterText(fields.at(1), 'short');
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(auth.calls, ['check:code1']);
    await tester.enterText(fields.at(0), 'Asha#2026x');
    await tester.enterText(fields.at(1), 'Clinic2027');
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(auth.calls, ['check:code1']);
    await tester.enterText(fields.at(1), 'Asha#2026x');
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(auth.calls.last, 'reset:code1:Asha#2026x');
    expect(find.byIcon(Icons.verified_outlined), findsOneWidget);
  });

  testWidgets('verification links are applied once checked', (tester) async {
    final auth = _Auth(
      const EmailActionInfo(EmailActionKind.verifyEmail, 'a@example.com'),
    );
    await tester.pumpWidget(_app(auth, 'v1'));
    await tester.pumpAndSettle();
    expect(auth.calls, ['check:v1', 'apply:v1']);
    expect(find.text('Email verified successfully'), findsOneWidget);
    expect(find.byIcon(Icons.verified_outlined), findsOneWidget);
  });

  testWidgets('a verification link opened twice leads to sign-in', (
    tester,
  ) async {
    final auth = _Auth(
      const EmailActionInfo(EmailActionKind.other, ''),
      checkError: const AuthException(code: 'invalid-action-code'),
    );
    await tester.pumpWidget(_app(auth, 'v1', mode: 'verifyEmail'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already used'), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.text('login page'), findsOneWidget);
  });
}
