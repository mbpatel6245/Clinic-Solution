import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Figma tokens: opt-in until a feature completes its visual migration.
abstract final class UviloTheme {
  static const primary = AppColors.primary;
  static const ink = AppColors.ink;
  static const muted = AppColors.inkMuted;
  static const canvas = AppColors.canvas;
  static const border = AppColors.line;
  static const soft = AppColors.soft;

  /// The app theme, so screens wrapped in this theme keep the Figma
  /// typography, buttons, tables and inputs.
  static ThemeData get light => AppTheme.forLocale(const Locale('en'));
}
