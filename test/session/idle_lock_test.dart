import 'dart:async';

import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/auth/unlock_verifier.dart';
import 'package:clinic_solution/ui/widgets/idle_lock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _User extends Fake implements User {
  @override
  String get uid => 'u1';
  @override
  String? get email => 'dr@example.com';
}

class _Auth extends Fake implements ClinicAuth {
  User? user = _User();
  bool offline = false;
  final changes = StreamController<User?>.broadcast();
  @override
  User? get currentUser => user;
  @override
  Stream<User?> authStateChanges() => changes.stream;
  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    if (offline) throw const AuthException(code: 'network-request-failed');
    if (password != 'right one') {
      throw const AuthException(code: 'wrong-password');
    }
    return UserCredential(user);
  }
}

void main() {
  late DateTime now;
  late _Auth auth;
  late int signOuts;
  final key = IdleLock.storageKey('u1');

  setUp(() {
    now = DateTime(2026, 12, 24, 10);
    auth = _Auth();
    signOuts = 0;
    UnlockVerifier.instance.forget();
    SharedPreferences.setMockInitialValues({});
  });

  Future<void> open(WidgetTester tester, {bool board = false}) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => IdleLock(
          auth: auth,
          enabled: true,
          now: () => now,
          onSignOut: () async => signOuts++,
          child: child!,
        ),
        home: Scaffold(
          body: Column(
            children: [
              const TextField(key: Key('note')),
              if (board) const IdleLockPause(child: Text('Token 12')),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Moves the clock, then lets the next check run.
  Future<void> pass(WidgetTester tester, Duration time) async {
    now = now.add(time);
    await tester.pump(IdleLock.checkEvery);
    await tester.pumpAndSettle();
  }

  final locked = find.text('Uvilo is locked');
  final warning = find.textContaining('will lock in less than a minute');
  final password = find.widgetWithText(TextField, 'Your password');

  Future<void> unlock(WidgetTester tester, String value) async {
    await tester.enterText(find.byType(TextField).last, value);
    // Hashing for the offline check runs outside the test clock.
    await tester.runAsync(() async {
      await tester.tap(find.text('Unlock'));
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('locks after 30 minutes and keeps a half-written note', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byKey(const Key('note')), 'Fever since');
    await pass(tester, const Duration(minutes: 28));
    expect(warning, findsNothing);
    await pass(tester, const Duration(minutes: 1, seconds: 10));
    expect(warning, findsOneWidget);
    expect(locked, findsNothing);
    await pass(tester, const Duration(minutes: 1));
    expect(locked, findsOneWidget);
    expect(find.text('Fever since'), findsNothing);

    await unlock(tester, 'wrong');
    expect(locked, findsOneWidget);
    await unlock(tester, 'right one');
    expect(locked, findsNothing);
    expect(find.text('Fever since'), findsOneWidget);
    expect(password, findsNothing);
  });

  testWidgets('a click during the warning keeps the app open', (tester) async {
    await open(tester);
    await pass(tester, const Duration(minutes: 29, seconds: 30));
    expect(warning, findsOneWidget);
    await tester.tapAt(const Offset(300, 300));
    await tester.pumpAndSettle();
    expect(warning, findsNothing);
    await pass(tester, const Duration(minutes: 20));
    expect(locked, findsNothing);
  });

  testWidgets('the first touch after sleep does not reset the clock', (
    tester,
  ) async {
    await open(tester);
    now = now.add(const Duration(hours: 3));
    await tester.tapAt(const Offset(300, 300));
    await tester.pumpAndSettle();
    expect(locked, findsOneWidget);
  });

  testWidgets('opening the app again after a long break is locked', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      key: now.subtract(const Duration(hours: 9)).millisecondsSinceEpoch,
    });
    await open(tester);
    expect(locked, findsOneWidget);
  });

  testWidgets('work in another tab keeps this one open', (tester) async {
    await open(tester);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setInt(
      key,
      now.add(const Duration(minutes: 25)).millisecondsSinceEpoch,
    );
    await pass(tester, const Duration(minutes: 31));
    expect(locked, findsNothing);
  });

  testWidgets('the waiting-room board is not locked', (tester) async {
    await open(tester, board: true);
    await pass(tester, const Duration(hours: 2));
    expect(locked, findsNothing);
    expect(find.text('Token 12'), findsOneWidget);
    await open(tester);
    expect(locked, findsOneWidget);
  });

  testWidgets('unlocks offline only for the person who just signed in', (
    tester,
  ) async {
    auth.offline = true;
    await open(tester);
    await pass(tester, const Duration(minutes: 31));
    await unlock(tester, 'right one');
    expect(find.text('Connect to the internet to unlock.'), findsOneWidget);
    await tester.runAsync(
      () => UnlockVerifier.instance.remember('u1', 'right one'),
    );
    await unlock(tester, 'wrong');
    expect(locked, findsOneWidget);
    await unlock(tester, 'right one');
    expect(locked, findsNothing);
  });

  testWidgets('signing out from the lock screen; signed-out pages stay open', (
    tester,
  ) async {
    await open(tester);
    await pass(tester, const Duration(minutes: 31));
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(signOuts, 1);
    auth.user = null;
    auth.changes.add(null);
    await tester.pumpAndSettle();
    expect(locked, findsNothing);
    await pass(tester, const Duration(hours: 2));
    expect(locked, findsNothing);
  });
}
