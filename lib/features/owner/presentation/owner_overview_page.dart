import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/design/app_theme.dart';
import '../../../ui/widgets/app_design.dart';
import '../../announcements/platform_announcement.dart';
import '../data/owner_dashboard_repository.dart';
import 'owner_console.dart';

/// The owner's first page: income and use at a glance, what needs a
/// decision today, and the notice shown to clinics.
class OwnerOverviewPage extends StatelessWidget {
  const OwnerOverviewPage({
    super.key,
    required this.console,
    required this.onOpen,
    this.announcement,
  });
  final OwnerConsole console;
  final ValueChanged<AppFeature> onOpen;

  /// Test seam for the published notice.
  final Stream<PlatformAnnouncement?>? announcement;

  @override
  Widget build(BuildContext context) => OwnerPage(
    console: console,
    title: ownerText(context, 'overviewTitle'),
    intro: ownerText(context, 'overviewIntro'),
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OwnerLoader<OwnerStats>(
          future: console.stats,
          onRetry: console.refresh,
          builder: _body,
        ),
        const SizedBox(height: AppSpacing.lg),
        _AnnouncementCard(console: console, stream: announcement),
      ],
    ),
  );

  Widget _body(BuildContext context, OwnerStats s) {
    String t(String key) => ownerText(context, key);
    final number = NumberFormat.decimalPattern();
    String n(String key) => number.format(s.total(key));
    final suspended = s.clinics.where((c) => !c.active).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppMetricGrid(
          minimumItemWidth: 200,
          children: [
            AppMetricCard(
              label: t('mrr'),
              value: ownerRupees(s.total('mrr_paise')),
              caption: t(
                'payingClinics',
              ).replaceAll('{n}', n('paying_clinics')),
            ),
            AppMetricCard(
              label: t('planPaid30d'),
              value: ownerRupees(s.total('plan_paid_30d_paise')),
              caption: t('planPaidHint'),
            ),
            AppMetricCard(
              label: t('activeClinics'),
              value: n('active_clinics'),
              caption: t('suspendedCount').replaceAll('{n}', '$suspended'),
            ),
            AppMetricCard(
              label: t('visits30d'),
              value: n('appointments_30d'),
              caption: t(
                'patientsStaff',
              ).replaceAll('{p}', n('patients')).replaceAll('{s}', n('staff')),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        AppSection(
          title: t('attention'),
          child: _Attention(stats: s, console: console, onOpen: onOpen),
        ),
      ],
    );
  }
}

class _Attention extends StatelessWidget {
  const _Attention({
    required this.stats,
    required this.console,
    required this.onOpen,
  });
  final OwnerStats stats;
  final OwnerConsole console;
  final ValueChanged<AppFeature> onOpen;

  @override
  Widget build(BuildContext context) {
    String t(String key) => ownerText(context, key);
    void clinic(String id) {
      console.openClinic(id);
      onOpen(AppFeature.ownerClinics);
    }

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final signups = stats.total('pending_signups').toInt();
    final deletions = stats.total('deletion_requests').toInt();
    final rows = <Widget>[
      if (signups > 0)
        _row(
          Icons.how_to_reg_outlined,
          t('needSignups').replaceAll('{n}', '$signups'),
          t('review'),
          () => onOpen(AppFeature.team),
        ),
      if (deletions > 0)
        _row(
          Icons.person_remove_outlined,
          t('needDeletions').replaceAll('{n}', '$deletions'),
          t('review'),
          () => onOpen(AppFeature.ownerAccounts),
        ),
      for (final c in stats.clinics.where((c) => c.active)) ...[
        if (c.paymentDue)
          _row(
            Icons.credit_card_off_outlined,
            t('needPayment').replaceAll('{name}', c.name),
            t('open'),
            () => clinic(c.id),
          ),
        if ((c.grantUntil ?? 0) > now && c.grantUntil! < now + 7 * 86400)
          _row(
            Icons.hourglass_bottom_outlined,
            t('needGrantEnd')
                .replaceAll('{name}', c.name)
                .replaceAll(
                  '{date}',
                  ownerDate(
                    DateTime.fromMillisecondsSinceEpoch(c.grantUntil! * 1000),
                  ),
                ),
            t('open'),
            () => clinic(c.id),
          ),
        if ((c.usage ?? 0) >= 0.8)
          _row(
            Icons.speed_outlined,
            t('needLimit')
                .replaceAll('{name}', c.name)
                .replaceAll('{used}', '${c.recordsThisMonth}')
                .replaceAll('{limit}', '${c.recordLimit}'),
            t('open'),
            () => clinic(c.id),
          ),
        if (c.appointments30d == 0 && c.upcoming == 0)
          _row(
            Icons.bedtime_outlined,
            t('needQuiet').replaceAll('{name}', c.name),
            t('open'),
            () => clinic(c.id),
          ),
      ],
    ];
    if (rows.isEmpty) return Text(t('attentionNone'));
    return Column(children: rows);
  }

