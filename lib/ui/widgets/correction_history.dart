import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/design/app_theme.dart';
import '../../data/datasources/record_correction.dart';
import '../../l10n/ui_text.dart';

/// Shows that a record was corrected, and opens what it said before.
class CorrectionHistoryButton extends StatelessWidget {
  const CorrectionHistoryButton({
    super.key,
    required this.corrections,
    required this.labels,
  });
  final List<RecordCorrection> corrections;

  /// The name on screen of each stored field.
  final Map<String, String> labels;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.history, size: 16),
    label: Text(context.tr('correct', 'corrected')),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('correct', 'history')),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in corrections.reversed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: _entry(context, item),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      ),
    ),
  );

  Widget _entry(BuildContext context, RecordCorrection item) {
    final locale = Localizations.localeOf(context).toString();
    String shown(Object? value) {
      final date = RecordCorrection.dateOf(value);
      if (date != null) return DateFormat.yMMMd(locale).format(date);
      final text = value is double && value == value.roundToDouble()
          ? '${value.round()}'
          : '${value ?? ''}';
      return text.isEmpty ? '—' : text;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          [
            DateFormat.yMMMd(locale).add_jm().format(item.at),
            if (item.by.isNotEmpty) item.by,
          ].join(' · '),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        Text('${context.tr('correct', 'reason')}: ${item.reason}'),
        for (final entry in item.before.entries)
          // Follows from the value; it says nothing to a person.
          if (entry.key != 'record_type')
            Text(
              '${labels[entry.key] ?? entry.key} · '
              '${context.tr('correct', 'was')}: ${shown(entry.value)}',
            ),
      ],
    );
  }
}
