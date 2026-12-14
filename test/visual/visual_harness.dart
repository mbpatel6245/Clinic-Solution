import 'dart:io';
import 'dart:ui' as ui;

import 'package:clinic_solution/core/design/app_theme.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Renders screens with the real fonts to `build/figma-review/NAME.png` so
/// they can be compared with the Figma frames. Off unless FIGMA_REVIEW=true.
const figmaReview = bool.fromEnvironment('FIGMA_REVIEW');

/// REVIEW_DEVICE=phone|tablet renders every capture at that device width
/// (390 / 820 dp) into `build/figma-review/<device>/` for small-screen checks.
const reviewDevice = String.fromEnvironment('REVIEW_DEVICE');

Future<void> loadReviewFonts(WidgetTester tester) async {
  Future<void> load(String family, List<String> assets) async {
    final loader = FontLoader(family);
    for (final a in assets) {
      loader.addFont(rootBundle.load(a));
    }
    await tester.runAsync(loader.load);
  }

  await load('Inter', ['assets/fonts/InterVariable.ttf']);
  await load('Noto Sans', [
    'assets/fonts/NotoSansRegular.ttf',
    'assets/fonts/NotoSansSemiBold.ttf',
  ]);
  await load('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
}

Widget reviewApp(Widget child, {Locale locale = const Locale('en')}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      builder: (context, child) => AdaptiveTheme(child: child!),
      theme: AppTheme.forLocale(locale),
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: child,
    );

/// Pumps [child] at [width] x [height] and writes the PNG.
Future<void> captureScreen(
  WidgetTester tester,
  String name,
  Widget child, {
  double width = 1512,
  double height = 1300,
  Future<void> Function(WidgetTester tester)? beforeCapture,
}) async {
  switch (reviewDevice) {
    case 'phone':
      (width, height) = (390, height.clamp(844, 2600).toDouble());
    case 'tablet':
      (width, height) = (820, height.clamp(1180, 2600).toDouble());
  }
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  final key = GlobalKey();
  await tester.pumpWidget(RepaintBoundary(key: key, child: child));
  await tester.pumpAndSettle();
  if (beforeCapture != null) {
    await beforeCapture(tester);
    await tester.pumpAndSettle();
  }
  await saveCapture(tester, key, name);
}

Future<void> saveCapture(WidgetTester tester, GlobalKey key, String name) =>
    tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final dir = Directory(
        reviewDevice.isEmpty
            ? 'build/figma-review'
            : 'build/figma-review/$reviewDevice',
      );
      await dir.create(recursive: true);
      await File(
        '${dir.path}/$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
