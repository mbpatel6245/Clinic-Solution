import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/platform/tab_storage.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/features/public_site/data/public_clinic_repository.dart';
import 'package:clinic_solution/features/public_site/presentation/app_download_banner.dart';
import 'package:clinic_solution/features/public_site/presentation/public_clinic_screens.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/accessibility.dart';

class _NoAuth implements ClinicAuth {
  @override
  User? get currentUser => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Pages implements PublicClinicRepository {
  @override
  Stream<PublicClinic?> byCode(String code) => Stream.value(
    const PublicClinic(
      id: 'c1',
      code: 'k7m3pq9x',
      name: 'Aarogya Clinic',
      openingTime: '09:00',
      closingTime: '18:00',
      workingDays: [1, 2, 3, 4, 5, 6, 7],
      doctors: [PublicDoctor(id: 'd1', name: 'Dr Mehta')],
      acceptingBookings: true,
    ),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  AppointmentModel? sent;

  /// Opens the site as a browser does; calling it again is a page reload.
  Future<GoRouter> open(WidgetTester tester, String location) async {
    final router = GoRouter(
      navigatorKey: GlobalKey<NavigatorState>(),
      initialLocation: location,
      routes: [
        GoRoute(
          path: '/c/:code',
          builder: (_, _) =>
              PublicClinicScreen(code: 'k7m3pq9x', repository: _Pages()),
          routes: [
            GoRoute(
              path: 'book',
              builder: (_, _) => PublicBookingScreen(
                code: 'k7m3pq9x',
                repository: _Pages(),
                submit: (appointment) async => sent = appointment,
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  void useScreen(WidgetTester tester, Size size) {
    ClinicAuth.instance = _NoAuth();
    addTearDown(ClinicAuth.resetForTesting);
    sent = null;
    writeTabValue('booking-draft:c1', null);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  testWidgets('a stray tap, Escape, back and a reload keep what was typed', (
    tester,
  ) async {
    useScreen(tester, const Size(1300, 900));
    final router = await open(tester, '/c/k7m3pq9x');
    await tap(tester, find.text('Request an appointment'));
    expect(router.state.uri.path, '/c/k7m3pq9x/book');
    await tester.enterText(find.byType(TextFormField).first, 'Asha Patel');

    await tester.tapAt(const Offset(20, 500));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Asha Patel'), findsWidgets);

    router.pop(); // The back button.
    await tester.pumpAndSettle();
    expect(find.text('Asha Patel'), findsNothing);
    await tap(tester, find.text('Request an appointment'));
    expect(find.text('Asha Patel'), findsWidgets);

    await open(tester, '/c/k7m3pq9x/book');
    expect(find.text('Asha Patel'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancel asks before it clears the form', (tester) async {
    useScreen(tester, const Size(390, 844));
    final router = await open(tester, '/c/k7m3pq9x/book');
    await expectAccessible(tester);
    await tester.enterText(find.byType(TextFormField).first, 'Asha Patel');
    await tap(tester, find.byIcon(Icons.close));
    await tap(tester, find.text('Keep editing'));
    expect(find.text('Asha Patel'), findsWidgets);

    await tap(tester, find.byIcon(Icons.close));
    await tap(tester, find.text('Leave and clear'));
    expect(router.state.uri.path, '/c/k7m3pq9x');
    expect(readTabValue('booking-draft:c1'), isNull);
  });

  testWidgets('a sent booking leaves nothing behind', (tester) async {
    useScreen(tester, const Size(390, 844));
    final router = await open(tester, '/c/k7m3pq9x/book');
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Asha Patel');
    await tester.enterText(fields.at(1), '9800000000');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Confirm booking'));
    expect(sent?.patientName, 'Asha Patel');
    await tap(tester, find.text('Done'));
    expect(router.state.uri.path, '/c/k7m3pq9x');
    expect(readTabValue('booking-draft:c1'), isNull);
  });

  testWidgets('an old draft is not shown to the next person', (tester) async {
    useScreen(tester, const Size(390, 844));
    writeTabValue(
      'booking-draft:c1',
      '{"name":"Asha Patel","saved":"2020-01-01T10:00:00.000"}',
    );
    await open(tester, '/c/k7m3pq9x/book');
    expect(find.text('Asha Patel'), findsNothing);
    expect(readTabValue('booking-draft:c1'), isNull);
  });

  testWidgets('the app offer needs a store link and stays closed', (
    tester,
  ) async {
    useScreen(tester, const Size(390, 844));
    addTearDown(() => writeTabValue('app-banner-closed', null));
    Uri? opened;
    Future<void> show(String url) => tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: AppDownloadBanner(
            storeUrl: url,
            open: (uri) async {
              opened = uri;
              return true;
            },
          ),
        ),
      ),
    );
    await show('');
    await tester.pumpAndSettle();
    expect(find.text('Get the app'), findsNothing);

    await show('https://play.google.com/store/apps/details?id=x');
    await tester.pumpAndSettle();
    await expectAccessible(tester);
    await tap(tester, find.text('Get the app'));
    expect(opened?.host, 'play.google.com');
    await tap(tester, find.byIcon(Icons.close));
    expect(find.text('Get the app'), findsNothing);
    await show('https://play.google.com/store/apps/details?id=x');
    await tester.pumpAndSettle();
    expect(find.text('Get the app'), findsNothing);
  });
}
