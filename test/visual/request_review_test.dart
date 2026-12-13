import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/features/patient_portal/data/patient_portal_repository.dart';
import 'package:clinic_solution/features/patient_portal/presentation/request_review_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

class _Unused implements ClinicStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('58 59 62 63 71 request reviews', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    final start = DateTime(2026, 11, 9, 10, 30);
    PortalRepositoryFake repo({bool taken = false}) =>
        PortalRepositoryFake(taken: taken);
    final reschedule = PortalRequest(
      id: 'q1',
      kind: 'reschedule',
      scope: 'logistics',
      status: 'pending',
      patientId: 'p1',
      patientName: 'Rajesh Kumar',
      originalStart: start,
      proposedStart: DateTime(2026, 11, 10, 10, 30),
      reason: 'Work meeting on Monday morning',
      createdAt: DateTime(2026, 10, 20, 9, 12),
    );
    final offered = PortalRequest(
      id: 'q1',
      kind: 'reschedule',
      scope: 'logistics',
      status: 'offered',
      patientId: 'p1',
      patientName: 'Rajesh Kumar',
      originalStart: start,
      proposedStart: DateTime(2026, 11, 10, 9, 0),
      offeredStart: DateTime(2026, 11, 10, 10, 30),
      reason: 'Work meeting on Monday morning',
      reviewNote:
          'Tuesday morning is full, 10:30 is the closest time with Dr. Mehta.',
    );
    final clinical = PortalRequest(
      id: 'k1',
      kind: 'correction',
      scope: 'clinical',
      status: 'pending',
      patientId: 'p1',
      patientName: 'Rajesh Kumar',
      field: 'clinical_record',
      proposedValue: 'Please clarify when my next lab tests are due.',
      createdAt: DateTime(2026, 10, 20, 9, 12),
    );
    final answered = PortalRequest(
      id: 'k1',
      kind: 'correction',
      scope: 'clinical',
      status: 'approved',
      patientId: 'p1',
      field: 'clinical_record',
      proposedValue: 'Please clarify when my next lab tests are due.',
      reviewNote:
          'The existing repeat order is due 05 January 2027. No new test is needed.',
      createdAt: DateTime(2026, 10, 20, 9, 12),
    );
    final pages = <String, Widget>{
      '58-reschedule-review': StaffRequestReviewPage(
        repository: repo(),
        request: reschedule,
      ),
      '59-offer': PatientRequestPage(repository: repo(), request: offered),
      '62-clinical-correction': StaffRequestReviewPage(
        repository: repo(),
        request: clinical,
      ),
      '63-request-outcome': PatientRequestPage(
        repository: repo(),
        request: answered,
      ),
    };
    for (final MapEntry(:key, :value) in pages.entries) {
      for (final width in [1512.0, 390.0]) {
        await captureScreen(
          tester,
          '$key-${width.toInt()}',
          reviewApp(value),
          width: width,
          height: width > 500 ? 1100 : 2000,
        );
      }
    }
    await captureScreen(
      tester,
      '71-offer-unavailable-1512',
      reviewApp(
        PatientRequestPage(repository: repo(taken: true), request: offered),
      ),
      width: 1512,
      height: 1100,
      beforeCapture: (tester) async {
        await tester.tap(find.byKey(const ValueKey('offer-reviewed')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Accept and confirm new time'));
      },
    );
  });
}

class PortalRepositoryFake extends PatientPortalRepository {
  PortalRepositoryFake({bool taken = false})
    : super(
        'c1',
        store: _Unused(),
        command: (_) async => taken
            ? throw const PortalFailure('already-exists')
            : const <String, dynamic>{},
      );
  @override
  String newOperationId() => 'op';
}
