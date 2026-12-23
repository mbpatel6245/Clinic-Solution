import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/design/revamp_labels.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../l10n/ui_text.dart';

/// The age as it was recorded ("42 years"), or the date of birth.
String patientAge(BuildContext context, PatientModel patient) {
  final birth = patient.dateOfBirth;
  if (birth != null) {
    return DateFormat.yMMMd(
      Localizations.localeOf(context).toString(),
    ).format(birth);
  }
  if (patient.age == null) return '';
  return '${patient.age} ${RevampLabels.of(context).text(patient.ageUnit)}';
}

/// What tells two people with the same name apart.
String patientSummary(BuildContext context, PatientModel patient) {
  final parts = [
    patient.phone,
    patientAge(context, patient),
  ].where((part) => part.isNotEmpty);
  return parts.isEmpty ? patient.id : parts.join(' · ');
}

/// Matches a typed name, phone number or patient ID.
bool patientMatches(PatientModel patient, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  final digits = q.replaceAll(RegExp(r'\D'), '');
  return patient.fullName.toLowerCase().contains(q) ||
      patient.id.toLowerCase().contains(q) ||
      (digits.length >= 3 &&
          patient.phone.replaceAll(RegExp(r'\D'), '').contains(digits));
}

/// A form field that shows the chosen patient and opens a searchable list.
class PatientPickerField extends StatelessWidget {
  const PatientPickerField({
    super.key,
    required this.patients,
    required this.selectedId,
    required this.onSelected,
    this.enabled = true,
    this.errorText,
  });
  final List<PatientModel> patients;
  final String? selectedId;
  final ValueChanged<PatientModel> onSelected;
  final bool enabled;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final selected = patients.where((p) => p.id == selectedId).firstOrNull;
    Future<void> choose() async {
      final patient = await showDialog<PatientModel>(
        context: context,
        builder: (_) => _PatientPickerDialog(patients: patients),
      );
      if (patient != null) onSelected(patient);
    }

    return Semantics(
      button: true,
      enabled: enabled,
      child: InkWell(
        onTap: enabled ? choose : null,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: InputDecorator(
          isEmpty: selected == null,
          decoration: InputDecoration(
            enabled: enabled,
            labelText: context.tr('picker', 'patient'),
            errorText: errorText,
            suffixIcon: const Icon(Icons.search),
          ),
          child: selected == null
              ? null
              : Text(
                  [
                    selected.fullName,
                    patientSummary(context, selected),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
        ),
      ),
    );
  }
}

class _PatientPickerDialog extends StatelessWidget {
  const _PatientPickerDialog({required this.patients});
  final List<PatientModel> patients;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('picker', 'choosePatient')),
    content: SizedBox(
      width: 460,
      height: 420,
      child: SingleChildScrollView(
        child: PatientSearchList(
          patients: patients,
          autofocus: true,
          onSelected: (patient) => Navigator.pop(context, patient),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('admin', 'cancel')),
      ),
    ],
  );
}

/// Search box and results. Long lists show the first matches only, with a line
/// that says so, because nobody scrolls through a thousand names.
class PatientSearchList extends StatefulWidget {
  const PatientSearchList({
    super.key,
    required this.patients,
    required this.onSelected,
    this.autofocus = false,
  });
  final List<PatientModel> patients;
  final ValueChanged<PatientModel> onSelected;
  final bool autofocus;

  static const shown = 30;

  @override
  State<PatientSearchList> createState() => _PatientSearchListState();
}

class _PatientSearchListState extends State<PatientSearchList> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final matches = widget.patients
        .where((p) => patientMatches(p, _query))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          autofocus: widget.autofocus,
          decoration: InputDecoration(
            labelText: context.tr('picker', 'search'),
            prefixIcon: const Icon(Icons.search),
          ),
          onChanged: (value) => setState(() => _query = value),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (matches.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Text(
              context.tr(
                'picker',
                widget.patients.isEmpty ? 'noPatients' : 'noMatch',
              ),
            ),
          ),
        for (final patient in matches.take(PatientSearchList.shown))
          Material(
            type: MaterialType.transparency,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(patient.fullName),
              subtitle: Text(patientSummary(context, patient)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => widget.onSelected(patient),
            ),
          ),
        if (matches.length > PatientSearchList.shown)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Text(
              context.tr('picker', 'moreMatches'),
              style: text.bodySmall,
            ),
          ),
      ],
    );
  }
}
