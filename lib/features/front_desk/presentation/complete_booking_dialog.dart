import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../data/datasources/patient_intake.dart';
import '../../../l10n/ui_text.dart';
import '../../appointments/presentation/operational_schedule.dart';
import '../../appointments/data/operational_repository.dart';
import '../../patients/presentation/patient_picker.dart';
import '../../../ui/widgets/app_design.dart';

/// Whether a booking still needs a registered patient or a doctor before the
/// patient can be checked in. Online requests arrive like this.
bool bookingIncomplete(AppointmentModel a) =>
    ['booked', 'pending'].contains(a.status) &&
    (a.patientId.isEmpty || a.practitionerId.isEmpty);

/// Reception links an online request to a patient record and a doctor.
class CompleteBookingDialog extends StatefulWidget {
  const CompleteBookingDialog({
    super.key,
    required this.appointment,
    required this.repository,
    required this.patients,
    this.clinic = const ClinicProfile(id: '', name: ''),
    this.onNewPatient,
  });
  final AppointmentModel appointment;
  final ClinicProfile clinic;
  final OperationalRepository repository;
  final Stream<List<PatientModel>> patients;

  /// Registers the person who booked; returns the new record.
  final Future<PatientModel?> Function()? onNewPatient;

  @override
  State<CompleteBookingDialog> createState() => _CompleteBookingDialogState();
}

class _CompleteBookingDialogState extends State<CompleteBookingDialog> {
  late final Future<List<Practitioner>> _doctors = widget.repository
      .practitioners();
  late String? _patient = widget.appointment.patientId.isEmpty
      ? null
      : widget.appointment.patientId;
  late String? _doctor = widget.appointment.practitionerId.isEmpty
      ? null
      : widget.appointment.practitionerId;
  late final DateTime _booked = ClinicSchedule.local(
    widget.clinic,
    widget.appointment.scheduledAt,
  );
  late TimeOfDay _time = TimeOfDay.fromDateTime(_booked);
  PatientModel? _added;
  bool _busy = false;
  String? _error;

  String _t(String key) => context.tr('desk', key);

  static String _digits(String phone) {
    final d = phone.replaceAll(RegExp(r'\D'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }

  Future<void> _save(String patient, String doctor) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.command({
        'kind': 'assign',
        'operationId': widget.repository.newOperationId(),
        'doctorId': doctor,
        'patientId': patient,
        'appointmentId': widget.appointment.id,
        'start': widget.appointment.scheduledAt.toUtc().toIso8601String(),
        if (_time != TimeOfDay.fromDateTime(_booked))
          'newStart': clinicInstant(
            widget.clinic.timezone,
            _booked,
            _time.hour * 60 + _time.minute,
          ).toIso8601String(),
      });
      if (mounted) Navigator.pop(context, true);
    } on OperationalFailure catch (e) {
      if (mounted) {
        setState(
          () => _error = switch (e.code.toLowerCase().replaceAll('_', '-')) {
            'already-exists' => 'completeTaken',
            'out-of-range' => 'completeAway',
            'invalid-argument' => 'completePast',
            _ => 'completeFailed',
          },
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'completeFailed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.appointment;
    final text = Theme.of(context).textTheme;
    return StreamBuilder<List<PatientModel>>(
      stream: widget.patients,
      builder: (context, patients) => FutureBuilder<List<Practitioner>>(
        future: _doctors,
        builder: (context, doctors) {
          final known = [
            ...patients.data ?? const <PatientModel>[],
            if (_added != null &&
                !(patients.data ?? const []).any((p) => p.id == _added!.id))
              _added!,
          ];
          final phone = _digits(a.phone);
          final same = phone.isEmpty
              ? const <PatientModel>[]
              : known.where((p) => _digits(p.phone) == phone).toList();
          final staff = doctors.data ?? const <Practitioner>[];
          final doctor =
              _doctor ?? (staff.length == 1 ? staff.single.id : null);
          return AlertDialog(
            title: Text(_t('completeTitle')),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${a.patientName} · ${a.phone}',
                      style: text.titleMedium,
                    ),
                    if (a.reason.isNotEmpty) Text(a.reason),
                    const SizedBox(height: AppSpacing.sm),
                    Text(_t('completeHint')),
                    const SizedBox(height: AppSpacing.md),
                    PatientPickerField(
                      key: const ValueKey('complete-patient'),
                      patients: known,
                      selectedId: _patient,
                      enabled:
                          !_busy && patients.hasData && a.patientId.isEmpty,
                      onSelected: (p) => setState(() => _patient = p.id),
                    ),
                    if (_patient == null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        _t(same.isEmpty ? 'completeNew' : 'completeSamePhone'),
                        style: text.bodySmall,
                      ),
                      for (final p in same)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(p.fullName),
                          subtitle: Text(patientSummary(context, p)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _busy
                              ? null
                              : () => setState(() => _patient = p.id),
                        ),
                      if (widget.onNewPatient != null)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            onPressed: _busy
                                ? null
                                : () async {
                                    final added = await widget.onNewPatient!();
                                    if (added != null && mounted) {
                                      setState(() {
                                        _added = added;
                                        _patient = added.id;
                                      });
                                    }
                                  },
                            icon: const Icon(Icons.person_add_alt_1_outlined),
                            label: Text(_t('completeRegister')),
                          ),
                        ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    if (doctors.hasError)
                      Text(_t('completeFailed'))
                    else if (!doctors.hasData)
                      const AppLoadingBar()
                    else
                      DropdownButtonFormField<String>(
                        key: ValueKey(('complete-doctor', doctor)),
                        initialValue: staff.any((d) => d.id == doctor)
                            ? doctor
                            : null,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: context.tr('portal', 'bookDoctor'),
                        ),
                        items: [
                          for (final d in staff)
                            DropdownMenuItem(value: d.id, child: Text(d.title)),
                        ],
                        onChanged: _busy
                            ? null
                            : (v) => setState(() {
                                _doctor = v;
                                _error = null;
                              }),
                      ),
                    const SizedBox(height: AppSpacing.md),
                    AppPickerField(
                      key: const ValueKey('complete-time'),
                      label: _t('completeTime'),
                      icon: Icons.schedule,
                      value:
                          '${DateFormat.yMMMEd(Localizations.localeOf(context).toString()).format(_booked)}, ${_time.format(context)}',
                      onTap: _busy
                          ? null
                          : () async {
                              final time = await showTimePicker(
                                context: context,
                                initialTime: _time,
                              );
                              if (time != null && mounted) {
                                setState(() {
                                  _time = time;
                                  _error = null;
                                });
                              }
                            },
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        _t(_error!),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context, false),
                child: Text(
                  MaterialLocalizations.of(context).cancelButtonLabel,
                ),
              ),
              FilledButton(
                key: const ValueKey('complete-save'),
                onPressed: _busy || _patient == null || doctor == null
                    ? null
                    : () => _save(_patient!, doctor),
                child: Text(_t('completeSave')),
              ),
            ],
          );
        },
      ),
    );
  }
}
