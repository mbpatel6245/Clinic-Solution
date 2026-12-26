import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../domain/prescription_suggestions.dart';
import 'quick_pick.dart';

class MedicineControllers {
  MedicineControllers();

  factory MedicineControllers.fromModel(MedicineLine medicine) =>
      MedicineControllers()..write(medicine);

  final name = TextEditingController();
  final dosage = TextEditingController();
  final frequency = TextEditingController();
  final duration = TextEditingController();
  final instructions = TextEditingController();

  /// What choosing a medicine filled in, so it never stays behind when the
  /// doctor changes to another medicine.
  MedicineLine _filled = const MedicineLine();

  void write(MedicineLine medicine) {
    name.text = medicine.name;
    dosage.text = medicine.dosage;
    frequency.text = medicine.frequency;
    duration.text = medicine.duration;
    instructions.text = medicine.instructions;
  }

  /// Fills the details of a chosen medicine, keeping what the doctor typed.
  void fill(MedicineLine details) {
    void set(TextEditingController field, String before, String value) {
      if (field.text.isEmpty || field.text == before) field.text = value;
    }

    set(dosage, _filled.dosage, details.dosage);
    set(frequency, _filled.frequency, details.frequency);
    set(duration, _filled.duration, details.duration);
    set(instructions, _filled.instructions, details.instructions);
    _filled = details;
  }

  void clearFilled() => fill(const MedicineLine());

  MedicineLine toModel() => MedicineLine(
    name: name.text,
    dosage: dosage.text,
    frequency: frequency.text,
    duration: duration.text,
    instructions: instructions.text,
  );

  void dispose() {
    name.dispose();
    dosage.dispose();
    frequency.dispose();
    duration.dispose();
    instructions.dispose();
  }
}

/// One medicine to choose, with how it was last given when that is known.
class _Choice {
  const _Choice(this.name, {this.details = const MedicineLine(), this.stock});
  final String name;
  final MedicineLine details;
  final InventoryItem? stock;
}

String _how(MedicineLine m) => [
  m.dosage,
  m.frequency,
  m.duration,
].where((v) => v.trim().isNotEmpty).join(' · ');

/// The medicines of a prescription or template. [onChanged] must rebuild the
/// parent, which owns [lines].
class MedicineLines extends StatelessWidget {
  const MedicineLines({
    super.key,
    required this.lines,
    required this.onChanged,
    this.suggestions = const [],
    this.stock = const [],
    this.fillDoses = true,
    this.lastPrescription,
  });

  final List<MedicineControllers> lines;
  final VoidCallback onChanged;
  final List<UsedMedicine> suggestions;
  final List<InventoryItem> stock;

  /// False for children: [suggestions] hold doses given to adults.
  final bool fillDoses;

  /// This patient's own last prescription, to repeat.
  final PrescriptionModel? lastPrescription;

  MedicineLine _details(MedicineLine line) =>
      fillDoses ? line : const MedicineLine();

  List<_Choice> get _choices {
    final available = {
      for (final item in stock)
        if (item.remainingQuantity > 0) suggestionKey(item.name): item,
    };
    final seen = <String>{};
    return [
      for (final used in suggestions)
        if (seen.add(suggestionKey(used.line.name)))
          _Choice(
            used.line.name,
            details: _details(used.line),
            stock: available[suggestionKey(used.line.name)],
          ),
      for (final item in available.values)
        if (seen.add(suggestionKey(item.name))) _Choice(item.name, stock: item),
      for (final name in commonMedicines)
        if (seen.add(suggestionKey(name))) _Choice(name),
    ];
  }

