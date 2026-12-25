import 'dart:io';

import 'package:clinic_solution/features/public_site/data/public_clinic_repository.dart';
import 'package:clinic_solution/features/public_site/presentation/clinic_page_publisher.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

class _Pages implements PublicClinicRepository {
  @override
  Stream<PublicClinic?> forClinic(String clinicId) => Stream.value(
    const PublicClinic(
      id: 'c',
      code: 'aarogya',
      name: 'Aarogya Clinic',
      city: 'Bengaluru',
      acceptingBookings: true,
    ),
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('29 booking QR poster', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '29-qr-poster-${width.toInt()}',
        reviewApp(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ClinicPagePublisherSection(
                clinicId: 'c',
                repository: _Pages(),
                publisher: ClinicPagePublisher(
                  'c',
                  command: (_) async => const {},
                ),
              ),
            ),
          ),
        ),
        width: width,
        height: width > 500 ? 1000 : 2000,
      );
    }
  });

  testWidgets('29 printed poster', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    for (final (name, stores) in [
      ('today', const <String>[]),
      ('app-live', const ['Google Play', 'App Store']),
    ]) {
      late ({String title, String body}) invite;
      await tester.pumpWidget(
        reviewApp(
          Builder(
            builder: (context) {
              invite = posterAppInvite(context, stores: stores);
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.runAsync(() async {
        final bytes = await bookingPosterPdf(
          clinicName: 'Aarogya Clinic',
          url: publicClinicUrl('k7m3pq9x'),
          headline: 'Book your visit online',
          instruction: 'Scan with your phone camera',
          appTitle: invite.title,
          appBody: invite.body,
          poweredBy: 'Online booking by Uvilo · uvilo.in',
          language: 'en',
        );
        final file = File('build/figma-review/29-poster-$name.pdf');
        await file.create(recursive: true);
        await file.writeAsBytes(bytes);
      });
    }
  });
}
