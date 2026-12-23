import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/design/app_theme.dart';
import '../../../../core/design/revamp_labels.dart';
import '../../../../data/datasources/clinical_models.dart';
import '../../../../features/patients/presentation/patient_picker.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../l10n/ui_text.dart';
import '../../../../services/firestore_services.dart';
import '../../../widgets/app_design.dart';
import '../revamp/patient_registry.dart';

/// First step of a new prescription: whose is it?
class PrescriptionPatientChooser extends StatefulWidget {
  const PrescriptionPatientChooser({
    super.key,
    required this.onSelected,
    this.templateName,
  });
  final ValueChanged<PatientModel> onSelected;

  /// Set when the doctor pressed "Use" on a template first.
  final String? templateName;

  @override
  State<PrescriptionPatientChooser> createState() =>
      _PrescriptionPatientChooserState();
}

class _PrescriptionPatientChooserState
    extends State<PrescriptionPatientChooser> {
  late final _patients = context.read<FirebaseFireStore>().streamPatients();

  Future<void> _add() async {
    final result = await showPatientRegistration(context);
    if (result != null && mounted) widget.onSelected(result.patient);
  }

  @override
  Widget build(BuildContext context) => AppPage(
    maxWidth: 760,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppPageHeading(
          title: AppLocalizations.of(context)!.newPrescription,
          introduction: widget.templateName?.isNotEmpty == true
              ? '${context.tr('picker', 'prescriptionHint')} ${context.tr('picker', 'templateReady')} ${widget.templateName}'
              : context.tr('picker', 'prescriptionHint'),
          actions: [
            OutlinedButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.person_add_alt_outlined),
              label: Text(context.tr('picker', 'addNew')),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSection(
          title: context.tr('picker', 'choosePatient'),
          child: StreamBuilder<List<PatientModel>>(
            stream: _patients,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(RevampLabels.of(context).text('loadError'));
              }
              if (!snapshot.hasData) return const LinearProgressIndicator();
              return PatientSearchList(
                patients: snapshot.data!,
                onSelected: widget.onSelected,
              );
            },
          ),
        ),
      ],
    ),
  );
}
