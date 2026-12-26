import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../../patients/presentation/patient_picker.dart';
import '../domain/india_vaccine_schedule.dart';

/// What the doctor decided: doses to record here, or vaccines to send the
/// patient elsewhere for. Nothing is saved by the dialog.
class VaccineScheduleChoice {
  const VaccineScheduleChoice.give(this.patient, this.records)
    : referred = const [];
  const VaccineScheduleChoice.refer(this.patient, this.referred)
    : records = const [];
  final PatientModel patient;
  final List<VaccinationRecord> records;
  final List<String> referred;
}

/// Lists India's vaccines by age for one patient. With no [patient], the
/// person first chooses one of [patients].
Future<VaccineScheduleChoice?> showVaccineSchedule(
  BuildContext context, {
  PatientModel? patient,
  Stream<List<PatientModel>>? patients,
  required List<VaccinationRecord> records,
  required bool canRefer,
  String vaccinator = '',
}) => showDialog<VaccineScheduleChoice>(
  context: context,
  builder: (_) => _VaccineScheduleDialog(
    patient: patient,
    patients: patients,
    records: records,
    canRefer: canRefer,
    vaccinator: vaccinator,
  ),
);

class _VaccineScheduleDialog extends StatefulWidget {
  const _VaccineScheduleDialog({
    required this.patient,
    required this.patients,
    required this.records,
    required this.canRefer,
    required this.vaccinator,
  });
  final PatientModel? patient;
  final Stream<List<PatientModel>>? patients;
  final List<VaccinationRecord> records;
  final bool canRefer;
  final String vaccinator;

  @override
  State<_VaccineScheduleDialog> createState() => _VaccineScheduleDialogState();
}

class _VaccineScheduleDialogState extends State<_VaccineScheduleDialog> {
  late PatientModel? _patient = widget.patient;
  late DateTime? _birth = widget.patient?.dateOfBirth;
  final _today = DateUtils.dateOnly(DateTime.now());
  late DateTime _given = _today;
  late final _vaccinator = TextEditingController(text: widget.vaccinator);
  final _batches = <ScheduledDose, TextEditingController>{};
  var _programme = VaccineProgramme.national;
  final _chosen = <ScheduledDose>{};
  bool _giving = false;

  @override
  void dispose() {
    _vaccinator.dispose();
    for (final batch in _batches.values) {
      batch.dispose();
    }
    super.dispose();
  }

  String _t(String key) => context.tr('vaccineSchedule', key);

  String _date(DateTime date) =>
      DateFormat.yMMMd(Localizations.localeOf(context).toString()).format(date);

  VaccinePlan get _plan => VaccinePlan(
    today: _today,
    birth: _birth,
    gender: _patient?.gender ?? '',
    records: widget.records.where((r) => r.patientId == _patient?.id),
  );

  /// Chosen doses in schedule order.
  List<ScheduledDose> get _picked =>
      _plan.doses(_programme).where(_chosen.contains).toList();

