import 'package:flutter/material.dart';
import 'app_typography.dart';

/// Uvilo tokens from the Figma design (file BqZyPrhHeaHEiIBMbfjFJi).
abstract final class AppColors {
  static const primary = Color(0xFF007C83);
  static const primaryDark = Color(0xFF005E63);
  static const ink = Color(0xFF1F3A3D);
  static const inkMuted = Color(0xFF536D72);
  static const canvas = Color(0xFFF4FBFB);
  static const surface = Colors.white;
  static const line = Color(0xFFB9DDE0);

  /// Light enough that [primary] text on it keeps 4.5:1 contrast.
  static const soft = Color(0xFFE9F6F7);

  /// Outline of a control people type in or choose from. At least 3:1 on
  /// white and canvas; [line] is only for panels and dividers.
  static const control = Color(0xFF6B8F94);
  static const softLine = Color(0xFFCCE5E7);
  static const navigation = Color(0xFFEAF7F8);
  static const info = Color(0xFF4E6786);
  static const infoSoft = Color(0xFFEDF2F8);
  static const warning = Color(0xFF8A5A00);
  static const warningSoft = Color(0xFFFFF4DE);
  static const danger = Color(0xFF9E2A2B);
  static const dangerSoft = Color(0xFFFBECEC);

  /// Allergy alerts have their own Figma tone, apart from errors.
  static const allergy = Color(0xFFA45443);
  static const allergySoft = Color(0xFFFAEEE8);
  static const allergyLine = Color(0xFFEEDDD5);
  static const inverse = Colors.white;

  /// Tint behind a row or icon that has keyboard focus.
  static const focus = Color(0x40007C83);

  /// A switch that can't be changed: quieter than a live one, still visible.
  static const switchLocked = Color(0xFF7F9A9E);
}

abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

abstract final class AppRadius {
  static const double xs = 5;
  static const double sm = 8;
  static const double md = 8;
  static const double lg = 12;

  /// Large feature panels, such as the sign-in welcome.
  static const double xl = 20;

  /// Fully rounded ends.
  static const double pill = 999;
}

/// Every text size in the app. Pick the nearest one instead of a new number.
abstract final class AppFontSize {
  static const double micro = 10;
  static const double caption = 11;
  static const double label = 12;
  static const double body = 13;
  static const double bodyLarge = 14;
  static const double title = 16;
  static const double titleLarge = 18;
  static const double section = 20;
  static const double pageCompact = 22;
  static const double subheading = 24;
  static const double headline = 26;
  static const double page = 30;
  static const double display = 36;
}

abstract final class AppBreakpoints {
  static const double compact = 600;
  static const double medium = 960;
  static const double expanded = 1200;

  static EdgeInsets pagePadding(double width) => EdgeInsets.symmetric(
    horizontal: width < compact
        ? 16
        : width < expanded
        ? 24
        : 32,
    vertical: width < compact ? 16 : 32,
  );
}

abstract final class AppTheme {
  /// Material 3 "compact" window (phones, < 600 dp): tighter bars, inputs,
  /// tables and dialogs so more of each screen fits without losing the 48 dp
  /// touch targets. Medium and larger windows keep the Figma desktop sizes.
  static ThemeData compact(ThemeData base) {
    final text = base.textTheme;
    final input = base.inputDecorationTheme;
    return base.copyWith(
      appBarTheme: base.appBarTheme.copyWith(toolbarHeight: 56),
      inputDecorationTheme: input.copyWith(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
      ),
      dataTableTheme: base.dataTableTheme.copyWith(
        dataRowMinHeight: 52,
        dataRowMaxHeight: 68,
        horizontalMargin: 12,
        columnSpacing: 12,
      ),
      dialogTheme: base.dialogTheme.copyWith(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      ),
      listTileTheme: base.listTileTheme.copyWith(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(
          fontSize: AppFontSize.pageCompact,
        ),
        headlineSmall: text.headlineSmall?.copyWith(
          fontSize: AppFontSize.section,
        ),
        titleLarge: text.titleLarge?.copyWith(fontSize: AppFontSize.titleLarge),
      ),
    );
  }

