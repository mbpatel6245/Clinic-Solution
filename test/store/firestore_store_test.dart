// ignore_for_file: subtype_of_sealed_class
import 'package:clinic_solution/core/store/firestore_store.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:cloud_firestore/cloud_firestore.dart' as cf;
import 'package:flutter_test/flutter_test.dart';

class _NativeDb extends Fake implements cf.FirebaseFirestore {}

void main() {
  final store = FirestoreClinicStore(_NativeDb());

  test('timestamps keep microsecond precision, including before 1970', () {
    final date = DateTime.utc(1965, 3, 4, 5, 6, 7, 8, 9);
    final stamp = Timestamp.fromDate(date);
    expect(stamp.nanoseconds, greaterThanOrEqualTo(0));
    expect(stamp.toDate().toUtc(), date);
    expect(
      Timestamp.fromMillisecondsSinceEpoch(1500).millisecondsSinceEpoch,
      1500,
    );
    expect(Timestamp(1, 0).compareTo(Timestamp(0, 999999999)), 1);
  });

  test('values cross to the plugin and back without losing meaning', () {
    final stamp = Timestamp(1700000000, 123000);
    final native = store.toNativeMap({
      'at': stamp,
      'nested': {
        'list': [stamp, 1, 'x'],
      },
      'count': FieldValue.increment(-2),
      'updated': FieldValue.serverTimestamp(),
      'tags': FieldValue.arrayUnion(['a']),
      'gone': FieldValue.delete(),
    });
    expect(native['at'], cf.Timestamp(1700000000, 123000));
    expect((native['nested'] as Map)['list'][0], isA<cf.Timestamp>());
    expect(native['count'], isA<cf.FieldValue>());
    expect(native['updated'], isA<cf.FieldValue>());
    expect(native['tags'], isA<cf.FieldValue>());
    expect(native['gone'], isA<cf.FieldValue>());

    final back = store.fromNativeMap({
      'at': cf.Timestamp(1700000000, 123000),
      'nested': {
        'list': [cf.Timestamp(5, 0)],
      },
    })!;
    expect(back['at'], stamp);
    expect((back['nested'] as Map)['list'][0], Timestamp(5, 0));
  });

  test('store exceptions classify network failures', () {
    expect(const StoreException('unavailable').isNetwork, isTrue);
    expect(const StoreException('permission-denied').isNetwork, isFalse);
  });
}
