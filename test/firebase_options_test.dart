import 'dart:convert';
import 'dart:io';

import 'package:clinic_solution/firebase_options.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Android starts Firebase natively from google-services.json. If the Dart
  // options differ (API key or storage bucket), Firebase.initializeApp throws
  // duplicate-app and the app is stuck on "Unable to initialize".
  test('Android options match google-services.json', () {
    final json =
        jsonDecode(File('android/app/google-services.json').readAsStringSync())
            as Map<String, dynamic>;
    final client = (json['client'] as List)
        .cast<Map<String, dynamic>>()
        .firstWhere(
          (c) =>
              c['client_info']['mobilesdk_app_id'] ==
              DefaultFirebaseOptions.android.appId,
        );
    expect(
      DefaultFirebaseOptions.android.storageBucket,
      json['project_info']['storage_bucket'],
    );
    expect(
      DefaultFirebaseOptions.android.apiKey,
      (client['api_key'] as List).first['current_key'],
    );
    expect(
      DefaultFirebaseOptions.android.projectId,
      json['project_info']['project_id'],
    );
  });

  test('Apple options match GoogleService-Info.plist', () {
    final plist = File(
      'ios/Runner/GoogleService-Info.plist',
    ).readAsStringSync();
    String value(String key) => RegExp(
      '<key>$key</key>\\s*<string>([^<]*)</string>',
    ).firstMatch(plist)!.group(1)!;
    expect(DefaultFirebaseOptions.ios.storageBucket, value('STORAGE_BUCKET'));
    expect(DefaultFirebaseOptions.ios.apiKey, value('API_KEY'));
    expect(DefaultFirebaseOptions.ios.appId, value('GOOGLE_APP_ID'));
  });
}