  @override
  Widget build(BuildContext context) {
    final patient = _patient;
    return AlertDialog(
      title: AppHeading(
        child: Text(
          patient == null || widget.patient == null
              ? _t('title')
              : '${_t('title')} · ${patient.fullName}',
        ),
      ),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          key: ValueKey(_giving),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _giving ? _giveFields() : _scheduleFields(patient),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => _giving
              ? setState(() => _giving = false)
              : Navigator.pop(context),
          child: Text(_giving ? _t('back') : context.tr('admin', 'cancel')),
        ),
        if (!_giving && widget.canRefer)
          OutlinedButton(
            onPressed: _chosen.isEmpty
                ? null
                : () => Navigator.pop(
                    context,
                    VaccineScheduleChoice.refer(patient!, [
                      for (final dose in _picked) dose.label,
                    ]),
                  ),
            child: Text(_t('refer')),
          ),
        FilledButton(
          onPressed: _chosen.isEmpty
              ? null
              : _giving
              ? _save
              : () => setState(() => _giving = true),
          child: Text(_giving ? context.tr('admin', 'save') : _t('give')),
        ),
      ],
    );
  }

  List<Widget> _scheduleFields(PatientModel? patient) {
    final plan = _plan;
    return [
      const SizedBox(height: AppSpacing.sm),
      if (widget.patient == null) ...[
        StreamBuilder<List<PatientModel>>(
          stream: widget.patients,
          builder: (context, snapshot) => PatientPickerField(
            patients: snapshot.data ?? const [],
            selectedId: patient?.id,
            enabled: snapshot.hasData,
            onSelected: (value) => setState(() {
              _patient = value;
              _birth = value.dateOfBirth;
              _programme = VaccineProgramme.national;
              _chosen.clear();
            }),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
      ],
      if (patient == null)
        Text(_t('pickPatient'))
      else ...[
        if (patient.dateOfBirth == null) ...[
          AppPickerField(
            label: _t('birthDate'),
            value: _birth == null ? null : _date(_birth!),
            icon: Icons.event_outlined,
            onTap: () async {
              final date = await showDatePicker(
                context: context,
                initialDate: _birth ?? _today,
                firstDate: DateTime(1900),
                lastDate: _today,
              );
              if (date != null) setState(() => _birth = date);
            },
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(_t('birthDateHint'), style: _muted),
          const SizedBox(height: AppSpacing.md),
        ],
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final programme in VaccineProgramme.values)
              if (plan.doses(programme).isNotEmpty)
                ChoiceChip(
                  label: Text(_t(programme.name)),
                  selected: _programme == programme,
                  onSelected: (_) => setState(() {
                    if (_programme != programme) _chosen.clear();
                    _programme = programme;
                  }),
                ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(_t('${_programme.name}About'), style: _muted),
        for (final status in VaccineStatus.values) ..._group(plan, status),
        const SizedBox(height: AppSpacing.md),
        Text(_t('source'), style: _muted),
      ],
    ];
  }

  TextStyle get _muted =>
      const TextStyle(color: AppColors.inkMuted, fontSize: AppFontSize.label);

  List<Widget> _group(VaccinePlan plan, VaccineStatus status) {
    final doses = [
      for (final dose in plan.doses(_programme))
        if (plan.statusOf(dose) == status) dose,
    ];
    if (doses.isEmpty) return const [];
    return [
      const SizedBox(height: AppSpacing.md),
      // Without a birth date the ages below say enough.
      if (status != VaccineStatus.unknown)
        AppHeading(
          child: Text(
            _t('status_${status.name}'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      for (final dose in doses)
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(dose.label),
          subtitle: Text(_details(plan, dose, status)),
          value: status == VaccineStatus.recorded || _chosen.contains(dose),
          onChanged: status == VaccineStatus.recorded
              ? null
              : (on) => setState(
                  () => on! ? _chosen.add(dose) : _chosen.remove(dose),
                ),
        ),
    ];
  }

  String _details(VaccinePlan plan, ScheduledDose dose, VaccineStatus status) {
    final age = dose.age;
    final due = plan.dueDate(dose);
    return [
      if (age != null)
        age.isBirth
            ? _t('birth')
            : _t('age_${age.unit.name}').replaceAll('{n}', '${age.value}'),
      if (due != null && status != VaccineStatus.recorded) _date(due),
      if (dose.note != null) _t(dose.note!),
    ].join(' · ');
  }

  List<Widget> _giveFields() => [
    const SizedBox(height: AppSpacing.sm),
    AppPickerField(
      label: context.tr('admin', 'givenOn'),
      value: _date(_given),
      icon: Icons.event_outlined,
      onTap: () async {
        final date = await showDatePicker(
          context: context,
          initialDate: _given,
          firstDate: _birth ?? DateTime(1900),
          lastDate: _today,
        );
        if (date != null) setState(() => _given = date);
      },
    ),
    const SizedBox(height: AppSpacing.md),
    TextField(
      controller: _vaccinator,
      decoration: InputDecoration(labelText: context.tr('admin', 'vaccinator')),
    ),
    for (final dose in _picked) ...[
      const SizedBox(height: AppSpacing.md),
      TextField(
        controller: _batches.putIfAbsent(dose, TextEditingController.new),
        decoration: InputDecoration(
          labelText: '${dose.label} · ${context.tr('admin', 'batchNumber')}',
          helperText: switch (_plan.nextDose(dose, _programme, _given)) {
            final next? => '${context.tr('admin', 'nextDose')}: ${_date(next)}',
            null => null,
          },
        ),
      ),
    ],
  ];

  void _save() {
    final patient = _patient!;
    final now = DateTime.now();
    Navigator.pop(
      context,
      VaccineScheduleChoice.give(patient, [
        for (final dose in _picked)
          VaccinationRecord(
            patientId: patient.id,
            patientName: patient.fullName,
            vaccine: dose.vaccine,
            doseNumber: dose.dose,
            batchNumber: _batches[dose]?.text ?? '',
            vaccinator: _vaccinator.text,
            administeredAt: DateUtils.isSameDay(_given, now) ? now : _given,
            nextDoseAt: _plan.nextDose(dose, _programme, _given),
          ),
      ]),
    );
  }
}
