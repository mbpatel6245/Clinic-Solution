import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/patient_portal/data/patient_portal_repository.dart';
import 'package:clinic_solution/features/patient_portal/presentation/patient_portal_pages.dart';
import 'package:clinic_solution/features/payments/presentation/payment_widgets.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:clinic_solution/ui/widgets/app_design.dart';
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

class _Repo extends PatientPortalRepository {
  _Repo() : super('c1', store: _Unused(), command: (_) async => const {});
  @override
  Stream<PortalConversation?> conversation(String patientId) => Stream.value(
    PortalConversation(
      patientId: 'p1',
      patientName: 'Rajesh Kumar',
      lastMessageAt: DateTime(2026, 10, 20, 11, 10),
      unreadForPatient: 1,
    ),
  );
  @override
  Stream<List<PortalMessage>> messages(
    String patientId, {
    bool logisticsOnly = false,
  }) => Stream.value([
    PortalMessage(
      id: 'm1',
      text: 'Should I bring my home glucose readings to my follow-up?',
      topic: 'clinical',
      fromPatient: true,
      senderName: 'Rajesh Kumar',
      sentAt: DateTime(2026, 10, 20, 10, 40),
    ),
    PortalMessage(
      id: 'm2',
      text: 'Yes, please bring your home glucose readings to the visit.',
      topic: 'clinical',
      fromPatient: false,
      senderName: 'Dr. Ananya Mehta',
      sentAt: DateTime(2026, 10, 20, 11, 10),
    ),
  ]);
  @override
  Future<void> markRead({String? patientId}) async {}
  @override
  Stream<List<PortalRequest>> requestsForPatient(String patientId) =>
      Stream.value(const []);
}

void main() {
  testWidgets('23 messages and 18 billing', (tester) async {
    if (!figmaReview) return;
    ClinicAuth.instance = _NoAuth();
    addTearDown(ClinicAuth.resetForTesting);
    await loadReviewFonts(tester);
    Widget wrap(Widget child) => ChangeNotifierProvider<SessionController>(
      create: (_) => SessionController(auth: _NoAuth(), firestore: _Unused()),
      child: reviewApp(Scaffold(body: child)),
    );
    for (final width in [1512.0, 390.0]) {
      await captureScreen(
        tester,
        '23-messages-${width.toInt()}',
        wrap(
          PatientMessagesPage(
            repository: _Repo(),
            upcoming: Stream.value([
              AppointmentModel(
                id: 'a1',
                patientId: 'p1',
                patientName: 'Rajesh Kumar',
                phone: '',
                scheduledAt: DateTime.now().add(const Duration(days: 20)),
                reason: 'Diabetes follow-up',
                status: 'confirmed',
                practitionerName: 'Dr. Ananya Mehta',
              ),
            ]),
          ),
        ),
        width: width,
        height: width > 500 ? 1100 : 1900,
      );
      await captureScreen(
        tester,
        '18-billing-${width.toInt()}',
        wrap(
          AppPage(
            child: PortalInvoicesSection(
              clinicId: 'c1',
              patientId: 'p1',
              invoices: Stream.value([
                ClinicInvoice(
                  id: 'i1',
                  patientName: 'Rajesh Kumar',
                  issuedAt: DateTime(2026, 10, 12),
                  lines: const [
                    InvoiceLine(
                      type: 'doctor',
                      description: 'General physician consultation',
                      amount: 800,
                    ),
                    InvoiceLine(
                      type: 'other',
                      description: 'Care-plan review',
                      amount: 100,
                    ),
                  ],
                ),
                ClinicInvoice(
                  id: 'i2',
                  patientName: 'Rajesh Kumar',
                  issuedAt: DateTime(2026, 9, 14),
                  amountPaid: 800,
                  lines: const [
                    InvoiceLine(
                      type: 'doctor',
                      description: 'Visit',
                      amount: 800,
                    ),
                  ],
                ),
              ]),
            ),
          ),
        ),
        width: width,
        height: width > 500 ? 900 : 1500,
      );
      final now = DateTime.now();
      await captureScreen(
        tester,
        '21-appointments-${width.toInt()}',
        wrap(
          PatientAppointmentsPage(
            onBook: () {},
            onOpenMessages: () {},
            repository: _Repo(),
            visits: Stream.value([
              AppointmentModel(
                id: 'a1',
                patientName: 'Rajesh Kumar',
                phone: '',
                scheduledAt: DateTime(now.year + 1, 11, 9, 10, 30),
                reason: 'Diabetes follow-up',
                status: 'confirmed',
                practitionerName: 'Dr. Ananya Mehta',
                durationMinutes: 20,
              ),
              for (final (id, arrived) in [('m1', false), ('m2', true)])
                AppointmentModel(
                  id: id,
                  patientName: 'Rajesh Kumar',
                  phone: '',
                  scheduledAt: DateTime(now.year - 1, 11, arrived ? 3 : 9, 11),
                  reason: 'Blood pressure review',
                  status: arrived ? 'confirmed' : 'booked',
                  arrivalAt: arrived ? DateTime(now.year - 1, 11, 3, 11) : null,
                  practitionerName: 'Dr. Ananya Mehta',
                ),
              AppointmentModel(
                id: 'a0',
                patientName: 'Rajesh Kumar',
                phone: '',
                scheduledAt: DateTime(now.year - 1, 10, 12, 11),
                reason: 'Diabetes and hypertension follow-up',
                status: 'completed',
                practitionerName: 'Dr. Ananya Mehta',
              ),
            ]),
          ),
        ),
        width: width,
        height: width > 500 ? 1000 : 1900,
      );
    }
  });
}
