import 'package:clinic_solution/core/store/store.dart';
import 'package:flutter/foundation.dart';

/// Video visits included in each plan, plus packs. Keys and defaults match
/// functions/src/video_credits.ts.
const defaultVideoAllowances = {'free': 5, 'solo': 50, 'clinic': 200};

const defaultVideoPacks = [
  VideoPack(id: 'video_25', visits: 25, amountPaise: 49900),
  VideoPack(id: 'video_100', visits: 100, amountPaise: 149900),
];

const maxVideoVisits = 100000;
const maxVideoPackPaise = 10000000;

int _int(Object? v) => v is num ? v.round() : int.tryParse('$v') ?? 0;
int? _whole(Object? v, int max) {
  if (v is! num || v != v.roundToDouble() || v < 0) return null;
  return v.toInt().clamp(0, max);
}

@immutable
class VideoPack {
  const VideoPack({
    required this.id,
    required this.visits,
    required this.amountPaise,
  });
  final String id;
  final int visits, amountPaise;

  Map<String, Object> toMap() => {
    'id': id,
    'visits': visits,
    'amount_paise': amountPaise,
  };

  @override
  bool operator ==(Object other) =>
      other is VideoPack &&
      other.id == id &&
      other.visits == visits &&
      other.amountPaise == amountPaise;
  @override
  int get hashCode => Object.hash(id, visits, amountPaise);
}

/// platform_settings/video_credits, with the same checks as the server.
@immutable
class VideoCreditSettings {
  const VideoCreditSettings({
    this.enabled = true,
    this.allowances = defaultVideoAllowances,
    this.packs = defaultVideoPacks,
  });

  factory VideoCreditSettings.fromMap(Map<String, dynamic>? m) {
    final allowances = Map<String, int>.of(defaultVideoAllowances);
    final rawAllowances = m?['allowances'];
    if (rawAllowances is Map) {
      for (final e in rawAllowances.entries) {
        final n = _whole(e.value, maxVideoVisits);
        if (RegExp(r'^[a-z0-9_]{1,40}$').hasMatch('${e.key}') && n != null) {
          allowances['${e.key}'] = n;
        }
      }
    }
    final rawPacks = m?['packs'];
    final packs = <VideoPack>[];
    if (rawPacks is List) {
      for (final p in rawPacks) {
        if (p is! Map) continue;
        final id = '${p['id'] ?? ''}';
        final visits = _whole(p['visits'], maxVideoVisits) ?? 0;
        final paise = _whole(p['amount_paise'], maxVideoPackPaise) ?? 0;
        if (RegExp(r'^[A-Za-z0-9_-]{1,40}$').hasMatch(id) &&
            visits > 0 &&
            paise >= 100 &&
            !packs.any((x) => x.id == id)) {
          packs.add(VideoPack(id: id, visits: visits, amountPaise: paise));
        }
      }
    }
    return VideoCreditSettings(
      enabled: m?['enabled'] != false,
      allowances: allowances,
      packs: rawPacks is List ? packs : defaultVideoPacks,
    );
  }

  final bool enabled;
  final Map<String, int> allowances;
  final List<VideoPack> packs;

  /// Monthly visits for a plan code: its own entry first, then its family.
  int allowanceFor(String planCode) =>
      allowances[planCode] ?? allowances[planCode.split('_').first] ?? 0;

  VideoCreditSettings copyWith({
    bool? enabled,
    Map<String, int>? allowances,
    List<VideoPack>? packs,
  }) => VideoCreditSettings(
    enabled: enabled ?? this.enabled,
    allowances: allowances ?? this.allowances,
    packs: packs ?? this.packs,
  );

  Map<String, Object> toMap() => {
    'enabled': enabled,
    'allowances': allowances,
    'packs': [for (final p in packs) p.toMap()],
  };
}

/// What a clinic has left: this month's plan visits and pack visits.
@immutable
class VideoVisitBalance {
  const VideoVisitBalance({
    required this.allowance,
    this.usedAllowance = 0,
    this.packVisits = 0,
  });
  final int allowance, usedAllowance, packVisits;

  int get allowanceLeft => (allowance - usedAllowance).clamp(0, allowance);
  int get totalLeft => allowanceLeft + (packVisits < 0 ? 0 : packVisits);
  double get usedShare =>
      allowance == 0 ? 1 : (usedAllowance / allowance).clamp(0, 1).toDouble();
}

/// The balance from this month's document (which records the allowance at
/// the first video visit) or, before any, from the plan and settings.
VideoVisitBalance videoVisitBalance({
  required VideoCreditSettings settings,
  required String planCode,
  Map<String, dynamic>? month,
  Map<String, dynamic>? wallet,
}) => VideoVisitBalance(
  allowance: month?['allowance'] is num
      ? _int(month!['allowance'])
      : settings.allowanceFor(planCode),
  usedAllowance: _int(month?['from_allowance']),
  packVisits: _int(wallet?['balance']),
);

/// Reads the settings and a clinic's video visits; saves the owner's
/// settings. Visits themselves change only on the server.
class VideoCreditsRepository {
  VideoCreditsRepository([this._store]);

  final ClinicStore? _store;
  ClinicStore get _db => _store ?? ClinicStore.instance;

  Stream<Map<String, dynamic>?> _doc(String path) {
    try {
      return _db.doc(path).snapshots().map((d) => d.data());
    } catch (error) {
      return Stream.error(error);
    }
  }

  Stream<VideoCreditSettings> settings() =>
      _doc('platform_settings/video_credits').map(VideoCreditSettings.fromMap);

  /// The rules let only the platform owner write platform_settings.
  Future<void> saveSettings(VideoCreditSettings settings) => _db
      .doc('platform_settings/video_credits')
      .set({...settings.toMap(), 'updated_at': FieldValue.serverTimestamp()});

  /// This month's use (UTC month, as the server counts it).
  Stream<Map<String, dynamic>?> month(String clinicId, [DateTime? now]) {
    final d = (now ?? DateTime.now()).toUtc();
    return _doc('clinics/$clinicId/video_credits/${d.year * 100 + d.month}');
  }

  Stream<Map<String, dynamic>?> wallet(String clinicId) =>
      _doc('clinics/$clinicId/video_credits/wallet');
}
