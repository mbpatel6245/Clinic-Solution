import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';

String _s(BuildContext context, String key) => context.tr('settings', key);

BoxDecoration _panel([Color color = AppColors.surface]) => BoxDecoration(
  color: color,
  borderRadius: BorderRadius.circular(AppRadius.lg),
  border: Border.all(color: AppColors.line),
);

/// A Figma settings card: title, optional trailing action, then content.
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.color = AppColors.surface,
  });
  final String title;
  final Widget child;
  final Widget? trailing;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: _panel(color),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: AppHeading(
                level: 2,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            ?trailing,
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        child,
      ],
    ),
  );
}

String clinicInitials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  return words.take(2).map((w) => w[0].toUpperCase()).join();
}

/// Figma 13 "Clinic profile".
class ClinicProfileCard extends StatelessWidget {
  const ClinicProfileCard({super.key, required this.clinic, this.actions});
  final ClinicProfile clinic;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String or(String v) => v.trim().isEmpty ? '—' : v;
    return SettingsCard(
      title: _s(context, 'clinicProfile'),
      trailing: actions,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: AppColors.soft,
                child: Text(
                  clinicInitials(clinic.name),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: AppColors.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppHeading(
                      level: 2,
                      child: Text(
                        clinic.name,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (clinic.code.isNotEmpty)
                      Text(
                        '${_s(context, 'clinicId')} ${clinic.code.toUpperCase()}',
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              AppStatusPill(
                clinic.active
                    ? _s(context, 'activeClinic')
                    : _s(context, 'inactiveClinic'),
                tone: clinic.active
                    ? AppStatusTone.positive
                    : AppStatusTone.neutral,
              ),
            ],
          ),
          const Divider(height: AppSpacing.xl),
          ResponsiveGrid(
            minimumItemWidth: 220,
            children: [
              AppDetail(
                label: _s(context, 'address'),
                value: or(clinic.address),
              ),
              AppDetail(label: _s(context, 'contact'), value: or(clinic.phone)),
              AppDetail(
                label: context.tr('payments', 'upiId'),
                value: or(clinic.upiId),
              ),
              AppDetail(label: _s(context, 'currency'), value: clinic.currency),
              AppDetail(label: _s(context, 'timezone'), value: clinic.timezone),
            ],
          ),
        ],
      ),
    );
  }
}

/// Figma 13 "Operating hours", from the clinic's working days and times.
class OperatingHoursCard extends StatelessWidget {
  const OperatingHoursCard({super.key, required this.clinic, this.onEdit});
  final ClinicProfile clinic;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    // 2024-01-01 was a Monday, so day d (1 = Monday) is January d.
    String day(int d) => DateFormat.EEEE(locale).format(DateTime(2024, 1, d));
    final hours = '${clinic.openingTime} – ${clinic.closingTime}';
    return SettingsCard(
      title: _s(context, 'operatingHours'),
      trailing: onEdit == null
          ? null
          : TextButton(
              onPressed: onEdit,
              child: Text(_s(context, 'editSchedule')),
            ),
      child: Column(
        children: [
          for (var d = 1; d <= 7; d++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      day(d),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  Text(
                    clinic.workingDays.contains(d)
                        ? hours
                        : _s(context, 'closed'),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// What each product role can do. Mirrors AppRole features and the
/// Firestore rules: admin rights are a separate capability.
const roleAccessRows = <(String, String, String, String)>[
  ('clinicalRecords', 'access', 'none', 'none'),
  ('consulting', 'author', 'none', 'none'),
  ('labReview', 'author', 'none', 'none'),
  ('registration', 'edit', 'edit', 'none'),
  ('scheduling', 'manage', 'manage', 'book'),
  ('billing', 'none', 'collect', 'pay'),
  ('releasedRecords', 'access', 'none', 'view'),
  ('messages', 'reply', 'logistics', 'send'),
  ('inviteStaff', 'none', 'none', 'none'),
  ('globalSettings', 'none', 'none', 'none'),
];

/// Figma 13 "Role access matrix".
class RoleAccessMatrix extends StatelessWidget {
  const RoleAccessMatrix({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final head = theme.textTheme.labelSmall?.copyWith(
      color: AppColors.inkMuted,
      letterSpacing: 0.4,
    );
    Widget pad(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 10,
      ),
      child: child,
    );
    Widget level(String key) => Align(
      alignment: Alignment.centerLeft,
      child: AppStatusPill(
        _s(context, 'level_$key'),
        tone: key == 'none' ? AppStatusTone.neutral : AppStatusTone.positive,
      ),
    );
    return SettingsCard(
      title: _s(context, 'roleAccess'),
      trailing: Text(
        _s(context, 'leastPrivilege'),
        style: theme.textTheme.labelMedium?.copyWith(color: AppColors.primary),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _s(context, 'roleAccessIntro'),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: box.maxWidth < 520 ? 520 : box.maxWidth,
                ),
                child: Table(
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
                  columnWidths: const {0: IntrinsicColumnWidth(flex: 2)},
                  border: const TableBorder(
                    horizontalInside: BorderSide(color: AppColors.softLine),
                  ),
                  children: [
                    TableRow(
                      decoration: const BoxDecoration(color: AppColors.canvas),
                      children: [
                        for (final k in const [
                          'capability',
                          'doctor',
                          'staff',
                          'patient',
                        ])
                          pad(Text(_s(context, k).toUpperCase(), style: head)),
                      ],
                    ),
                    for (final (cap, doctor, staff, patient) in roleAccessRows)
                      TableRow(
                        children: [
                          pad(
                            Text(
                              _s(context, 'cap_$cap'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                          pad(level(doctor)),
                          pad(level(staff)),
                          pad(level(patient)),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.canvas,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Text(
              _s(context, 'adminCapabilityNote'),
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Figma 13 side panel "Clinic overview".
class ClinicOverviewCard extends StatelessWidget {
  const ClinicOverviewCard({
    super.key,
    required this.clinic,
    required this.enabledModules,
  });
  final ClinicProfile clinic;
  final int enabledModules;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget stat(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: AppColors.inkMuted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    return SettingsCard(
      title: _s(context, 'clinicOverview'),
      color: AppColors.soft,
      trailing: const Icon(
        Icons.calendar_month_outlined,
        size: 18,
        color: AppColors.primary,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          stat(_s(context, 'activeModules'), '$enabledModules'),
          stat(
            _s(context, 'clinicId'),
            clinic.code.isEmpty ? '—' : clinic.code.toUpperCase(),
          ),
          stat(_s(context, 'workingDays'), '${clinic.workingDays.length} / 7'),
        ],
      ),
    );
  }
}

/// Figma 13 side panel "Security", showing the clinic's real sharing state.
class ClinicPrivacyCard extends StatelessWidget {
  const ClinicPrivacyCard({super.key, required this.clinic});
  final ClinicProfile clinic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget row(String label, bool on) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
          AppStatusPill(
            on ? _s(context, 'enabled') : _s(context, 'off'),
            tone: on ? AppStatusTone.positive : AppStatusTone.neutral,
          ),
        ],
      ),
    );
    return SettingsCard(
      title: _s(context, 'security'),
      child: Column(
        children: [
          row(
            _s(context, 'sharePrescriptions'),
            clinic.sharePrescriptionsWithPatients,
          ),
          row(
            _s(context, 'shareDocuments'),
            clinic.shareClinicalArtifactsWithPatients,
          ),
          row(_s(context, 'newFlows'), clinic.operationalV2),
        ],
      ),
    );
  }
}
