import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// AroundU Design System — Refined, Human-Crafted Modern Dark Theme
///
/// Built on a disciplined zinc/obsidian neutral foundation with restrained accents,
/// intentional typography hierarchy, cohesive border radii, and purposeful micro-interactions.
class AppTheme {
  AppTheme._();

  // ── Color Tokens ────────────────────────────────────────────────
  /// Canvas base — deep obsidian zinc
  static const Color black = Color(0xFF09090B);
  /// Pure black for media scrims and camera viewports
  static const Color pureBlack = Color(0xFF000000);
  /// High-contrast primary foreground
  static const Color white = Color(0xFFFFFFFF);
  /// Elevated surface (cards, sheets, sidebars)
  static const Color offBlack = Color(0xFF111114);
  /// Component surface (tiles, active items, toolbars)
  static const Color darkGray = Color(0xFF18181C);
  /// Interactive surface (inputs, chips, segmented tabs)
  static const Color mediumGray = Color(0xFF222228);
  /// Hover & pressed overlay surface
  static const Color subtleGray = Color(0xFF2C2C34);
  /// Standard hairline structural border
  static const Color borderGray = Color(0xFF27272F);
  /// Lighter subtle border for interactive elements
  static const Color borderLight = Color(0xFF383844);

  // Typography Tokens
  /// High-priority primary text
  static const Color textPrimary = Color(0xFFFAFAFA);
  /// Body and secondary text — clean, readable neutral
  static const Color textSecondary = Color(0xFFA1A1AA);
  /// Metadata, captions, disabled text
  static const Color textTertiary = Color(0xFF71717A);
  /// Shimmer base
  static const Color shimmer = Color(0xFF16161A);
  /// High-contrast secondary accent
  static const Color accentWhite = Color(0xFFEDEDED);

  // Functional Status Colors (Used strictly for functional meaning)
  /// Meaningful like, match, or favorite action
  static const Color heartRed = Color(0xFFFF3B56);
  /// Destructive action or critical error
  static const Color errorRed = Color(0xFFEF4444);
  /// Active/Online status indicator
  static const Color activeGreen = Color(0xFF22C55E);
  /// Informational status
  static const Color infoBlue = Color(0xFF38BDF8);
  /// Attention/Warning (e.g. ghost mode active)
  static const Color warningAmber = Color(0xFFF59E0B);

  // ── Color Scheme ─────────────────────────────────────────────────
  static const ColorScheme colorScheme = ColorScheme.dark(
    primary: white,
    onPrimary: black,
    secondary: accentWhite,
    onSecondary: black,
    surface: offBlack,
    onSurface: textPrimary,
    surfaceContainerHighest: mediumGray,
    outline: borderGray,
    outlineVariant: borderLight,
    error: errorRed,
    onError: white,
  );

  // ── Spacing Tokens ───────────────────────────────────────────────
  static const double space2 = 2;
  static const double space4 = 4;
  static const double space8 = 8;
  static const double space12 = 12;
  static const double space16 = 16;
  static const double space20 = 20;
  static const double space24 = 24;
  static const double space32 = 32;
  static const double space40 = 40;
  static const double space48 = 48;

  // ── Radii Tokens ─────────────────────────────────────────────────
  static const double radiusXs = 6;
  static const double radiusSm = 10;
  static const double radiusMd = 14;
  static const double radiusLg = 16;
  static const double radiusXl = 20;
  static const double radiusSheet = 24;
  static const double radiusFull = 999;

