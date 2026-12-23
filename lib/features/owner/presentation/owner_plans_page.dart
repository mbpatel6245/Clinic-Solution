import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/store/store.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/owner_dashboard_repository.dart';
import 'owner_console.dart';

const planLimitKeys = [
  'doctors',
  'staff',
  'locations',
  'clinical_records_per_month',
];
const _featureKeys = [
  'ai_drafts',
  'automation',
  'advanced_reports',
  'multi_location',
];

/// platform_settings/billing as it is stored, hidden plans included.
Stream<Map<String, dynamic>> watchBillingSettings() {
  try {
    return ClinicStore.instance
        .collection('platform_settings')
        .doc('billing')
        .snapshots()
        .map((d) => d.data() ?? const {});
  } catch (error) {
    return Stream.error(error);
  }
}

/// Plans sorted by price, with their code.
List<(String, Map)> ownerPlans(Map<String, dynamic>? billing) {
  final plans = billing?['plans'];
  if (plans is! Map) return const [];
  num price(Map p) => p['amount_paise'] is num ? p['amount_paise'] as num : 0;
  return [
    for (final e in plans.entries)
      if (e.value is Map) ('${e.key}', e.value as Map),
  ]..sort((a, b) => price(a.$2).compareTo(price(b.$2)));
}

String planTitle(BuildContext context, String code, Map plan) => [
  '${plan['name'] ?? code}',
  if (plan['interval'] == 'yearly') ownerText(context, 'yearly'),
].join(' · ');

/// Income from plans, what each plan costs and allows, and who pays.
class OwnerPlansPage extends StatefulWidget {
  const OwnerPlansPage({
    super.key,
    required this.console,
    required this.onOpenClinic,
    this.billing,
  });
  final OwnerConsole console;
  final ValueChanged<String> onOpenClinic;

  /// Test seam for the stored plans.
  final Stream<Map<String, dynamic>>? billing;
  @override
  State<OwnerPlansPage> createState() => _OwnerPlansPageState();
}

class _OwnerPlansPageState extends State<OwnerPlansPage> {
  late final _billing = widget.billing ?? watchBillingSettings();
  String t(String key) => ownerText(context, key);

  Future<void> _enforce(bool on) async {
    final sure = await confirmOwnerAction(
      context,
      title: t(on ? 'enforceOnTitle' : 'enforceOffTitle'),
      body: t(on ? 'enforceOnBody' : 'enforceOffBody'),
      action: t(on ? 'turnOn' : 'turnOff'),
    );
    if (sure == null || !mounted) return;
    final ok = await runOwnerAction(
      context,
      () => widget.console.repository.run('setEnforcePlans', {'on': on}),
    );
    if (ok && mounted) widget.console.refresh();
  }

  Future<void> _edit(String code, Map plan) async {
    final input = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _PlanDialog(code: code, plan: plan),
    );
    if (input == null || !mounted) return;
    final ok = await runOwnerAction(
      context,
      () => widget.console.repository.run('savePlan', input),
    );
    if (ok && mounted) widget.console.refresh();
  }

  @override
  Widget build(BuildContext context) => OwnerPage(
    console: widget.console,
    title: t('plansTitle'),
    intro: t('plansIntro'),
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StreamBuilder<Map<String, dynamic>>(
          stream: _billing,
          builder: (context, snap) {
            if (snap.hasError) return Text(t('err_generic'));
            if (!snap.hasData) return const LinearProgressIndicator();
            final enforced = snap.data!['enforce_plans'] == true;
            final plans = ownerPlans(snap.data);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppSection(
                  child: SwitchListTile(
                    key: const Key('owner-enforce'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(t('enforce')),
                    subtitle: Text(t(enforced ? 'enforceOn' : 'enforceOff')),
                    value: enforced,
                    onChanged: _enforce,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                if (plans.isEmpty)
                  Text(t('noPlans'))
                else
                  ResponsiveGrid(
                    minimumItemWidth: 260,
                    children: [
                      for (final (code, plan) in plans) _plan(code, plan),
                    ],
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        OwnerLoader<OwnerStats>(
          future: widget.console.stats,
          onRetry: widget.console.refresh,
          builder: (context, s) => _paying(s),
        ),
      ],
    ),
  );

  Widget _plan(String code, Map plan) {
    final limits = plan['limits'] is Map ? plan['limits'] as Map : const {};
    final amount = plan['amount_paise'] is num
        ? plan['amount_paise'] as num
        : 0;
    return AppSection(
      key: ValueKey('plan-$code'),
      title: planTitle(context, code, plan),
      trailing: plan['active'] == false
          ? AppStatusPill(t('hidden'), tone: AppStatusTone.neutral)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ownerRupees(amount),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final key in planLimitKeys)
            Text('${t('limit_$key')}: ${limits[key] ?? t('unlimited')}'),
          const SizedBox(height: AppSpacing.md),
          OutlinedButton(
            key: ValueKey('plan-edit-$code'),
            onPressed: () => _edit(code, plan),
            child: Text(t('edit')),
          ),
        ],
      ),
    );
  }

  Widget _paying(OwnerStats s) {
    final rows =
        s.clinics.where((c) => c.mrrPaise > 0 || c.grantUntil != null).toList()
          ..sort((a, b) => b.mrrPaise.compareTo(a.mrrPaise));
    return AppSection(
      title:
          '${t('payingTitle')} · ${ownerRupees(s.total('mrr_paise'))} ${t('perMonth')}',
      child: rows.isEmpty
          ? Text(t('payingNone'))
          : Column(
              children: [
                for (final c in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.name),
                    subtitle: Text(
                      c.paymentDue ? '${c.plan} · ${t('paymentDue')}' : c.plan,
                    ),
                    trailing: Text(
                      c.mrrPaise > 0
                          ? '${ownerRupees(c.mrrPaise)} ${t('perMonth')}'
                          : t('freeGrant'),
                    ),
                    onTap: () => widget.onOpenClinic(c.id),
                  ),
              ],
            ),
    );
  }
}

