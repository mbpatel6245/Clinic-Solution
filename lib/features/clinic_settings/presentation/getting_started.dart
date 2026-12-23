import 'package:flutter/material.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';

/// One thing a new clinic does before its first patient.
class StartStep {
  const StartStep({required this.key, required this.done, this.onOpen});

  /// Catalog key in "start": the label, and "`<key>Hint`" for the explanation.
  final String key;
  final bool done;
  final VoidCallback? onOpen;
}

/// Shown on a new clinic's first page instead of leaving people with zeros.
/// It disappears by itself once every step is done.
class GettingStartedCard extends StatelessWidget {
  const GettingStartedCard({super.key, required this.steps});
  final List<StartStep> steps;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final next = steps.where((s) => !s.done).firstOrNull;
    if (next == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      child: AppSection(
        title: context.tr('start', 'title'),
        tone: AppPanelTone.highlight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.tr('start', 'intro'), style: text.bodyMedium),
            const SizedBox(height: AppSpacing.sm),
            for (final step in steps)
              Material(
                type: MaterialType.transparency,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    step.done
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    color: step.done ? AppColors.primary : AppColors.inkMuted,
                  ),
                  title: Text(context.tr('start', step.key)),
                  subtitle: Text(
                    step.done
                        ? context.tr('start', 'done')
                        : context.tr('start', '${step.key}Hint'),
                  ),
                  trailing: step.done || step.onOpen == null
                      ? null
                      : step == next
                      ? FilledButton(
                          onPressed: step.onOpen,
                          child: Text(context.tr('start', 'open')),
                        )
                      : OutlinedButton(
                          onPressed: step.onOpen,
                          child: Text(context.tr('start', 'open')),
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