  // ── Text Theme (Google Fonts — Inter) ────────────────────────────
  static TextTheme get _textTheme {
    return GoogleFonts.interTextTheme(
      const TextTheme(
        displayLarge: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.9,
          height: 1.2,
          color: textPrimary,
        ),
        displayMedium: TextStyle(
          fontSize: 26,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.7,
          height: 1.25,
          color: textPrimary,
        ),
        displaySmall: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
          height: 1.3,
          color: textPrimary,
        ),
        headlineLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          height: 1.3,
          color: textPrimary,
        ),
        headlineMedium: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
          height: 1.35,
          color: textPrimary,
        ),
        headlineSmall: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          height: 1.4,
          color: textPrimary,
        ),
        titleLarge: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: textPrimary,
        ),
        titleMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
          color: textPrimary,
        ),
        titleSmall: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.0,
          color: textPrimary,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          height: 1.5,
          letterSpacing: -0.1,
          color: textPrimary,
        ),
        bodyMedium: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w400,
          height: 1.45,
          color: textPrimary,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w400,
          height: 1.4,
          color: textSecondary,
        ),
        labelLarge: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
          color: textPrimary,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.1,
          color: textSecondary,
        ),
        labelSmall: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2,
          color: textSecondary,
        ),
      ),
    );
  }

  // ── Full ThemeData ────────────────────────────────────────────────
  static ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: GoogleFonts.inter().fontFamily,
      colorScheme: colorScheme,
      textTheme: _textTheme,
      scaffoldBackgroundColor: black,

      // ── App Bar ────────────────────────────────────────────────
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: const IconThemeData(color: white, size: 20),
        titleTextStyle: GoogleFonts.inter(
          color: white,
          fontSize: 17,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),

      // ── Card ───────────────────────────────────────────────────
      cardTheme: CardThemeData(
        color: darkGray,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLg),
          side: const BorderSide(color: borderGray, width: 0.8),
        ),
        margin: EdgeInsets.zero,
      ),

      // ── Bottom Navigation Bar ─────────────────────────────────
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: offBlack,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 62,
        indicatorColor: white,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: black, size: 22);
          }
          return const IconThemeData(color: textSecondary, size: 22);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: white,
              letterSpacing: 0.1,
            );
          }
          return GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: textSecondary,
            letterSpacing: 0.1,
          );
        }),
      ),

      // ── Filled Button ─────────────────────────────────────────
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: white,
          foregroundColor: black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 22),
          textStyle: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),

      // ── Elevated Button ───────────────────────────────────────
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: white,
          foregroundColor: black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 22),
          textStyle: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),

      // ── Outlined Button ───────────────────────────────────────
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: white,
          backgroundColor: Colors.transparent,
          side: const BorderSide(color: borderGray, width: 1.0),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 22),
          textStyle: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),

      // ── Text Button ───────────────────────────────────────────
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: textSecondary,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
          textStyle: GoogleFonts.inter(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.0,
          ),
        ),
      ),

      // ── Input Decoration ──────────────────────────────────────
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: darkGray,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: const BorderSide(color: borderGray, width: 0.8),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: const BorderSide(color: borderGray, width: 0.8),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: const BorderSide(color: white, width: 1.0),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: const BorderSide(color: errorRed, width: 1.0),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: const BorderSide(color: errorRed, width: 1.2),
        ),
        labelStyle: GoogleFonts.inter(color: textSecondary, fontSize: 13.5),
        hintStyle: GoogleFonts.inter(color: textTertiary, fontSize: 13.5),
        prefixIconColor: textSecondary,
        suffixIconColor: textSecondary,
      ),

      // ── Bottom Sheet ──────────────────────────────────────────
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: offBlack,
        surfaceTintColor: Colors.transparent,
        constraints: BoxConstraints(maxWidth: 640),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radiusSheet)),
        ),
        showDragHandle: false,
      ),

      // ── Dialog ────────────────────────────────────────────────
      dialogTheme: DialogThemeData(
        backgroundColor: offBlack,
        surfaceTintColor: Colors.transparent,
        constraints: const BoxConstraints(maxWidth: 480),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXl),
          side: const BorderSide(color: borderGray, width: 0.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        titleTextStyle: GoogleFonts.inter(
          color: white,
          fontSize: 17,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
        contentTextStyle: GoogleFonts.inter(
          color: textSecondary,
          fontSize: 13.5,
          height: 1.5,
        ),
      ),

      // ── Popup Menu ────────────────────────────────────────────
      popupMenuTheme: PopupMenuThemeData(
        color: darkGray,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: borderGray, width: 0.8),
        ),
        textStyle: GoogleFonts.inter(
          color: white,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
      ),

      // ── Snackbar ──────────────────────────────────────────────
      snackBarTheme: SnackBarThemeData(
        backgroundColor: darkGray,
        contentTextStyle: GoogleFonts.inter(
          color: white,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: borderGray, width: 0.8),
        ),
        elevation: 6,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),

      // ── Chip ──────────────────────────────────────────────────
      chipTheme: ChipThemeData(
        backgroundColor: darkGray,
        selectedColor: white,
        disabledColor: darkGray,
        labelStyle: GoogleFonts.inter(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: textSecondary,
        ),
        secondaryLabelStyle: GoogleFonts.inter(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: black,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          side: const BorderSide(color: borderGray, width: 0.8),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),

      // ── Divider ───────────────────────────────────────────────
      dividerTheme: const DividerThemeData(
        color: borderGray,
        thickness: 0.8,
        space: 0,
      ),

      // ── Switch ────────────────────────────────────────────────
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return white;
          return textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return white.withValues(alpha: 0.3);
          }
          return borderGray;
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),

      // ── Slider ────────────────────────────────────────────────
      sliderTheme: SliderThemeData(
        activeTrackColor: white,
        inactiveTrackColor: borderGray,
        thumbColor: white,
        overlayColor: white.withValues(alpha: 0.1),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        trackHeight: 3.0,
        showValueIndicator: ShowValueIndicator.never,
      ),

      // ── Progress Indicator ────────────────────────────────────
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: white,
        strokeWidth: 2.2,
      ),

      // ── Tab Bar ───────────────────────────────────────────────
      tabBarTheme: TabBarThemeData(
        labelColor: white,
        unselectedLabelColor: textSecondary,
        indicatorColor: white,
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: borderGray,
        labelStyle: GoogleFonts.inter(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: GoogleFonts.inter(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
      ),

      // ── Desktop Scrollbar Theme ───────────────────────────────
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged)) {
            return white.withValues(alpha: 0.35);
          }
          return white.withValues(alpha: 0.18);
        }),
        trackColor: WidgetStateProperty.all(Colors.transparent),
        thickness: WidgetStateProperty.all(5.0),
        radius: const Radius.circular(radiusFull),
        crossAxisMargin: 2,
        mainAxisMargin: 2,
        thumbVisibility: WidgetStateProperty.all(false),
      ),
    );
  }
}

