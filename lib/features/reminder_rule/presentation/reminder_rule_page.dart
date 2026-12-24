import 'package:flutter/material.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/platform/scoped_clinic_callable.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../../../ui/widgets/review_flow.dart';
import '../data/reminder_rule_repository.dart';

String reminderText(BuildContext context, String key) =>
    context.tr('reminderRule', key);

String _statusKey(String status) => switch (status) {
  'active' => 'statusActive',
  'paused' => 'statusPaused',
  _ => 'statusDraft',
};

/// Clinic settings card that opens the reminder rule (Figma 70).
class AppointmentRemindersCard extends StatefulWidget {
  const AppointmentRemindersCard({
    super.key,
    required this.clinicId,
    this.clinicName = '',
    this.repository,
  });
  final String clinicId, clinicName;
  final ReminderRuleRepository? repository;

  @override
  State<AppointmentRemindersCard> createState() =>
      _AppointmentRemindersCardState();
}

class _AppointmentRemindersCardState extends State<AppointmentRemindersCard> {
  late final ReminderRuleRepository _repo =
      widget.repository ?? ReminderRuleRepository(widget.clinicId);
  late final Stream<ReminderRule> _rule = _repo.rule();

  @override
  Widget build(BuildContext context) {
    String t(String key) => reminderText(context, key);
    return StreamBuilder<ReminderRule>(
      stream: _rule,
      builder: (context, snapshot) {
        final rule = snapshot.data ?? const ReminderRule();
        return AppSection(
          title: t('cardTitle'),
          trailing: AppStatusPill(
            t(_statusKey(rule.status)),
            tone: rule.active ? AppStatusTone.positive : AppStatusTone.neutral,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(t('cardBody'), style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  key: const ValueKey('open-reminder-rule'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ReminderRulePage(
                        repository: _repo,
                        clinicName: widget.clinicName,
                      ),
                    ),
                  ),
                  child: Text(t('reviewRule')),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Figma 70 "Reminder review and delivery status".
class ReminderRulePage extends StatefulWidget {
  const ReminderRulePage({
    super.key,
    required this.repository,
    this.clinicName = '',
  });
  final ReminderRuleRepository repository;
  final String clinicName;

  @override
  State<ReminderRulePage> createState() => _ReminderRulePageState();
}

class _ReminderRulePageState extends State<ReminderRulePage> {
  late final Stream<ReminderRule> _rule = widget.repository.rule();
  late final Stream<List<RuleReminder>> _recent = widget.repository.recent();
  ReminderRule? _draft;
  bool _saving = false;

  String t(String key) => reminderText(context, key);

  void _say(String message) => ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _run(Future<void> Function() action, String doneKey) async {
    setState(() => _saving = true);
    try {
      await action();
      if (!mounted) return;
      _say(t(doneKey));
      setState(() => _draft = null);
    } catch (e) {
      if (!mounted) return;
      final code = e is ClinicCallableFailure ? e.code : '';
      _say(
        t(switch (code) {
          'aborted' => 'errorStale',
          'failed-precondition' => 'errorChecks',
          'permission-denied' => 'errorNotAllowed',
          _ => 'errorGeneric',
        }),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Applies an edit to the latest local draft, so quick taps all count.
  void _edit(ReminderRule saved, ReminderRule Function(ReminderRule) change) =>
      setState(() {
        final base = (_draft != null && _draft!.version == saved.version)
            ? _draft!
            : saved;
        _draft = change(base);
      });

  ReminderRule _with(
    ReminderRule r, {
    int? hours,
    String? channel,
    Map<String, bool>? checklist,
    bool? pushToo,
  }) => ReminderRule(
    status: r.status,
    hoursBefore: hours ?? r.hoursBefore,
    channel: channel ?? r.channel,
    checklist: checklist ?? r.checklist,
    version: r.version,
    pushToo: pushToo ?? r.pushToo,
  );

  @override
  Widget build(BuildContext context) => StreamBuilder<ReminderRule>(
    stream: _rule,
    builder: (context, snapshot) {
      final saved = snapshot.data ?? const ReminderRule();
      // Keep local edits while the stored version is unchanged.
      final rule = (_draft != null && _draft!.version == saved.version)
          ? _draft!
          : saved;
      final allChecked = reminderChecks.every((k) => rule.checklist[k] == true);
      final clinic = widget.clinicName.isEmpty
          ? t('yourClinic')
          : widget.clinicName;
      final text = Theme.of(context).textTheme;
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(),
        body: ReviewFlowPage(
          eyebrow: t('eyebrow'),
          title: t('title'),
          subtitle: t('subtitle').replaceAll('{clinic}', clinic),
          bannerTitle: t(rule.active ? 'bannerActive' : 'bannerDraft'),
          bannerText: t(rule.active ? 'bannerActiveText' : 'bannerDraftText'),
          bannerTone: rule.active ? ReviewTone.positive : ReviewTone.info,
          mainTitle: t('ruleTitle'),
          main: [
            ReviewField(
              label: t('trigger'),
              child: Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final h in reminderHours)
                    ChoiceChip(
                      key: ValueKey('reminder-hours-$h'),
                      label: Text(t('hoursBefore').replaceAll('{hours}', '$h')),
                      selected: rule.hoursBefore == h,
                      onSelected: _saving
                          ? null
                          : (_) => _edit(saved, (r) => _with(r, hours: h)),
                    ),
                ],
              ),
            ),
            ReviewField(
              label: t('channel'),
              child: Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final c in reminderChannels)
                    ChoiceChip(
                      key: ValueKey('reminder-channel-$c'),
                      label: Text(t('channel_$c')),
                      selected: rule.channel == c,
                      onSelected: _saving
                          ? null
                          : (_) => _edit(saved, (r) => _with(r, channel: c)),
                    ),
                ],
              ),
            ),
            if (rule.channel == 'push')
              ReviewField(label: t('pushOnly'), value: t('pushOnlyText'))
            else
              Material(
                type: MaterialType.transparency,
                child: SwitchListTile(
                  key: const ValueKey('reminder-push-too'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('pushToo')),
                  subtitle: Text(t('pushTooText')),
                  value: rule.pushToo,
                  onChanged: _saving
                      ? null
                      : (v) => _edit(saved, (r) => _with(r, pushToo: v)),
                ),
              ),
            ReviewField(label: t('audience'), value: t('audienceText')),
            ReviewField(
              label: t('preview'),
              value: t('previewText').replaceAll('{clinic}', clinic),
            ),
            ReviewField(label: t('privacy'), value: t('privacyText')),
            ReviewField(
              label: t('beforeActivation'),
              child: Wrap(
                spacing: AppSpacing.sm,
                children: [
                  for (final k in reminderChecks)
                    MergeSemantics(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            key: ValueKey('reminder-check-$k'),
                            value: rule.checklist[k] == true,
                            onChanged: _saving
                                ? null
                                : (v) => _edit(
                                    saved,
                                    (r) => _with(
                                      r,
                                      checklist: {...r.checklist, k: v == true},
                                    ),
                                  ),
                          ),
                          Text(t('check_$k'), style: text.bodyMedium),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                FilledButton(
                  key: const ValueKey('reminder-activate'),
                  onPressed: _saving || !allChecked
                      ? null
                      : () => _run(
                          () => widget.repository.save(rule, activate: true),
                          'activated',
                        ),
                  child: Text(t(rule.active ? 'saveActive' : 'activate')),
                ),
                OutlinedButton(
                  key: const ValueKey('reminder-save'),
                  onPressed: _saving
                      ? null
                      : () => _run(
                          () => widget.repository.save(rule, activate: false),
                          'savedDraft',
                        ),
                  child: Text(t('saveDraft')),
                ),
                if (saved.active)
                  TextButton(
                    key: const ValueKey('reminder-pause'),
                    onPressed: _saving
                        ? null
                        : () => _run(
                            () => widget.repository.pause(saved),
                            'paused',
                          ),
                    child: Text(t('pause')),
                  ),
              ],
            ),
          ],
          sideTitle: t('exceptions'),
          side: [
            ReviewField(label: t('noConsent'), value: t('noConsentText')),
            ReviewField(
              label: t('noDestination'),
              value: t('noDestinationText'),
            ),
            ReviewField(
              label: t('providerFailure'),
              value: t('providerFailureText'),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: Text(t('back')),
              ),
            ),
          ],
          below: [_DeliveryStatus(stream: _recent)],
        ),
      );
    },
  );
}

class _DeliveryStatus extends StatelessWidget {
  const _DeliveryStatus({required this.stream});
  final Stream<List<RuleReminder>> stream;

  @override
  Widget build(BuildContext context) {
    String t(String key) => reminderText(context, key);
    final text = Theme.of(context).textTheme;
    return StreamBuilder<List<RuleReminder>>(
      stream: stream,
      builder: (context, snapshot) {
        final items = snapshot.data ?? const <RuleReminder>[];
        final counts = <String, int>{};
        for (final r in items) {
          counts[r.stage] = (counts[r.stage] ?? 0) + 1;
        }
        final problems = items
            .where(
              (r) =>
                  r.stage == 'failed' ||
                  (r.stage == 'not_sent' &&
                      r.skipReason != 'appointment_changed'),
            )
            .take(8)
            .toList();
        return ReviewCard(
          title: t('queueTitle'),
          children: [
            Text(t('queueText'), style: text.bodySmall),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final stage in const [
                  'scheduled',
                  'accepted',
                  'delivered',
                  'failed',
                  'not_sent',
                ])
                  AppStatusPill(
                    '${t('stage_$stage')}: ${counts[stage] ?? 0}',
                    key: ValueKey('reminder-stage-$stage'),
                    tone: switch (stage) {
                      'delivered' => AppStatusTone.positive,
                      'failed' => AppStatusTone.danger,
                      'not_sent' => AppStatusTone.warning,
                      _ => AppStatusTone.neutral,
                    },
                  ),
              ],
            ),
            if (problems.isNotEmpty) ...[
              Text(t('followUp'), style: text.titleSmall),
              for (final r in problems)
                Text(
                  '${r.patientName} · ${t(switch (r.skipReason) {
                    'consent_missing' => 'noConsent',
                    'destination_missing' => 'noDestination',
                    'opted_out' => 'optedOut',
                    'channel_off' => 'channelOff',
                    _ => r.stage == 'failed' ? 'providerFailure' : 'notSentOther',
                  })}',
                  style: text.bodySmall,
                ),
            ],
          ],
        );
      },
    );
  }
}