/// Whole-number boxes for plan limits. An empty box means [emptyHint].
class PlanLimitFields extends StatelessWidget {
  const PlanLimitFields({
    super.key,
    required this.controllers,
    required this.emptyHint,
  });
  final Map<String, TextEditingController> controllers;
  final String emptyHint;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final e in controllers.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: TextField(
            key: ValueKey('limit-${e.key}'),
            controller: e.value,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            decoration: InputDecoration(
              labelText: ownerText(context, 'limit_${e.key}'),
              hintText: emptyHint,
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
          ),
        ),
    ],
  );
}

class _PlanDialog extends StatefulWidget {
  const _PlanDialog({required this.code, required this.plan});
  final String code;
  final Map plan;
  @override
  State<_PlanDialog> createState() => _PlanDialogState();
}

class _PlanDialogState extends State<_PlanDialog> {
  Map get _plan => widget.plan;
  static String _rupees(Object? paise) {
    final value = (paise is num ? paise : 0) / 100;
    return value == value.roundToDouble()
        ? '${value.round()}'
        : value.toStringAsFixed(2);
  }

  late final _name = TextEditingController(text: '${_plan['name'] ?? ''}');
  late final _price = TextEditingController(
    text: _rupees(_plan['amount_paise']),
  );
  late final _razorpay = TextEditingController(
    text: '${_plan['razorpay_plan_id'] ?? ''}',
  );
  late final _limits = {
    for (final key in planLimitKeys)
      key: TextEditingController(
        text: '${(_plan['limits'] as Map?)?[key] ?? ''}',
      ),
  };
  late final _features = {
    for (final key in _featureKeys)
      key: (_plan['features'] as Map?)?[key] == true,
  };
  late bool _active = _plan['active'] != false;
  bool _badPrice = false;

  @override
  void dispose() {
    for (final c in [_name, _price, _razorpay, ..._limits.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final price = double.tryParse(_price.text.trim());
    if (price == null || price < 0) {
      setState(() => _badPrice = true);
      return;
    }
    Navigator.pop(context, <String, Object?>{
      'code': widget.code,
      'name': _name.text.trim(),
      'amountPaise': (price * 100).round(),
      'razorpayPlanId': _razorpay.text.trim(),
      'active': _active,
      'limits': {
        for (final e in _limits.entries) e.key: int.tryParse(e.value.text),
      },
      'features': _features,
    });
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => ownerText(context, key);
    final free = widget.code == 'free';
    return AlertDialog(
      title: Text(planTitle(context, widget.code, _plan)),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                decoration: InputDecoration(labelText: t('planName')),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppSpacing.sm),
              if (!free) ...[
                TextField(
                  key: const Key('plan-price'),
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: t('price'),
                    helperText: t('priceHint'),
                    helperMaxLines: 3,
                    errorText: _badPrice ? t('badPrice') : null,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: _razorpay,
                  decoration: InputDecoration(labelText: t('razorpayPlan')),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              PlanLimitFields(controllers: _limits, emptyHint: t('unlimited')),
              for (final key in _featureKeys)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(t('feature_$key')),
                  value: _features[key]!,
                  onChanged: (v) => setState(() => _features[key] = v),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t('planOffered')),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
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
          key: const Key('plan-save'),
          onPressed: _name.text.trim().isEmpty ? null : _save,
          child: Text(t('save')),
        ),
      ],
    );
  }
}