/// Shared decoration helpers adhering to the design system tokens
class AppDecorations {
  AppDecorations._();

  /// Standard solid card container decoration
  static BoxDecoration card({double borderRadius = AppTheme.radiusLg}) => BoxDecoration(
    color: AppTheme.darkGray,
    borderRadius: BorderRadius.circular(borderRadius),
    border: Border.all(color: AppTheme.borderGray, width: 0.8),
  );

  /// Elevated surface container (e.g. secondary sections, modal content)
  static BoxDecoration elevatedSurface({double borderRadius = AppTheme.radiusMd}) => BoxDecoration(
    color: AppTheme.mediumGray,
    borderRadius: BorderRadius.circular(borderRadius),
    border: Border.all(color: AppTheme.borderGray, width: 0.8),
  );

  /// Subtly bordered outline container
  static BoxDecoration outline({double borderRadius = AppTheme.radiusMd}) => BoxDecoration(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(borderRadius),
    border: Border.all(color: AppTheme.borderGray, width: 0.8),
  );

  /// Standard drag handle for bottom sheets
  static Widget dragHandle() => Center(
    child: Container(
      margin: const EdgeInsets.only(top: 10, bottom: 18),
      height: 4,
      width: 36,
      decoration: BoxDecoration(
        color: AppTheme.subtleGray,
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
      ),
    ),
  );

  /// Standard bottom sheet container decoration
  static BoxDecoration bottomSheet() => const BoxDecoration(
    color: AppTheme.offBlack,
    borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.radiusSheet)),
    border: Border(top: BorderSide(color: AppTheme.borderGray, width: 0.8)),
  );

  /// Standard input decoration matching the unified design system
  static InputDecoration input({
    String? label,
    String? hint,
    Widget? prefixIcon,
    Widget? suffixIcon,
  }) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: prefixIcon,
        suffixIcon: suffixIcon,
        filled: true,
        fillColor: AppTheme.darkGray,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          borderSide: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          borderSide: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          borderSide: const BorderSide(color: Colors.white, width: 1.0),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          borderSide: const BorderSide(color: AppTheme.heartRed, width: 0.8),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          borderSide: const BorderSide(color: AppTheme.heartRed, width: 1.0),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      );
}

/// Standardized button styles establishing clear visual hierarchy across all screens
class AppButtons {
  AppButtons._();

