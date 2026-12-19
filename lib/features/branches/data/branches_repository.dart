import 'package:clinic_solution/core/store/store.dart';

import '../../../core/platform/scoped_clinic_callable.dart';
import '../../../data/datasources/enterprise_models.dart';

/// How many locations a clinic uses against its plan. [limit] is null when
/// the plan sets none, or while plans are not enforced yet.
class LocationStatus {
  const LocationStatus({
    required this.used,
    required this.limit,
    required this.canAdd,
    this.overLimit = false,
  });

  factory LocationStatus.fromMap(Map<String, dynamic> m) => LocationStatus(
    used: (m['used'] as num?)?.toInt() ?? 1,
    limit: (m['limit'] as num?)?.toInt(),
    canAdd: m['canAdd'] == true,
    overLimit: m['overLimit'] == true,
  );

  final int used;
  final int? limit;
  final bool canAdd;
  final bool overLimit;
}

/// A refused branch change, as a label key under `branches.`.
class BranchFailure implements Exception {
  const BranchFailure(this.key);
  final String key;
}

typedef BranchCommand =
    Future<Map<String, dynamic>> Function(Map<String, Object?> input);

/// A main clinic's branches. Reads come from the store; every change goes
/// through the server's `branchCommand`, which checks the plan's location
/// limit, so the app can never add more branches than the plan allows.
class BranchesRepository {
  BranchesRepository(
    this.clinicId, {
    ClinicStore? store,
    BranchCommand? command,
  }) : _db = store ?? ClinicStore.instance,
       _command = command ?? _callable(clinicId);

  static BranchCommand _callable(String clinicId) {
    ScopedClinicCallable? transport;
    return (input) {
      transport ??= ScopedClinicCallable(clinicId);
      return transport!.call('branchCommand', input);
    };
  }

  final String clinicId;
  final ClinicStore _db;
  final BranchCommand _command;

  Stream<List<ClinicProfile>> branches() => _db
      .collection('clinics')
      .where('parent_clinic_id', isEqualTo: clinicId)
      .snapshots()
      .map(
        (s) =>
            [for (final d in s.docs) ClinicProfile.fromMap(d.data(), d.id)]
              ..sort((a, b) {
                if (a.active != b.active) return a.active ? -1 : 1;
                return a.name.toLowerCase().compareTo(b.name.toLowerCase());
              }),
      );

  Future<Map<String, dynamic>> _run(Map<String, Object?> input) async {
    try {
      return await _command(input);
    } on ClinicCallableFailure catch (e) {
      final reason = e.message.split(':').first.trim();
      throw BranchFailure(switch (reason) {
        'plan-limit-locations' => 'limitReached',
        'name-taken' => 'nameTaken',
        'branch-of-branch' => 'mainOnly',
        _ =>
          e.code == 'permission-denied'
              ? 'notAllowed'
              : e.code == 'invalid-argument'
              ? 'checkDetails'
              : 'tryAgain',
      });
    } on BranchFailure {
      rethrow;
    } catch (_) {
      throw const BranchFailure('tryAgain');
    }
  }

  Future<LocationStatus> status() async =>
      LocationStatus.fromMap(await _run({'action': 'status'}));

  /// Opens a branch; replays with the same [operationId] return the same one.
  Future<String> create({
    required String operationId,
    required String name,
    String address = '',
    String phone = '',
  }) async {
    final r = await _run({
      'action': 'create',
      'operationId': operationId,
      'name': name.trim(),
      'address': address.trim(),
      'phone': phone.trim(),
    });
    return '${r['branchId']}';
  }

  String newOperationId() => _db.collection('clinics').doc().id;

  Future<void> archive(String branchId) =>
      _run({'action': 'archive', 'branchId': branchId});

  Future<void> restore(String branchId) =>
      _run({'action': 'restore', 'branchId': branchId});
}
