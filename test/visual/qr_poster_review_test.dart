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
                defaultCode: 'aarogya',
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
}
