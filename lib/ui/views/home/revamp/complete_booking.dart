import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/auth/app_role.dart';
import '../../../../data/datasources/clinical_models.dart';
import '../../../../data/datasources/enterprise_models.dart';
import '../../../../features/appointments/data/operational_repository.dart';
import '../../../../features/front_desk/presentation/complete_booking_dialog.dart';
import '../../../../l10n/ui_text.dart';
import '../../../../services/firestore_services.dart';
import '../../../../services/session_controller.dart';
import '../../../../shared/presentation/guarded_dialog_content.dart';
import 'patient_entry_dialog.dart';

/// Links an online request to a patient and a doctor, from the queue or the
/// calendar.
Future<void> completeBooking(
  BuildContext context,
  AppointmentModel appointment,
  ClinicProfile clinic,
) async {
  final service = context.read<FirebaseFireStore>();
  final session = context.read<SessionController>();
  final repository = FirebaseOperationalRepository(session.activeClinicId);
  try {
    final done = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => GuardedDialogContent(
        changes: session,
        isAuthorized: () => session.activeClinicId == repository.clinicId,
        message: context.tr('revamp', 'clinicChanged'),
        child: CompleteBookingDialog(
          appointment: appointment,
          clinic: clinic,
          repository: repository,
          patients: service.streamPatients(),
          onNewPatient: !session.can(AppFeature.patients)
              ? null
              : () async => (await showPatientEntry(
                  context,
                  prefill: PatientModel(
                    id: '',
                    firstName: appointment.patientName,
                    phone: appointment.phone,
                    email: appointment.email,
                  ),
                ))?.patient,
        ),
      ),
    );
    if (done == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('desk', 'completeDone'))),
      );
    }
  } finally {
    repository.close();
  }
}