  static ThemeData forLocale(Locale locale) {
    final base = light;
    final textTheme = base.textTheme.apply(
      fontFamily: AppTypography.family(locale),
    );
    TextStyle? readable(TextStyle? style) => style?.copyWith(
      height: 1.5,
      leadingDistribution: TextLeadingDistribution.even,
      fontFamilyFallback: AppTypography.fallback,
    );
    final button = readable(
      textTheme.labelLarge,
    )?.copyWith(fontSize: AppFontSize.label, fontWeight: FontWeight.w600);
    ButtonStyle withText(ButtonStyle? style) => (style ?? const ButtonStyle())
        .copyWith(textStyle: WidgetStatePropertyAll(button));
    TextStyle? family(TextStyle? style) => style?.copyWith(
      fontFamily: AppTypography.family(locale),
      fontFamilyFallback: AppTypography.fallback,
    );
    return base.copyWith(
      chipTheme: base.chipTheme.copyWith(
        labelStyle: family(base.chipTheme.labelStyle),
      ),
      dataTableTheme: base.dataTableTheme.copyWith(
        headingTextStyle: family(base.dataTableTheme.headingTextStyle),
        dataTextStyle: family(base.dataTableTheme.dataTextStyle),
      ),
      appBarTheme: base.appBarTheme.copyWith(
        titleTextStyle: family(base.appBarTheme.titleTextStyle),
      ),
      snackBarTheme: base.snackBarTheme.copyWith(
        contentTextStyle: family(base.snackBarTheme.contentTextStyle),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: withText(base.filledButtonTheme.style),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: withText(base.outlinedButtonTheme.style),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: withText(base.elevatedButtonTheme.style),
      ),
      textButtonTheme: TextButtonThemeData(
        style: withText(base.textButtonTheme.style),
      ),
      textTheme: textTheme.copyWith(
        displayLarge: readable(textTheme.displayLarge),
        displayMedium: readable(textTheme.displayMedium),
        displaySmall: readable(textTheme.displaySmall),
        headlineLarge: readable(textTheme.headlineLarge),
        // Figma page titles: 30/600 ink; section titles 24/600.
        headlineMedium: readable(
          textTheme.headlineMedium?.copyWith(
            fontSize: AppFontSize.page,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        headlineSmall: readable(
          textTheme.headlineSmall?.copyWith(
            fontSize: AppFontSize.headline,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        titleLarge: readable(textTheme.titleLarge),
        titleMedium: readable(textTheme.titleMedium),
        titleSmall: readable(textTheme.titleSmall),
        bodyLarge: readable(textTheme.bodyLarge),
        bodyMedium: readable(textTheme.bodyMedium),
        bodySmall: readable(textTheme.bodySmall),
        labelLarge: readable(textTheme.labelLarge),
        labelMedium: readable(textTheme.labelMedium),
        labelSmall: readable(textTheme.labelSmall),
      ),
    );
  }

  /// A ring around the button that has keyboard focus.
  static ButtonStyle _focusRing(ButtonStyle style) => style.copyWith(
    side: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused)
          ? const BorderSide(color: AppColors.ink, width: 2)
          : style.side?.resolve(states),
    ),
  );

  /// Material draws an "off" switch in the outline colour, and ours is the pale
  /// panel line, so the switch disappeared on white. Off is a dark outlined
  /// track, on is solid teal, and a locked switch still shows which one it is.
  static final _switchTheme = SwitchThemeData(
    thumbColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.selected)
          ? AppColors.inverse
          : states.contains(WidgetState.disabled)
          ? AppColors.switchLocked
          : AppColors.inkMuted,
    ),
    trackColor: WidgetStateProperty.resolveWith(
      (states) => !states.contains(WidgetState.selected)
          ? AppColors.surface
          : states.contains(WidgetState.disabled)
          ? AppColors.switchLocked
          : AppColors.primary,
    ),
    trackOutlineColor: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.selected)
          ? Colors.transparent
          : states.contains(WidgetState.disabled)
          ? AppColors.switchLocked
          : AppColors.inkMuted,
    ),
  );

  static ThemeData get light {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          brightness: Brightness.light,
        ).copyWith(
          primary: AppColors.primary,
          onPrimary: AppColors.inverse,
          secondary: AppColors.primaryDark,
          onSecondary: AppColors.inverse,
          surface: AppColors.surface,
          onSurface: AppColors.ink,
          outline: AppColors.line,
          error: AppColors.danger,
        );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: const BorderSide(color: AppColors.control),
    );
    return ThemeData(
      // Rows, links and icon buttons reached with the keyboard.
      focusColor: AppColors.focus,
      colorScheme: scheme,
      useMaterial3: true,
      fontFamily: 'Inter',
      fontFamilyFallback: AppTypography.fallback.toList(),
      scaffoldBackgroundColor: AppColors.canvas,
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.canvas,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 72,
        titleTextStyle: TextStyle(
          color: AppColors.ink,
          fontSize: AppFontSize.title,
          fontWeight: FontWeight.w600,
        ),
        shape: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      cardTheme: const CardThemeData(
        elevation: 0,
        color: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: AppColors.line),
          borderRadius: BorderRadius.all(Radius.circular(AppRadius.lg)),
        ),
      ),
      dividerTheme: const DividerThemeData(color: AppColors.line, thickness: 1),
      inputDecorationTheme: InputDecorationTheme(
        errorMaxLines: 3,
        prefixIconColor: AppColors.primary,
        filled: true,
        fillColor: AppColors.surface,
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: const BorderSide(color: AppColors.primary, width: 2),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: _focusRing(
          FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.inverse,
            minimumSize: const Size(44, 42),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: _focusRing(
          OutlinedButton.styleFrom(
            foregroundColor: AppColors.ink,
            backgroundColor: AppColors.surface,
            side: const BorderSide(color: AppColors.line),
            minimumSize: const Size(44, 42),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
        ),
      ),
      navigationRailTheme: const NavigationRailThemeData(
        backgroundColor: AppColors.navigation,
        indicatorColor: AppColors.primary,
        selectedIconTheme: IconThemeData(color: AppColors.inverse),
      ),
      navigationDrawerTheme: NavigationDrawerThemeData(
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            color: states.contains(WidgetState.selected)
                ? AppColors.inverse
                : AppColors.ink,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? AppColors.inverse
                : AppColors.inkMuted,
          ),
        ),
        backgroundColor: AppColors.navigation,
        indicatorColor: AppColors.primary,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: _focusRing(
          ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            elevation: 0,
            minimumSize: const Size(48, 42),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: _focusRing(
          TextButton.styleFrom(
            foregroundColor: AppColors.primary,
            minimumSize: const Size(48, 42),
          ),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 2,
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadius.lg)),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.lg),
          ),
        ),
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: const WidgetStatePropertyAll(AppColors.canvas),
        headingTextStyle: const TextStyle(
          color: AppColors.inkMuted,
          fontSize: AppFontSize.micro,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
        ),
        dataTextStyle: const TextStyle(
          color: AppColors.inkMuted,
          fontSize: AppFontSize.label,
        ),
        dataRowMinHeight: 66,
        dataRowMaxHeight: 80,
        dividerThickness: 1,
        horizontalMargin: 14,
        columnSpacing: 16,
      ),
      switchTheme: _switchTheme,
      tabBarTheme: const TabBarThemeData(
        labelColor: AppColors.primary,
        unselectedLabelColor: AppColors.inkMuted,
        indicatorColor: AppColors.primary,
        dividerColor: AppColors.line,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.ink,
        behavior: SnackBarBehavior.floating,
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
      ),
      // The seed colours gave the clock a cyan and lavender of its own.
      timePickerTheme: TimePickerThemeData(
        backgroundColor: AppColors.surface,
        dialBackgroundColor: AppColors.soft,
        hourMinuteColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.softLine
              : AppColors.soft,
        ),
        hourMinuteTextColor: AppColors.ink,
        dayPeriodColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.softLine
              : AppColors.surface,
        ),
        dayPeriodTextColor: AppColors.ink,
        dayPeriodBorderSide: const BorderSide(color: AppColors.control),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: AppColors.primary,
        textColor: AppColors.ink,
      ),
      chipTheme: const ChipThemeData(
        backgroundColor: AppColors.canvas,
        selectedColor: AppColors.soft,
        labelStyle: TextStyle(
          color: AppColors.ink,
          fontSize: AppFontSize.caption,
          fontWeight: FontWeight.w500,
        ),
        side: BorderSide(color: AppColors.line),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(AppRadius.xs)),
        ),
      ),
    );
  }
}

/// Applies [AppTheme.compact] below the Material 3 compact breakpoint, so every
/// route, dialog and sheet under it gets the phone sizes.
class AdaptiveTheme extends StatelessWidget {
  const AdaptiveTheme({super.key, required this.child});

  final Widget child;

  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).width < AppBreakpoints.compact;

  @override
  Widget build(BuildContext context) {
    if (!isCompact(context)) return child;
    return Theme(data: AppTheme.compact(Theme.of(context)), child: child);
  }
}
