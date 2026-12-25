import 'dart:io';

import 'package:clinic_solution/core/platform/app_insights.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only released phone apps send anything', () {
    bool on(TargetPlatform p, {bool web = false, bool release = true}) =>
        AppInsights.supportedOn(web: web, release: release, platform: p);
    expect(TargetPlatform.values.where(on), [
      TargetPlatform.android,
      TargetPlatform.iOS,
    ]);
    expect(on(TargetPlatform.android, web: true), isFalse);
    expect(on(TargetPlatform.android, release: false), isFalse);
  });

  test('crash reports leave out messages, which can hold patient data', () {
    for (final error in <Object>[
      FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
        message: 'clinics/c1/patients/Asha Patel',
      ),
      PlatformException(code: 'io', message: 'Asha Patel', details: 'fever'),
      const FormatException('Bad date', 'Asha Patel'),
      StateError('Asha Patel'),
    ]) {
      final text = AppInsights.describeError(error);
      expect(text, isNot(contains('Asha')));
      expect(text, isNotEmpty);
    }
    expect(
      AppInsights.describeError(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      ),
      'FirebaseException (cloud_firestore/permission-denied)',
    );
  });

  test('opening a page is safe where it is off', () {
    expect(() => AppInsights.pageOpened('appointments'), returnsNormally);
  });

  test('the advertising ID stays out and collection starts off', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, contains('gms.permission.AD_ID" tools:node="remove"'));
    for (final key in [
      'firebase_crashlytics_collection_enabled',
      'firebase_analytics_collection_enabled',
      'google_analytics_adid_collection_enabled',
    ]) {
      expect(manifest, contains('"$key" android:value="false"'));
    }
    expect(
      File('ios/Podfile').readAsStringSync(),
      contains(r'$FirebaseAnalyticsWithoutAdIdSupport = true'),
    );
    expect(
      File('web/flutter_bootstrap.js').readAsStringSync(),
      contains("flutterfire_ignore_scripts = ['analytics']"),
    );
  });
}
