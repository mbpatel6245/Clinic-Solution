import 'package:clinic_solution/core/store/store.dart';
import 'package:flutter/foundation.dart';

/// AI tasks in the order people see them. The keys and defaults match
/// functions/src/ai_credits.ts.
const aiCreditTasks = [
  'translation',
  'decision_support',
  'consultation_summary',
  'lab_text',
  'lab_document',
];

const defaultAiCreditCosts = {
  'translation': 1,
  'decision_support': 1,
  'consultation_summary': 2,
  'lab_text': 2,
  'lab_document': 5,
};

/// Monthly credits per plan family (the plan code before "_").
const defaultAiAllowances = {'free': 20, 'solo': 200, 'clinic': 600};

const defaultAiCreditPacks = [
  AiCreditPack(id: 'pack_100', credits: 100, amountPaise: 14900),
  AiCreditPack(id: 'pack_300', credits: 300, amountPaise: 39900),
  AiCreditPack(id: 'pack_1000', credits: 1000, amountPaise: 119900),
];

const maxAiCredits = 1000000;
const maxAiCreditCost = 100;
const maxAiPackPaise = 10000000;

int _int(Object? v) => v is num ? v.round() : int.tryParse('$v') ?? 0;
int? _whole(Object? v, int max) {
  if (v is! num || v != v.roundToDouble() || v < 0) return null;
  return v.toInt().clamp(0, max);
}

/// "solo_monthly" and "solo_yearly" both belong to "solo".
String aiPlanFamily(String planCode) => planCode.split('_').first;

@immutable
class AiCreditPack {
  const AiCreditPack({
    required this.id,
    required this.credits,
    required this.amountPaise,
  });
  final String id;
  final int credits, amountPaise;

  Map<String, Object> toMap() => {
    'id': id,
    'credits': credits,
    'amount_paise': amountPaise,
  };

  @override
  bool operator ==(Object other) =>
      other is AiCreditPack &&
      other.id == id &&
      other.credits == credits &&
      other.amountPaise == amountPaise;
  @override
  int get hashCode => Object.hash(id, credits, amountPaise);
}

/// platform_settings/ai_credits, with the same checks as the server.
@immutable
class AiCreditSettings {
  const AiCreditSettings({
    this.enabled = true,
    this.allowances = defaultAiAllowances,
    this.costs = defaultAiCreditCosts,
    this.packs = defaultAiCreditPacks,
  });

  factory AiCreditSettings.fromMap(Map<String, dynamic>? m) {
    final allowances = Map<String, int>.of(defaultAiAllowances);
    final rawAllowances = m?['allowances'];
    if (rawAllowances is Map) {
      for (final e in rawAllowances.entries) {
        final n = _whole(e.value, maxAiCredits);
        if (RegExp(r'^[a-z0-9_]{1,40}$').hasMatch('${e.key}') && n != null) {
          allowances['${e.key}'] = n;
        }
      }
    }
    final costs = Map<String, int>.of(defaultAiCreditCosts);
    final rawCosts = m?['costs'];
    for (final task in aiCreditTasks) {
      final n = rawCosts is Map
          ? _whole(rawCosts[task], maxAiCreditCost)
          : null;
      if (n != null && n >= 1) costs[task] = n;
    }
    final rawPacks = m?['packs'];
    final packs = <AiCreditPack>[];
    if (rawPacks is List) {
      for (final p in rawPacks) {
        if (p is! Map) continue;
        final id = '${p['id'] ?? ''}';
        final credits = _whole(p['credits'], maxAiCredits) ?? 0;
        final paise = _whole(p['amount_paise'], maxAiPackPaise) ?? 0;
        if (RegExp(r'^[A-Za-z0-9_-]{1,40}$').hasMatch(id) &&
            credits > 0 &&
            paise >= 100 &&
            !packs.any((x) => x.id == id)) {
          packs.add(AiCreditPack(id: id, credits: credits, amountPaise: paise));
        }
      }
    }
    return AiCreditSettings(
      enabled: m?['enabled'] != false,
      allowances: allowances,
      costs: costs,
      packs: rawPacks is List ? packs : defaultAiCreditPacks,
    );
  }

  final bool enabled;
  final Map<String, int> allowances, costs;
  final List<AiCreditPack> packs;

  /// Monthly credits for a plan code: its own entry first, then its family.
  int allowanceFor(String planCode) =>
      allowances[planCode] ?? allowances[aiPlanFamily(planCode)] ?? 0;

  AiCreditSettings copyWith({
    bool? enabled,
    Map<String, int>? allowances,
    Map<String, int>? costs,
    List<AiCreditPack>? packs,
  }) => AiCreditSettings(
    enabled: enabled ?? this.enabled,
    allowances: allowances ?? this.allowances,
    costs: costs ?? this.costs,
    packs: packs ?? this.packs,
  );

  Map<String, Object> toMap() => {
    'enabled': enabled,
    'allowances': allowances,
    'costs': costs,
    'packs': [for (final p in packs) p.toMap()],
  };
}

/// What a clinic has left this month.
@immutable
class AiCreditBalance {
  const AiCreditBalance({
    required this.allowance,
    this.usedAllowance = 0,
    this.topup = 0,
  });
  final int allowance, usedAllowance, topup;

  int get allowanceLeft => (allowance - usedAllowance).clamp(0, allowance);
  int get totalLeft => allowanceLeft + (topup < 0 ? 0 : topup);

  /// Share of the monthly allowance used, 0 to 1.
  double get usedShare =>
      allowance == 0 ? 1 : (usedAllowance / allowance).clamp(0, 1).toDouble();
}

/// Reads AI credit settings and a clinic's credits; saves the owner's
/// settings. Credits themselves change only on the server.
class AiCreditsRepository {
  AiCreditsRepository([this._store]);

  final ClinicStore? _store;
  ClinicStore get _db => _store ?? ClinicStore.instance;

  Stream<Map<String, dynamic>?> _doc(String path) {
    try {
      return _db.doc(path).snapshots().map((d) => d.data());
    } catch (error) {
      return Stream.error(error);
    }
  }

  Stream<AiCreditSettings> settings() =>
      _doc('platform_settings/ai_credits').map(AiCreditSettings.fromMap);

  /// The rules let only the platform owner write platform_settings.
  Future<void> saveSettings(AiCreditSettings settings) => _db
      .doc('platform_settings/ai_credits')
      .set({...settings.toMap(), 'updated_at': FieldValue.serverTimestamp()});

  /// This month's use (UTC month, as the server counts it).
  Stream<Map<String, dynamic>?> month(String clinicId, [DateTime? now]) {
    final d = (now ?? DateTime.now()).toUtc();
    return _doc('clinics/$clinicId/ai_credits/${d.year * 100 + d.month}');
  }

  Stream<Map<String, dynamic>?> wallet(String clinicId) =>
      _doc('clinics/$clinicId/ai_credits/wallet');
}

/// The balance from this month's document (which records the allowance at
/// the first AI use) or, before any use, from the plan and settings.
AiCreditBalance aiCreditBalance({
  required AiCreditSettings settings,
  required String planCode,
  Map<String, dynamic>? month,
  Map<String, dynamic>? wallet,
}) => AiCreditBalance(
  allowance: month?['allowance'] is num
      ? _int(month!['allowance'])
      : settings.allowanceFor(planCode),
  usedAllowance: _int(month?['from_allowance']),
  topup: _int(wallet?['balance']),
);
