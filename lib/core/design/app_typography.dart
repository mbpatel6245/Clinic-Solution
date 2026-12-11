import 'package:flutter/material.dart';
import '../../l10n/app_languages.dart';

/// Keep the complete line box, including Indic vowel marks and descenders.
abstract final class AppTypography {
  static final fallback = AppLanguages.fallbackFamilies;
  static String family(Locale locale) =>
      AppLanguages.of(locale.languageCode).fontFamily;
  static TextStyle style(
    Locale locale, {
    double fontSize = 16,
    FontWeight weight = FontWeight.w400,
  }) => TextStyle(
    fontFamily: family(locale),
    fontFamilyFallback: fallback,
    fontSize: fontSize,
    fontWeight: weight,
    height: 1.5,
    leadingDistribution: TextLeadingDistribution.even,
    color: Colors.black87,
  );
}
