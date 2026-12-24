import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/design/app_theme.dart';
import '../../../core/utils/form_checks.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../l10n/ui_text.dart';
import '../../../services/firestore_services.dart';
import '../../../ui/widgets/app_design.dart';
import '../../../ui/widgets/clock_field.dart';
import '../../../core/design/clinic_brand.dart';
import 'clinic_settings_panels.dart';

/// True while a clinic still lacks the details patients and staff need.
bool clinicSetupIncomplete(ClinicProfile clinic) =>
    clinic.address.trim().isEmpty || clinic.phone.trim().isEmpty;

/// One person to invite when the clinic launches.
class OnboardingInvite {
  OnboardingInvite({
    this.name = '',
    this.email = '',
    this.role = AppRole.doctor,
  });
  String name;
  String email;
  AppRole role;
}

typedef SaveClinic = Future<void> Function(ClinicProfile clinic);
typedef InviteMember =
    Future<void> Function(String name, String email, AppRole role);

/// Roles a new clinic usually invites first.
const onboardingRoles = [
  AppRole.doctor,
  AppRole.receptionist,
  AppRole.vaccinator,
  AppRole.accountant,
];

/// Figma 03 / 33 / 34 / 35: set up a clinic in four steps. Nothing is
/// saved or sent until "Launch clinic" on the review step.
class ClinicOnboardingScreen extends StatefulWidget {
  const ClinicOnboardingScreen({
    super.key,
    required this.clinic,
    required this.onSave,
    required this.onInvite,
    this.initialStep = 0,
  });
  final ClinicProfile clinic;
  final SaveClinic onSave;
  final InviteMember onInvite;
  final int initialStep;

  @override
  State<ClinicOnboardingScreen> createState() => _ClinicOnboardingState();
}

class _ClinicOnboardingState extends State<ClinicOnboardingScreen> {
  late int _step = widget.initialStep;
  late final _name = TextEditingController(text: widget.clinic.name);
  late final _code = TextEditingController(text: widget.clinic.code);
  late final _address = TextEditingController(text: widget.clinic.address);
  late final _phone = TextEditingController(text: widget.clinic.phone);
  late final _open = TextEditingController(text: widget.clinic.openingTime);
  late final _close = TextEditingController(text: widget.clinic.closingTime);
  late final Set<int> _days = {...widget.clinic.workingDays};
  final List<OnboardingInvite> _invites = [OnboardingInvite()];
  bool _confirmed = false;
  bool _busy = false;
  String _error = '';

  String _t(String key) => context.tr('onboard', key);