  void _add(Iterable<MedicineLine> medicines) {
    final present = {for (final l in lines) suggestionKey(l.name.text)};
    for (final medicine in medicines) {
      if (medicine.isEmpty || !present.add(suggestionKey(medicine.name))) {
        continue;
      }
      final empty = lines.where((l) => l.toModel().isEmpty).firstOrNull;
      if (empty == null) {
        lines.add(MedicineControllers.fromModel(medicine));
      } else {
        empty.name.text = medicine.name;
        empty.fill(medicine);
      }
    }
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final choices = _choices;
    final last = lastPrescription;
    final lastDate = last?.visitDate ?? last?.createdAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (last != null) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: () => _add(last.medicines),
              icon: const Icon(Icons.replay),
              label: Text(
                context
                    .tr('consult', 'repeatMedicines')
                    .replaceAll(
                      '{date}',
                      lastDate == null
                          ? '—'
                          : DateFormat.yMMMd(
                              Localizations.localeOf(context).toString(),
                            ).format(lastDate),
                    ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        if (suggestions.isNotEmpty) ...[
          Text(
            context.tr('consult', 'oftenPrescribed'),
            style: const TextStyle(
              color: AppColors.inkMuted,
              fontSize: AppFontSize.caption,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ListenableBuilder(
            listenable: Listenable.merge([for (final l in lines) l.name]),
            builder: (context, _) {
              final present = {
                for (final l in lines) suggestionKey(l.name.text),
              };
              return Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final used
                      in suggestions
                          .where(
                            (u) =>
                                !present.contains(suggestionKey(u.line.name)),
                          )
                          .take(6))
                    ActionChip(
                      avatar: const Icon(Icons.add),
                      label: Text(used.line.name),
                      tooltip: fillDoses ? _how(used.line) : null,
                      onPressed: () => _add([
                        fillDoses
                            ? used.line
                            : MedicineLine(name: used.line.name),
                      ]),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        for (final (index, line) in lines.indexed)
          Padding(
            key: ObjectKey(line),
            padding: const EdgeInsets.only(bottom: 12),
            child: _MedicineRow(
              controllers: line,
              index: index,
              choices: choices,
              onRemove: lines.length < 2
                  ? null
                  : () {
                      lines.removeAt(index);
                      onChanged();
                      // The fields still use the controllers in this frame.
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => line.dispose(),
                      );
                    },
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: () {
              lines.add(MedicineControllers());
              onChanged();
            },
            icon: const Icon(Icons.add),
            label: Text(strings.addMedicine),
          ),
        ),
      ],
    );
  }
}

class _MedicineRow extends StatelessWidget {
  const _MedicineRow({
    required this.controllers,
    required this.index,
    required this.choices,
    required this.onRemove,
  });

  final MedicineControllers controllers;
  final int index;
  final List<_Choice> choices;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    Widget pick(
      TextEditingController controller,
      String label,
      List<String> options,
    ) => PickOrTypeField<String>(
      controller: controller,
      label: label,
      options: options,
      textOf: (v) => v,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                CircleAvatar(radius: 14, child: Text('${index + 1}')),
                const Spacer(),
                if (onRemove != null)
                  IconButton(
                    tooltip: strings.delete,
                    onPressed: onRemove,
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            ResponsiveGrid(
              minimumItemWidth: 260,
              spacing: 12,
              children: [
                PickOrTypeField<_Choice>(
                  controller: controllers.name,
                  label: strings.medicine,
                  helperText: context.tr('consult', 'pickHint'),
                  options: choices,
                  textOf: (c) => c.name,
                  detailOf: (c) => [
                    if (_how(c.details).isNotEmpty) _how(c.details),
                    if (c.stock case final item?)
                      '${item.remainingQuantity} ${item.unit} '
                          '${context.tr('consult', 'inStock')}',
                  ].join(' · '),
                  onPicked: (c) => controllers.fill(c.details),
                  onTyped: (_) => controllers.clearFilled(),
                ),
                pick(controllers.dosage, strings.dosage, commonDosages),
                pick(
                  controllers.frequency,
                  strings.frequency,
                  commonFrequencies,
                ),
                pick(controllers.duration, strings.duration, commonDurations),
                pick(
                  controllers.instructions,
                  strings.instructions,
                  commonInstructions,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Usual gaps to the next visit, counted from [from].
class FollowUpChoices extends StatelessWidget {
  const FollowUpChoices({
    super.key,
    required this.from,
    required this.selected,
    required this.onSelected,
  });
  final DateTime from;
  final DateTime? selected;
  final ValueChanged<DateTime> onSelected;

  DateTime _months(int count) {
    final lastDay = DateTime(from.year, from.month + count + 1, 0).day;
    return DateTime(
      from.year,
      from.month + count,
      from.day > lastDay ? lastDay : from.day,
    );
  }

  DateTime _days(int count) =>
      DateTime(from.year, from.month, from.day + count);

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Wrap(
      spacing: AppSpacing.sm,
      children: [
        for (final (key, date) in [
          ('threeDays', _days(3)),
          ('fiveDays', _days(5)),
          ('oneWeek', _days(7)),
          ('twoWeeks', _days(14)),
          ('oneMonth', _months(1)),
          ('threeMonths', _months(3)),
        ])
          ChoiceChip(
            label: Text(context.tr('consult', key)),
            tooltip:
                '${context.tr('consult', 'followUpIn')} '
                '${context.tr('consult', key)}',
            selected: selected != null && DateUtils.isSameDay(selected, date),
            onSelected: (_) => onSelected(date),
          ),
      ],
    ),
  );
}