  Widget _row(
    IconData icon,
    String text,
    String action,
    VoidCallback onPressed,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon),
    title: Text(text),
    trailing: TextButton(onPressed: onPressed, child: Text(action)),
  );
}

class _AnnouncementCard extends StatefulWidget {
  const _AnnouncementCard({required this.console, this.stream});
  final OwnerConsole console;
  final Stream<PlatformAnnouncement?>? stream;
  @override
  State<_AnnouncementCard> createState() => _AnnouncementCardState();
}

class _AnnouncementCardState extends State<_AnnouncementCard> {
  late final _stream = widget.stream ?? PlatformAnnouncement.watch();

  Future<void> _edit(PlatformAnnouncement? current) async {
    final input = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _AnnouncementDialog(current: current),
    );
    if (input == null || !mounted) return;
    await runOwnerAction(
      context,
      () => widget.console.repository.run('setAnnouncement', input),
    );
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => ownerText(context, key);
    return StreamBuilder<PlatformAnnouncement?>(
      stream: _stream,
      builder: (context, snap) {
        final current = snap.data;
        final live = current != null && current.isLive(DateTime.now());
        return AppSection(
          title: t('announceTitle'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(live ? current.message : t('announceNone')),
              if (live)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Text(
                    [
                      t(
                        current.includePatients
                            ? 'announceEveryone'
                            : 'announceStaff',
                      ),
                      if (current.until != null)
                        '${t('ends')} ${ownerDate(current.until)}',
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  FilledButton.tonal(
                    key: const Key('owner-announce'),
                    onPressed: () => _edit(live ? current : null),
                    child: Text(t(live ? 'announceEdit' : 'announceNew')),
                  ),
                  if (live)
                    TextButton(
                      onPressed: () => runOwnerAction(
                        context,
                        () => widget.console.repository.run(
                          'setAnnouncement',
                          const {'message': ''},
                        ),
                      ),
                      child: Text(t('announceRemove')),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AnnouncementDialog extends StatefulWidget {
  const _AnnouncementDialog({this.current});
  final PlatformAnnouncement? current;
  @override
  State<_AnnouncementDialog> createState() => _AnnouncementDialogState();
}

class _AnnouncementDialogState extends State<_AnnouncementDialog> {
  late final _message = TextEditingController(text: widget.current?.message);
  late bool _important = widget.current?.important ?? false;
  late bool _patients = widget.current?.includePatients ?? false;
  late DateTime? _until = widget.current?.until;

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => ownerText(context, key);
    return AlertDialog(
      title: Text(t('announceTitle')),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('owner-announce-text'),
                controller: _message,
                maxLength: 400,
                maxLines: 4,
                minLines: 2,
                decoration: InputDecoration(labelText: t('announceMessage')),
                onChanged: (_) => setState(() {}),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t('announceImportant')),
                value: _important,
                onChanged: (v) => setState(() => _important = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t('announcePatients')),
                value: _patients,
                onChanged: (v) => setState(() => _patients = v),
              ),
              OwnerEndDateField(
                value: _until,
                onChanged: (v) => setState(() => _until = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t('cancel')),
        ),
        FilledButton(
          key: const Key('owner-announce-save'),
          onPressed: _message.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, <String, Object?>{
                  'message': _message.text.trim(),
                  'important': _important,
                  'includePatients': _patients,
                  'until': ownerSeconds(_until),
                }),
          child: Text(t('publish')),
        ),
      ],
    );
  }
}

int? ownerSeconds(DateTime? value) =>
    value == null ? null : value.millisecondsSinceEpoch ~/ 1000;

/// An optional last day; the choice lasts until the end of that day.
class OwnerEndDateField extends StatelessWidget {
  const OwnerEndDateField({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.event_outlined),
    title: Text(ownerText(context, 'endDate')),
    subtitle: Text(
      value == null ? ownerText(context, 'noEndDate') : ownerDate(value),
    ),
    trailing: value == null
        ? null
        : IconButton(
            tooltip: ownerText(context, 'noEndDate'),
            icon: const Icon(Icons.close),
            onPressed: () => onChanged(null),
          ),
    onTap: () async {
      final now = DateTime.now();
      final day = await showDatePicker(
        context: context,
        initialDate: value ?? now.add(const Duration(days: 30)),
        firstDate: now,
        lastDate: DateTime(now.year + 10),
      );
      if (day != null) {
        onChanged(DateTime(day.year, day.month, day.day, 23, 59, 59));
      }
    },
  );
}
