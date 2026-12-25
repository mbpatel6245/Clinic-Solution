import 'package:flutter/foundation.dart';

/// Where patients download the Uvilo app.
///
/// Uvilo is not in the stores yet, so both are empty: the clinic page shows
/// no download banner and the QR poster names no store. To switch a store on,
/// put its public listing address here (or build with
/// `--dart-define=PLAY_STORE_URL=...` / `APP_STORE_URL=...`) and deploy the
/// website. Never add a link before the listing is live.
const playStoreUrl = String.fromEnvironment('PLAY_STORE_URL');
const appStoreUrl = String.fromEnvironment('APP_STORE_URL');

/// The store that serves [platform], or '' when there is nothing to offer.
String storeUrlFor(
  TargetPlatform platform, {
  String play = playStoreUrl,
  String apple = appStoreUrl,
}) => switch (platform) {
  TargetPlatform.android => play,
  TargetPlatform.iOS => apple,
  _ => '',
};

/// The stores that already list the app, for printed material.
///
/// Inside the iPhone and iPad app only the App Store is named: App Review
/// (guideline 2.3.10) rejects apps that name other mobile platforms.
List<String> liveStoreNames({
  String play = playStoreUrl,
  String apple = appStoreUrl,
  bool? appleApp,
}) {
  final onApple =
      appleApp ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);
  return [
    if (play.isNotEmpty && !onApple) 'Google Play',
    if (apple.isNotEmpty) 'App Store',
  ];
}
