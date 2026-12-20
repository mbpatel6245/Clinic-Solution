import 'package:clinic_solution/core/store/store.dart';

import '../../../core/platform/scoped_clinic_callable.dart';

const reminderHours = [2, 6, 24, 48];
const reminderChannels = ['sms', 'whatsapp', 'email', 'push'];
const reminderChecks = ['channel', 'timing', 'cost', 'checks'];

/// Figma 70: the clinic's appointment reminder rule.
class ReminderRule {
  const ReminderRule({
    this.status = 'draft',
    this.hoursBefore = 24,
    this.channel = 'sms',
    this.checklist = const {},
    this.version = 0,
    this.pushToo = false,
  });

  factory ReminderRule.fromMap(Map<String, dynamic>? data) {
    if (data == null) return const ReminderRule();
    final raw = data['checklist'];
    return ReminderRule(
      status: '${data['status'] ?? 'draft'}',
      hoursBefore: (data['hours_before'] as num?)?.toInt() ?? 24,
      channel: '${data['channel'] ?? 'sms'}',
      checklist: {
        for (final k in reminderChecks) k: raw is Map && raw[k] == true,
      },
      version: (data['version'] as num?)?.toInt() ?? 0,
      pushToo: data['push_too'] == true,
    );
  }

  final String status, channel;
  final int hoursBefore, version;
  final Map<String, bool> checklist;

  /// Also send an app notification to patients who turned them on.
  final bool pushToo;

  bool get active => status == 'active';
}

/// One reminder the rule queued, for the delivery summary.
class RuleReminder {
  const RuleReminder({
    required this.id,
    required this.status,
    required this.patientName,
    this.skipReason = '',
    this.failureReason = '',
    this.scheduledAt,
  });

  factory RuleReminder.fromMap(Map<String, dynamic> d, String id) =>
      RuleReminder(
        id: id,
        status: '${d['status'] ?? ''}',
        patientName: '${d['patient_name'] ?? ''}',
        skipReason: '${d['skip_reason'] ?? ''}',
        failureReason: '${d['failure_reason'] ?? ''}',
        scheduledAt: d['scheduled_at'] is Timestamp
            ? (d['scheduled_at'] as Timestamp).toDate()
            : null,
      );

  final String id, status, patientName, skipReason, failureReason;
  final DateTime? scheduledAt;

  /// Groups provider and queue states the way the Figma queue reads:
  /// scheduled, accepted, delivered, failed or not sent.
  String get stage => switch (status) {
    'scheduled' || 'retry' || 'processing' => 'scheduled',
    'sent' => 'accepted',
    'delivered' || 'read' => 'delivered',
    'failed' || 'undelivered' => 'failed',
    _ => 'not_sent',
  };
}

typedef ReminderRuleCommand =
    Future<Map<String, dynamic>> Function(Map<String, Object?> input);

class ReminderRuleRepository {
  ReminderRuleRepository(
    this.clinicId, {
    ClinicStore? store,
    ReminderRuleCommand? command,
  }) : _db = store ?? ClinicStore.instance,
       _command = command ?? _callable(clinicId);

  static ReminderRuleCommand _callable(String clinicId) {
    ScopedClinicCallable? transport;
    return (input) {
      transport ??= ScopedClinicCallable(clinicId);
      return transport!.call('reminderRuleCommand', input);
    };
  }

  final String clinicId;
  final ClinicStore _db;
  final ReminderRuleCommand _command;

  DocumentReference<Map<String, dynamic>> get _clinic =>
      _db.collection('clinics').doc(clinicId);

  Stream<ReminderRule> rule() => _clinic
      .collection('reminder_rules')
      .doc('appointment')
      .snapshots()
      .map((s) => ReminderRule.fromMap(s.data()));

  /// Reminders the rule queued in the last 14 days, newest first.
  Stream<List<RuleReminder>> recent({DateTime? now}) {
    final since = (now ?? DateTime.now()).subtract(const Duration(days: 14));
    return _clinic
        .collection('reminders')
        .where('source', isEqualTo: 'rule')
        .orderBy('scheduled_at', descending: true)
        .limit(300)
        .snapshots()
        .map(
          (s) => s.docs
              .map((d) => RuleReminder.fromMap(d.data(), d.id))
              .where(
                (r) => r.scheduledAt == null || !r.scheduledAt!.isBefore(since),
              )
              .toList(),
        );
  }

  Future<Map<String, dynamic>> _run(
    String action,
    Map<String, Object?> input,
  ) => _command({...input, 'action': action, 'clinicId': clinicId});

  Future<void> save(ReminderRule rule, {required bool activate}) =>
      _run(activate ? 'activate' : 'save', {
        'hoursBefore': rule.hoursBefore,
        'channel': rule.channel,
        'checklist': rule.checklist,
        'version': rule.version,
        'pushToo': rule.channel != 'push' && rule.pushToo,
      });

  Future<void> pause(ReminderRule rule) =>
      _run('pause', {'version': rule.version});
}