  @override
  void dispose() {
    for (final c in [_name, _code, _address, _phone, _open, _close]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The label key of the first problem in [step], or '' when it is fine.
  String _problem(int step) {
    switch (step) {
      case 0:
        if (_name.text.trim().isEmpty ||
            _address.text.trim().isEmpty ||
            _phone.text.trim().isEmpty) {
          return 'requiredMissing';
        }
        if (!isPhoneNumber(_phone.text)) return 'badPhone';
        if (!_confirmed) return 'confirmAuthority';
      case 1:
        if (_days.isEmpty) return 'pickADay';
        if (!isOpeningHours(_open.text, _close.text)) return 'badHours';
      case 2:
        for (final i in _invites) {
          final e = i.email.trim();
          final n = i.name.trim();
          if (n.isNotEmpty && e.isEmpty) return 'inviteNeedsEmail';
          if (e.isNotEmpty && !isEmailAddress(e)) return 'badEmail';
          if (e.isNotEmpty && n.isEmpty) return 'inviteNeedsName';
        }
    }
    return '';
  }

  void _next() {
    final problem = _problem(_step);
    setState(() => _error = problem);
    if (problem.isEmpty && _step < 3) setState(() => _step++);
  }

  ClinicProfile get _draft => widget.clinic.copyWith(
    name: _name.text.trim(),
    code: _code.text.trim(),
    address: _address.text.trim(),
    phone: _phone.text.trim(),
    openingTime: _open.text.trim(),
    closingTime: _close.text.trim(),
    workingDays: {..._days},
  );

  List<OnboardingInvite> get _toSend =>
      _invites.where((i) => i.email.trim().isNotEmpty).toList();

  Future<void> _launch() async {
    if (_busy) return;
    for (var s = 0; s < 3; s++) {
      final problem = _problem(s);
      if (problem.isNotEmpty) {
        setState(() {
          _step = s;
          _error = problem;
        });
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      await widget.onSave(_draft);
      for (final i in _toSend) {
        try {
          await widget.onInvite(i.name.trim(), i.email.trim(), i.role);
        } on StateError catch (error) {
          // Sent on an earlier try, or already working here: nothing to do.
          if (!_alreadyInvited.contains(error.message)) rethrow;
        }
      }
      if (mounted) Navigator.of(context).pop(true);
    } on StateError catch (error) {
      if (mounted) {
        setState(
          () => _error = error.message == 'clinicNameTaken'
              ? 'nameTaken'
              : 'launchFailed',
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'launchFailed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static const _alreadyInvited = {
    FirebaseFireStore.alreadyInvited,
    FirebaseFireStore.alreadyMember,
  };
  static const _stepKeys = ['step1', 'step2', 'step3', 'step4'];

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final compact = AdaptiveTheme.isCompact(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _t('stepOf')
              .replaceAll('{n}', '${_step + 1}')
              .replaceAll('{total}', '4')
              .toUpperCase(),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: AppColors.inkMuted,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        AppHeading(
          level: 2,
          child: Text(
            _t('${_stepKeys[_step]}Title'),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          _t('${_stepKeys[_step]}Intro'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpacing.lg),
        switch (_step) {
          0 => _practice(),
          1 => _hours(),
          2 => _team(),
          _ => _review(),
        },
        if (_error.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text(_t(_error), style: const TextStyle(color: AppColors.danger)),
        ],
        const Divider(height: AppSpacing.xl * 1.5),
        Row(
          children: [
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : _step == 0
                  ? () => Navigator.of(context).pop(false)
                  : () => setState(() {
                      _step--;
                      _error = '';
                    }),
              child: Text(_step == 0 ? _t('saveExit') : _t('back')),
            ),
            const Spacer(),
            FilledButton.icon(
              key: const ValueKey('onboarding-next'),
              onPressed: _busy ? null : (_step == 3 ? _launch : _next),
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 16,
                      child: AppSpinner(strokeWidth: 2),
                    )
                  : const Icon(Icons.arrow_forward, size: 18),
              label: Text(_step == 3 ? _t('launch') : _t('continue')),
            ),
          ],
        ),
      ],
    );
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? AppSpacing.md : AppSpacing.lg,
                vertical: compact ? AppSpacing.sm : AppSpacing.md,
              ),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.softLine)),
              ),
              child: Row(
                children: [
                  const ClinicLogo(size: 28),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    'Uvilo',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: Text(_t('saveExit')),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(
                  compact ? AppSpacing.md : AppSpacing.lg,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1080),
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: 260, child: _rail()),
                              const SizedBox(width: AppSpacing.xl * 1.5),
                              Expanded(child: content),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _progress(),
                              const SizedBox(height: AppSpacing.lg),
                              content,
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Narrow screens: a four-part progress bar instead of the step list,
  /// which pushed the form below the first screen on phones.
  Widget _progress() => Semantics(
    label: _t(
      'stepOf',
    ).replaceAll('{n}', '${_step + 1}').replaceAll('{total}', '4'),
    child: Row(
      children: [
        for (var i = 0; i < 4; i++) ...[
          if (i > 0) const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Container(
              height: 4,
              decoration: BoxDecoration(
                color: i <= _step ? AppColors.primary : AppColors.line,
                borderRadius: BorderRadius.circular(AppRadius.xs),
              ),
            ),
          ),
        ],
      ],
    ),
  );

  /// Expanded in a row; full width with [trailing] beside it in a column.
  Widget _flexible({
    required int flex,
    required Widget child,
    Widget? trailing,
  }) {
    final row = trailing == null
        ? child
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: child),
              trailing,
            ],
          );
    return AdaptiveTheme.isCompact(context)
        ? row
        : Expanded(flex: flex, child: row);
  }

  Widget _rail({bool compact = false}) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _t('eyebrow').toUpperCase(),
          style: theme.textTheme.labelSmall?.copyWith(
            color: AppColors.primary,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppHeading(
          level: 1,
          child: Text(
            _t('railTitle'),
            style:
                (compact
                        ? theme.textTheme.headlineSmall
                        : theme.textTheme.headlineMedium)
                    ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(_t('railIntro'), style: theme.textTheme.bodySmall),
        const SizedBox(height: AppSpacing.lg),
        for (var i = 0; i < 4; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: i < _step
                      ? AppColors.soft
                      : i == _step
                      ? AppColors.primary
                      : AppColors.surface,
                  foregroundColor: i == _step
                      ? AppColors.inverse
                      : AppColors.primary,
                  child: i < _step
                      ? const Icon(Icons.check, size: 14)
                      : Text(
                          '${i + 1}',
                          style: const TextStyle(fontSize: AppFontSize.label),
                        ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _t(_stepKeys[i]),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        i < _step
                            ? _t('done')
                            : i == _step
                            ? _t('inProgress')
                            : _t('upNext'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: i == _step
                              ? AppColors.primary
                              : AppColors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (!compact)
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.soft,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.info_outline,
                  size: 18,
                  color: AppColors.primary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _t('tipTitle'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(_t('tipBody'), style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _field(
    TextEditingController c,
    String label, {
    bool required = false,
    TextInputType? keyboard,
    String? hint,
    int maxLines = 1,
  }) => TextField(
    controller: c,
    keyboardType: keyboard,
    maxLines: maxLines,
    decoration: InputDecoration(
      labelText: required ? '$label *' : label,
      helperText: hint,
      floatingLabelBehavior: FloatingLabelBehavior.always,
    ),
  );

  Widget _practice() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SettingsCard(
        title: _t('practiceProfile'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ResponsiveGrid(
              minimumItemWidth: 240,
              children: [
                _field(_name, _t('clinicName'), required: true),
                _field(_code, _t('clinicCode'), hint: _t('clinicCodeHint')),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            _field(_address, _t('address'), required: true, maxLines: 2),
            const SizedBox(height: AppSpacing.md),
            ResponsiveGrid(
              minimumItemWidth: 240,
              children: [
                _field(
                  _phone,
                  _t('phone'),
                  required: true,
                  keyboard: TextInputType.phone,
                ),
                InputDecorator(
                  decoration: InputDecoration(
                    labelText: _t('timezoneCurrency'),
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                  ),
                  child: Text(
                    '${widget.clinic.timezone} · ${widget.clinic.currency}',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.md),
      CheckboxListTile(
        key: const ValueKey('onboarding-confirm'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _confirmed,
        onChanged: (v) => setState(() => _confirmed = v ?? false),
        title: Text(
          _t('confirmAuthority'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
  );

  Widget _hours() {
    final locale = Localizations.localeOf(context).toLanguageTag();
    String day(int d) => DateFormat.E(locale).format(DateTime(2024, 1, d));
    return SettingsCard(
      title: _t('clinicHours'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_t('openDays'), style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (var d = 1; d <= 7; d++)
                FilterChip(
                  label: Text(day(d)),
                  selected: _days.contains(d),
                  onSelected: (on) =>
                      setState(() => on ? _days.add(d) : _days.remove(d)),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          ResponsiveGrid(
            minimumItemWidth: 200,
            children: [
              ClockField(
                controller: _open,
                label: '${_t('opensAt')} *',
                floating: true,
              ),
              ClockField(
                controller: _close,
                label: '${_t('closesAt')} *',
                floating: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(_t('hoursNote'), style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _team() => SettingsCard(
    title: _t('inviteTeam'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, invite) in _invites.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Flex(
              // Phones: one field per line so each stays readable.
              direction: AdaptiveTheme.isCompact(context)
                  ? Axis.vertical
                  : Axis.horizontal,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _flexible(
                  flex: 3,
                  child: TextFormField(
                    key: ValueKey('invite-name-$index'),
                    initialValue: invite.name,
                    textCapitalization: TextCapitalization.words,
                    onChanged: (v) => invite.name = v,
                    decoration: InputDecoration(
                      labelText: context.tr('team', 'name'),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm, height: AppSpacing.sm),
                _flexible(
                  flex: 3,
                  child: TextFormField(
                    key: ValueKey('invite-email-$index'),
                    initialValue: invite.email,
                    keyboardType: TextInputType.emailAddress,
                    onChanged: (v) => invite.email = v,
                    decoration: InputDecoration(
                      labelText: _t('email'),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm, height: AppSpacing.sm),
                _flexible(
                  flex: 2,
                  trailing: IconButton(
                    tooltip: _t('remove'),
                    onPressed: _invites.length == 1
                        ? null
                        : () => setState(() => _invites.removeAt(index)),
                    icon: const Icon(Icons.close),
                  ),
                  child: DropdownButtonFormField<AppRole>(
                    initialValue: invite.role,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: _t('role'),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                    ),
                    items: [
                      for (final r in onboardingRoles)
                        DropdownMenuItem(value: r, child: Text(r.displayName)),
                    ],
                    onChanged: (r) =>
                        setState(() => invite.role = r ?? invite.role),
                  ),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _invites.add(OnboardingInvite())),
            icon: const Icon(Icons.add, size: 18),
            label: Text(_t('addPerson')),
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
            _t('teamNote'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
  );

  Widget _review() {
    final c = _draft;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final days = [
      for (var d = 1; d <= 7; d++)
        if (c.workingDays.contains(d))
          DateFormat.E(locale).format(DateTime(2024, 1, d)),
    ].join(', ');
    Widget section(int step, List<Widget> details) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: SettingsCard(
        title: _t(_stepKeys[step]),
        trailing: TextButton(
          onPressed: () => setState(() => _step = step),
          child: Text(_t('edit')),
        ),
        child: ResponsiveGrid(minimumItemWidth: 200, children: details),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        section(0, [
          AppDetail(label: _t('clinicName'), value: c.name),
          AppDetail(label: _t('address'), value: c.address),
          AppDetail(label: _t('phone'), value: c.phone),
          if (c.code.isNotEmpty)
            AppDetail(label: _t('clinicCode'), value: c.code),
        ]),
        section(1, [
          AppDetail(label: _t('openDays'), value: days),
          AppDetail(
            label: _t('clinicHours'),
            value: '${c.openingTime} – ${c.closingTime}',
          ),
        ]),
        section(2, [
          if (_toSend.isEmpty)
            AppDetail(label: _t('inviteTeam'), value: _t('noInvites'))
          else
            for (final i in _toSend)
              AppDetail(
                label: i.role.displayName,
                value: '${i.name.trim()} · ${i.email.trim()}',
              ),
        ]),
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.soft,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: Text(
            _t('launchNote'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