  /// Primary action button style (High contrast pure white fill, black text)
  static ButtonStyle primary({
    double borderRadius = AppTheme.radiusMd,
    EdgeInsetsGeometry? padding,
    double fontSize = 13.5,
  }) =>
      FilledButton.styleFrom(
        backgroundColor: AppTheme.white,
        foregroundColor: AppTheme.black,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        padding: padding ?? const EdgeInsets.symmetric(vertical: 13, horizontal: 18),
        textStyle: GoogleFonts.inter(
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      );

  /// Secondary action button style (Dark surface fill with hairline border)
  static ButtonStyle secondary({
    double borderRadius = AppTheme.radiusMd,
    EdgeInsetsGeometry? padding,
    double fontSize = 13.5,
  }) =>
      OutlinedButton.styleFrom(
        backgroundColor: AppTheme.darkGray,
        foregroundColor: AppTheme.white,
        side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        padding: padding ?? const EdgeInsets.symmetric(vertical: 13, horizontal: 18),
        textStyle: GoogleFonts.inter(
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      );

  /// Ghost/Tertiary button style (Clean transparent with white/muted text)
  static ButtonStyle ghost({
    double borderRadius = AppTheme.radiusMd,
    EdgeInsetsGeometry? padding,
    double fontSize = 13.5,
  }) =>
      TextButton.styleFrom(
        foregroundColor: AppTheme.textSecondary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        padding: padding ?? const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
        textStyle: GoogleFonts.inter(
          fontSize: fontSize,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.0,
        ),
      );

  /// Destructive action button style (Muted red outline, clear feedback)
  static ButtonStyle destructive({
    double borderRadius = AppTheme.radiusMd,
    EdgeInsetsGeometry? padding,
    double fontSize = 13.5,
  }) =>
      FilledButton.styleFrom(
        backgroundColor: AppTheme.errorRed,
        foregroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(borderRadius),
        ),
        padding: padding ?? const EdgeInsets.symmetric(vertical: 13, horizontal: 18),
        textStyle: GoogleFonts.inter(
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      );
}

/// Standardized dialog helpers for consistent modal popups across the app
class AppDialogs {
  AppDialogs._();

  /// Displays a consistent, modern confirmation dialog matching the app's refined theme.
  static Future<bool?> showConfirmDialog({
    required BuildContext context,
    required String title,
    required String content,
    String cancelText = 'Cancel',
    String confirmText = 'Confirm',
    bool isDestructive = false,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.offBlack,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusXl),
          side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        title: Text(
          title,
          style: GoogleFonts.inter(
            fontWeight: FontWeight.w700,
            color: isDestructive ? AppTheme.errorRed : Colors.white,
            fontSize: 17,
            letterSpacing: -0.2,
          ),
        ),
        content: Text(
          content,
          style: GoogleFonts.inter(
            color: AppTheme.textSecondary,
            fontSize: 13.5,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              cancelText,
              style: GoogleFonts.inter(
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
                fontSize: 13.5,
              ),
            ),
          ),
          FilledButton(
            style: isDestructive
                ? AppButtons.destructive(borderRadius: AppTheme.radiusMd)
                : AppButtons.primary(borderRadius: AppTheme.radiusMd),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              confirmText,
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Displays a consistent info/alert modal dialog with an OK/Got It button.
  static Future<void> showInfoDialog(
    BuildContext context, {
    required String title,
    required String message,
    String buttonText = 'Got It',
    IconData? icon,
    Color? iconColor,
    bool barrierDismissible = true,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.offBlack,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusXl),
          side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        title: icon != null
            ? Row(
                children: [
                  Icon(icon, color: iconColor ?? Colors.white, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        fontSize: 17,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                ],
              )
            : Text(
                title,
                style: GoogleFonts.inter(
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                  fontSize: 17,
                  letterSpacing: -0.2,
                ),
              ),
        content: Text(
          message,
          style: GoogleFonts.inter(
            color: AppTheme.textSecondary,
            fontSize: 13.5,
            height: 1.5,
          ),
        ),
        actions: [
          FilledButton(
            style: AppButtons.primary(borderRadius: AppTheme.radiusMd),
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              buttonText,
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Standardized user feedback / toast messages with calm, professional styling
class AppFeedback {
  AppFeedback._();

  /// Shows a positive confirmation message.
  static void showSuccess(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(
      context,
      message: message,
      icon: Icons.check_circle_outline_rounded,
      iconColor: AppTheme.activeGreen,
      duration: duration,
    );
  }

  /// Shows an error notification.
  static void showError(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _show(
      context,
      message: message,
      icon: Icons.error_outline_rounded,
      iconColor: AppTheme.errorRed,
      duration: duration,
    );
  }

  /// Shows an informational notice.
  static void showInfo(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(
      context,
      message: message,
      icon: Icons.info_outline_rounded,
      iconColor: AppTheme.textSecondary,
      duration: duration,
    );
  }

  /// Shows a like / match notification with heart accent.
  static void showLike(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(
      context,
      message: message,
      icon: Icons.favorite_rounded,
      iconColor: AppTheme.heartRed,
      duration: duration,
    );
  }

  static void _show(
    BuildContext context, {
    required String message,
    required IconData icon,
    required Color iconColor,
    required Duration duration,
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    final isWide = MediaQuery.sizeOf(context).width >= 600;
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(icon, color: iconColor, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontWeight: FontWeight.w500,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: AppTheme.darkGray,
        elevation: 4,
        behavior: SnackBarBehavior.floating,
        width: isWide ? 420 : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          side: const BorderSide(color: AppTheme.borderGray, width: 0.8),
        ),
        margin: isWide
            ? null
            : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        duration: duration,
      ),
    );
  }
}
