import '../../../core/store/store.dart';

/// Every service that costs money per use, in the order the owner sees them.
/// The keys match functions/src/paid_services.ts.
const paidServiceKeys = [
  'whatsapp',
  'sms',
  'email',
  'ai',
  'video',
  'invoice_payments',
];

/// Message services whose on/off switch is the Global notifications channel
/// switch (platform_settings/notifications.channels), so there is one switch.
const paidMessageServices = {'whatsapp', 'sms', 'email'};

/// The owner's rule for one paid service.
class PaidServiceRule {
  const PaidServiceRule({
    this.enabled = true,
    this.monthlyLimit = 0,
    this.blocked = const {},
  });

  factory PaidServiceRule.fromMap(Object? raw) {
    final m = raw is Map ? raw : const {};
    final limit = m['monthly_limit'];
    return PaidServiceRule(
      enabled: m['enabled'] != false,
      monthlyLimit: limit is num && limit > 0 ? limit.toInt() : 0,
      blocked: {
        for (final id
            in m['blocked_clinics'] is List
                ? m['blocked_clinics'] as List
                : const [])
          '$id',
      },
    );
  }

  final bool enabled;

  /// Uses one clinic may make in a calendar month; 0 means no limit.
  final int monthlyLimit;

  /// Clinics this service is stopped for.
  final Set<String> blocked;

  PaidServiceRule copyWith({
    bool? enabled,
    int? monthlyLimit,
    Set<String>? blocked,
  }) => PaidServiceRule(
    enabled: enabled ?? this.enabled,
    monthlyLimit: monthlyLimit ?? this.monthlyLimit,
    blocked: blocked ?? this.blocked,
  );

  Map<String, Object> toMap() => {
    'enabled': enabled,
    'monthly_limit': monthlyLimit,
    'blocked_clinics': blocked.toList()..sort(),
  };
}

/// platform_settings/paid_services plus the message channel switches.
class PaidServiceSettings {
  const PaidServiceSettings({this.rules = const {}, this.channels = const {}});

  factory PaidServiceSettings.fromMaps(
    Map<String, dynamic>? paid,
    Map<String, dynamic>? notifications,
  ) {
    final services = paid?['services'] is Map
        ? paid!['services'] as Map
        : const {};
    final channels = notifications?['channels'] is Map
        ? notifications!['channels'] as Map
        : const {};
    return PaidServiceSettings(
      rules: {
        for (final k in paidServiceKeys)
          k: PaidServiceRule.fromMap(services[k]),
      },
      channels: {
        for (final c in const ['email', 'sms', 'whatsapp', 'push'])
          c: channels[c] != false,
      },
    );
  }

  final Map<String, PaidServiceRule> rules;

  /// Global notification channel switches (on unless set to false).
  final Map<String, bool> channels;

  PaidServiceRule rule(String key) => rules[key] ?? const PaidServiceRule();

  /// Whether the service runs at all: messages follow their channel switch.
  bool isOn(String key) => paidMessageServices.contains(key)
      ? channels[key] != false
      : rule(key).enabled;
}

/// Reads and saves the owner's paid-service settings. The Firestore rules
/// let only the platform owner write platform_settings.
class PaidServicesRepository {
  PaidServicesRepository([this._store]);

  final ClinicStore? _store;
  ClinicStore get _db => _store ?? ClinicStore.instance;

  Stream<Map<String, dynamic>?> _doc(String path) {
    try {
      return _db.doc(path).snapshots().map((d) => d.data());
    } catch (error) {
      return Stream.error(error);
    }
  }

  Stream<Map<String, dynamic>?> paidSettings() =>
      _doc('platform_settings/paid_services');

  Stream<Map<String, dynamic>?> notificationSettings() =>
      _doc('platform_settings/notifications');

  /// Saves every rule. Message services keep `enabled` true here: their
  /// switch is the channel switch, saved by [saveChannels].
  Future<void> saveRules(Map<String, PaidServiceRule> rules) =>
      _db.doc('platform_settings/paid_services').set({
        'services': {
          for (final k in paidServiceKeys)
            k:
                (paidMessageServices.contains(k)
                        ? (rules[k] ?? const PaidServiceRule()).copyWith(
                            enabled: true,
                          )
                        : rules[k] ?? const PaidServiceRule())
                    .toMap(),
        },
        'updated_at': FieldValue.serverTimestamp(),
      });

  Future<void> saveChannels(Map<String, bool> channels) =>
      _db.doc('platform_settings/notifications').set({
        'channels': {
          for (final c in const ['email', 'sms', 'whatsapp', 'push'])
            c: channels[c] != false,
        },
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
}
