import 'dart:async';

import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/services/local_clinic_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Store extends Fake implements ClinicStore {
  _Store(this.pending);
  final Future<void> pending;
  @override
  Future<void> waitForPendingWrites() => pending;
}

final _sent = _Store(Future.value());
final _offline = _Store(Completer<void>().future);
const _wait = Duration(milliseconds: 20);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('data is erased once everything was sent', () async {
    expect(await LocalClinicData.prepareSignOut('a', store: _sent), isTrue);
    expect(await LocalClinicData.safeToErase, isTrue);
    await LocalClinicData.requestErase();
    expect(await LocalClinicData.eraseDue, isTrue);
    // Another tab only sees the session end.
    await LocalClinicData.endedUnchecked('a');
    expect(await LocalClinicData.eraseDue, isTrue);
    await LocalClinicData.erased();
    expect(await LocalClinicData.eraseDue, isFalse);
    expect(await LocalClinicData.safeToErase, isTrue);
  });

  test('unsent work is kept until that person signs out again', () async {
    expect(
      await LocalClinicData.prepareSignOut('a', store: _offline, wait: _wait),
      isFalse,
    );
    expect(await LocalClinicData.safeToErase, isFalse);

    // Someone else using the same computer must not erase it.
    await LocalClinicData.prepareSignOut('b', store: _sent);
    expect(await LocalClinicData.safeToErase, isFalse);

    await LocalClinicData.prepareSignOut('a', store: _sent);
    expect(await LocalClinicData.safeToErase, isTrue);
  });

  test('a session that ended by itself counts as unsent', () async {
    await LocalClinicData.endedUnchecked('a');
    await LocalClinicData.prepareSignOut('b', store: _sent);
    expect(await LocalClinicData.safeToErase, isFalse);
  });

  test('signing in calls off a waiting erase', () async {
    await LocalClinicData.requestErase();
    await LocalClinicData.cancelErase();
    expect(await LocalClinicData.eraseDue, isFalse);
  });
}
