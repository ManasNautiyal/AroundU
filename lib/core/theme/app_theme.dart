import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

/// Page transitions: native push on phones, instant swap on web and desktop.
const PageTransitionsTheme appPageTransitionsTheme = PageTransitionsTheme(
  builders: {
    TargetPlatform.android: kIsWeb
        ? _NoPageTransitionsBuilder()
        : ZoomPageTransitionsBuilder(),
    TargetPlatform.iOS: kIsWeb
        ? _NoPageTransitionsBuilder()
        : ZoomPageTransitionsBuilder(),
    TargetPlatform.macOS: _NoPageTransitionsBuilder(),
    TargetPlatform.windows: _NoPageTransitionsBuilder(),
    TargetPlatform.linux: _NoPageTransitionsBuilder(),
    TargetPlatform.fuchsia: _NoPageTransitionsBuilder(),
  },
);

class _NoPageTransitionsBuilder extends PageTransitionsBuilder {
  const _NoPageTransitionsBuilder();

  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

/// AroundU Design System Obsidian Zinc + Forui Component Foundation
///
/// Built on a disciplined obsidian/zinc dark surface hierarchy with crisp hairline
/// borders, bundled Epilogue typography, restrained functional accents, and Forui 0.28+
/// adaptive touch/desktop styles.
class AppTheme {
  AppTheme._();

  // ── Color Tokens (Dark) ────────────────────────────────────────────────
  /// Canvas base deep obsidian zinc
  static const Color black = Color(0xFF09090B);

  /// Pure black for media scrims and camera viewports
  static const Color pureBlack = Color(0xFF000000);

  /// Highcontrast primary foreground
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

  // Typography Tokens (Dark)
  /// High-priority primary text
  static const Color textPrimary = Color(0xFFFAFAFA);

  /// Body and secondary text clean readable neutral (zinc-300 for better contrast)
  static const Color textSecondary = Color(0xFFD4D4D8);

  /// Metadata, captions, disabled text (zinc-400 for better contrast)
  static const Color textTertiary = Color(0xFFA1A1AA);

  /// Shimmer base
  static const Color shimmer = Color(0xFF16161A);

  /// Highcontrast secondary accent
  static const Color accentWhite = Color(0xFFEDEDED);

  // ── Color Tokens (Light) ───────────────────────────────────────────────
  /// Light theme canvas background #EEF3F5
  static const Color lightBackground = Color(0xFFEEF3F5);

  /// Light theme surface (cards, sheets)
  static const Color lightSurface = Color(0xFFFFFFFF);

  /// Light theme elevated surface
  static const Color lightSurfaceElevated = Color(0xFFF8FAFC);

  /// Light theme component surface
  static const Color lightSurfaceComponent = Color(0xFFF1F5F9);

  /// Light theme hover/pressed surface
  static const Color lightSurfaceHover = Color(0xFFE2E8F0);

  /// Light theme border
  static const Color lightBorder = Color(0xFFCBD5E1);

  /// Light theme border lighter
  static const Color lightBorderLight = Color(0xFFE2E8F0);

  // Typography Tokens (Light)
  /// Light theme primary text
  static const Color lightTextPrimary = Color(0xFF0F172A);

  /// Light theme secondary text (slate-600 for good contrast)
  static const Color lightTextSecondary = Color(0xFF475569);

  /// Light theme tertiary text (slate-500 for better contrast on lightBackground)
  static const Color lightTextTertiary = Color(0xFF64748B);

  /// Light theme shimmer
  static const Color lightShimmer = Color(0xFFE2E8F0);

  // Functional Status Colors (Shared)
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

  // ── Typography Helper (Bundled Epilogue) ──────────────────
  /// Fallback families for glyphs missing from Epilogue (emoji, symbols, and
  /// nonLatin scripts in user names/bios). Without these, Flutter Web logs
  /// "Could not find a set of Noto fonts to display all missing characters".
  /// The Noto families are loaded via Google Fonts in web/index.html; the
  /// platform emoji families cover native rendering on mobile/desktop.
  static const List<String> fontFamilyFallback = [
    'Noto Sans',
    'Noto Sans Symbols 2',
    'Noto Color Emoji',
    'Segoe UI Emoji',
    'Apple Color Emoji',
    'Noto Sans Symbols',
    'Segoe UI',
    'Roboto',
  ];

/// Creates a crisp Epilogue [TextStyle] using the bundled Epilogue font asset,
/// avoiding async font-loading flicker and test relayout flakes.
static TextStyle sora({
  double? fontSize,
  FontWeight? fontWeight,
  Color? color,
  double? letterSpacing,
  double? height,
  FontStyle? fontStyle,
  TextDecoration? decoration,
}) =>
  TextStyle(
    fontFamily: 'Epilogue',
    fontFamilyFallback: fontFamilyFallback,
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    letterSpacing: letterSpacing,
    height: height,
    fontStyle: fontStyle,
    decoration: decoration,
  );

  // ── Color Scheme (Dark) ─────────────────────────────────────────────────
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

  // ── Color Scheme (Light) ────────────────────────────────────────────────
  static const ColorScheme lightColorScheme = ColorScheme.light(
    primary: lightTextPrimary,
    onPrimary: lightSurface,
    secondary: lightTextSecondary,
    onSecondary: lightSurface,
    surface: lightSurface,
    onSurface: lightTextPrimary,
    surfaceContainerHighest: lightSurfaceComponent,
    outline: lightBorder,
    outlineVariant: lightBorderLight,
    error: errorRed,
    onError: lightSurface,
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

  // ── Forui Colors & Theme Data (Dark) ────────────────────────────────────
  static final FColors foruiColors = FColors(
    brightness: Brightness.dark,
    systemOverlayStyle: SystemUiOverlayStyle.light,
    barrier: Color(0xA6000000),
    background: black,
    foreground: textPrimary,
    primary: white,
    primaryForeground: black,
    secondary: mediumGray,
    secondaryForeground: textPrimary,
    muted: darkGray,
    mutedForeground: textSecondary,
    destructive: errorRed,
    destructiveForeground: white,
    error: errorRed,
    errorForeground: white,
    card: offBlack,
    border: borderGray,
    hoverLighten: 0.08,
    hoverDarken: 0.05,
  );

  // ── Forui Colors & Theme Data (Light) ───────────────────────────────────
  static final FColors foruiLightColors = FColors(
    brightness: Brightness.light,
    systemOverlayStyle: SystemUiOverlayStyle.dark,
    barrier: Color(0xA6000000),
    background: lightBackground,
    foreground: lightTextPrimary,
    primary: lightTextPrimary,
    primaryForeground: lightSurface,
    secondary: lightSurfaceComponent,
    secondaryForeground: lightTextPrimary,
    muted: lightSurfaceElevated,
    mutedForeground: lightTextSecondary,
    destructive: errorRed,
    destructiveForeground: lightSurface,
    error: errorRed,
    errorForeground: lightSurface,
    card: lightSurface,
    border: lightBorder,
    hoverLighten: 0.05,
    hoverDarken: 0.08,
  );

  static const FBorderRadius _foruiBorderRadius = FBorderRadius(
    xs2: BorderRadius.all(Radius.circular(4)),
    xs: BorderRadius.all(Radius.circular(radiusXs)),
    sm: BorderRadius.all(Radius.circular(radiusSm)),
    md: BorderRadius.all(Radius.circular(radiusMd)),
    lg: BorderRadius.all(Radius.circular(radiusLg)),
    xl: BorderRadius.all(Radius.circular(radiusXl)),
    xl2: BorderRadius.all(Radius.circular(radiusSheet)),
    xl3: BorderRadius.all(Radius.circular(28)),
    pill: BorderRadius.all(Radius.circular(radiusFull)),
  );

  static FIcons get _foruiIcons => const FIcons.lucide();

  static FThemeData _buildForuiTheme({required bool touch}) {
    // FTypography.inherit has no fallback parameter; build the typeface
    // directly so every Forui text style carries the Noto/emoji fallback.
    final typeface = FTypeface(
      fontFamily: 'Epilogue',
      fontFamilyFallback: fontFamilyFallback,
    );
    final baseTypography = FTypography(display: typeface, body: typeface);
    final typography = touch
        ? baseTypography.copyWith(
            body: baseTypography.body.copyWith(
              sm: baseTypography.body.sm.copyWith(fontSize: 12.5),
              md: baseTypography.body.md.copyWith(fontSize: 13.5),
            ),
          )
        : baseTypography;
    final style = FStyle.inherit(
      colors: foruiColors,
      typography: typography,
      touch: touch,
    ).copyWith(
      borderRadius: _foruiBorderRadius,
      borderWidth: 0.9,
      pagePadding: EdgeInsetsDelta.value(
        const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      ),
      focusedOutlineStyle: FFocusedOutlineStyle(
        color: white,
        borderRadius: _foruiBorderRadius.md,
        width: 1.4,
      ),
    );

    final base = FThemeData(
      debugLabel: touch ? 'AroundU Dark Touch' : 'AroundU Dark Desktop',
      colors: foruiColors,
      typography: typography,
      icons: _foruiIcons,
      style: style,
      touch: touch,
    );

    return base.copyWith(
      cardStyle: base.cardStyle.copyWith(
        decoration: DecorationDelta.value(
          ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              side: const BorderSide(color: borderGray, width: 0.9),
              borderRadius: _foruiBorderRadius.lg,
            ),
            color: Colors.transparent,
          ),
        ),
        padding: EdgeInsetsGeometryDelta.value(const EdgeInsets.all(16)),
      ),
      dialogStyle: base.dialogStyle.copyWith(
        decoration: DecorationDelta.value(
          ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              side: const BorderSide(color: borderGray, width: 0.9),
              borderRadius: _foruiBorderRadius.xl,
            ),
            color: offBlack,
          ),
        ),
        insetPadding: EdgeInsetsGeometryDelta.value(
          const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        ),
        titleTextStyle: TextStyleDelta.value(
          sora(
            color: textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w600,
            height: 1.25,
          ),
        ),
        bodyTextStyle: TextStyleDelta.value(
          sora(
            color: textSecondary,
            fontSize: 13.5,
            height: 1.5,
          ),
        ),
      ),
      toasterStyle: base.toasterStyle.copyWith(
        toastAlignment: touch ? FToastAlignment.topCenter : FToastAlignment.bottomEnd,
        padding: EdgeInsetsGeometryDelta.value(
          const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        ),
      ),
      bottomNavigationBarStyle: base.bottomNavigationBarStyle.copyWith(
        decoration: DecorationDelta.value(
          const BoxDecoration(
            color: black,
            border: Border(top: BorderSide(color: borderGray, width: 0.8)),
          ),
        ),
        padding: EdgeInsetsGeometryDelta.value(
          const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        ),
      ),
      sidebarStyle: base.sidebarStyle.copyWith(
        decoration: DecorationDelta.value(
          const BoxDecoration(
            color: offBlack,
            border: Border(right: BorderSide(color: borderGray, width: 0.8)),
          ),
        ),
      ),
      textFieldStyles: .delta([
        .all(.delta(color: .delta([.all(Colors.transparent)]))),
      ]),
      switchStyle: base.switchStyle.copyWith(
        trackColor: FVariants(
          mediumGray,
          variants: {
            [FSwitchVariant.selected]: activeGreen,
            [FSwitchVariant.disabled]: darkGray,
          },
        ),
        thumbColor: FVariants.all(white),
      ),
    );
  }

  static FThemeData _buildForuiLightTheme({required bool touch}) {
    final typeface = FTypeface(
      fontFamily: 'Epilogue',
      fontFamilyFallback: fontFamilyFallback,
    );
    final baseTypography = FTypography(display: typeface, body: typeface);
    final typography = touch
        ? baseTypography.copyWith(
            body: baseTypography.body.copyWith(
              sm: baseTypography.body.sm.copyWith(fontSize: 12.5),
              md: baseTypography.body.md.copyWith(fontSize: 13.5),
            ),
          )
        : baseTypography;
    final style = FStyle.inherit(
      colors: foruiLightColors,
      typography: typography,
      touch: touch,
    ).copyWith(
      borderRadius: _foruiBorderRadius,
      borderWidth: 0.9,
      pagePadding: EdgeInsetsDelta.value(
        const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
      ),
      focusedOutlineStyle: FFocusedOutlineStyle(
        color: lightTextPrimary,
        borderRadius: _foruiBorderRadius.md,
        width: 1.4,
      ),
    );

    final base = FThemeData(
      debugLabel: touch ? 'AroundU Light Touch' : 'AroundU Light Desktop',
      colors: foruiLightColors,
      typography: typography,
      icons: _foruiIcons,
      style: style,
      touch: touch,
    );

    return base.copyWith(
      cardStyle: base.cardStyle.copyWith(
        decoration: DecorationDelta.value(
          ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              side: const BorderSide(color: lightBorder, width: 0.9),
              borderRadius: _foruiBorderRadius.lg,
            ),
            color: Colors.transparent,
          ),
        ),
        padding: EdgeInsetsGeometryDelta.value(const EdgeInsets.all(16)),
      ),
      dialogStyle: base.dialogStyle.copyWith(
        decoration: DecorationDelta.value(
          ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              side: const BorderSide(color: lightBorder, width: 0.9),
              borderRadius: _foruiBorderRadius.xl,
            ),
            color: lightSurface,
          ),
        ),
        insetPadding: EdgeInsetsGeometryDelta.value(
          const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        ),
        titleTextStyle: TextStyleDelta.value(
          sora(
            color: lightTextPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w600,
            height: 1.25,
          ),
        ),
        bodyTextStyle: TextStyleDelta.value(
          sora(
            color: lightTextSecondary,
            fontSize: 13.5,
            height: 1.5,
          ),
        ),
      ),
      toasterStyle: base.toasterStyle.copyWith(
        toastAlignment: touch ? FToastAlignment.topCenter : FToastAlignment.bottomEnd,
        padding: EdgeInsetsGeometryDelta.value(
          const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        ),
      ),
      bottomNavigationBarStyle: base.bottomNavigationBarStyle.copyWith(
        decoration: DecorationDelta.value(
          const BoxDecoration(
            color: lightBackground,
            border: Border(top: BorderSide(color: lightBorder, width: 0.8)),
          ),
        ),
        padding: EdgeInsetsGeometryDelta.value(
          const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        ),
      ),
      sidebarStyle: base.sidebarStyle.copyWith(
        decoration: DecorationDelta.value(
          const BoxDecoration(
            color: lightSurface,
            border: Border(right: BorderSide(color: lightBorder, width: 0.8)),
          ),
        ),
      ),
      textFieldStyles: .delta([
        .all(.delta(color: .delta([.all(Colors.transparent)]))),
      ]),
      switchStyle: base.switchStyle.copyWith(
        trackColor: FVariants(
          lightSurfaceComponent,
          variants: {
            [FSwitchVariant.selected]: activeGreen,
            [FSwitchVariant.disabled]: lightSurfaceElevated,
          },
        ),
        thumbColor: FVariants.all(lightTextPrimary),
      ),
    );
  }

  static final FThemeData foruiTouchTheme = _buildForuiTheme(touch: true);
  static final FThemeData foruiDesktopTheme = _buildForuiTheme(touch: false);
  static final FThemeData foruiLightTouchTheme = _buildForuiLightTheme(touch: true);
  static final FThemeData foruiLightDesktopTheme = _buildForuiLightTheme(touch: false);

  /// Viewport width (logical px) at/above which the UI uses the desktop
  /// layout. Matches the `>= 768` checks in the discovery, settings, and
  /// inbox screens. Below this width the app is in its mobile layout.
  static const double desktopBreakpoint = 768;

  /// Whether [context] is on a desktop layout.
  ///
  /// Requires a desktop-width viewport ([desktopBreakpoint] or wider) on a
  /// non-touch platform: desktop browsers (web at desktop width) and the
  /// Windows/macOS/Linux apps qualify, while mobile screens never do
  /// narrow viewports, the Android/iOS apps at any width, and mobile
  /// browsers. Used to gate desktop-only affordances such as the minimal
  /// horizontal scroll buttons; touch layouts scroll by swiping/tapping.
  static bool isDesktopLayout(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < desktopBreakpoint) return false;
    if (kIsWeb) return true;
    final platform = defaultTargetPlatform;
    return platform == TargetPlatform.windows ||
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.linux;
  }

  static final ValueNotifier<FThemeData> _fallbackTouchNotifier =
      ValueNotifier<FThemeData>(foruiTouchTheme);
  static final ValueNotifier<FThemeData> _fallbackDesktopNotifier =
      ValueNotifier<FThemeData>(foruiDesktopTheme);
  static final ValueNotifier<FThemeData> _fallbackLightTouchNotifier =
      ValueNotifier<FThemeData>(foruiLightTouchTheme);
  static final ValueNotifier<FThemeData> _fallbackLightDesktopNotifier =
      ValueNotifier<FThemeData>(foruiLightDesktopTheme);

  /// Selects the appropriate adaptive Forui theme for the current platform/viewport and brightness.
  static FThemeData foruiThemeForPlatform(TargetPlatform platform, {Brightness brightness = Brightness.dark}) {
    final isTouchPlatform =
        !kIsWeb &&
        (platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS ||
            platform == TargetPlatform.fuchsia);
    if (brightness == Brightness.light) {
      return isTouchPlatform ? foruiLightTouchTheme : foruiLightDesktopTheme;
    }
    return isTouchPlatform ? foruiTouchTheme : foruiDesktopTheme;
  }

  /// Captures the nearest [FTheme] or provides a fallback notifier so Forui
  /// dialog/sheet routes and modal barriers always receive [FAccessibilityScope].
  static FCapturedTheme capturedForuiTheme(
    BuildContext context,
    BuildContext navigatorContext, {
    Brightness? brightness,
  }) {
    final hasAccessibility =
        context.findAncestorWidgetOfExactType<FAccessibilityScope>() != null;
    final effectiveBrightness = brightness ?? context.theme.colors.brightness;
    if (hasAccessibility && effectiveBrightness == Brightness.dark) {
      return FTheme.capture(from: context, to: navigatorContext);
    }
    final width = MediaQuery.maybeSizeOf(context)?.width;
    final isTouch = width != null
        ? width < 768
        : (!kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform == TargetPlatform.iOS ||
                defaultTargetPlatform == TargetPlatform.fuchsia));
    if (effectiveBrightness == Brightness.light) {
      return FCapturedTheme(
        theme: isTouch ? _fallbackLightTouchNotifier : _fallbackLightDesktopNotifier,
      );
    }
    return FCapturedTheme(
      theme: isTouch ? _fallbackTouchNotifier : _fallbackDesktopNotifier,
    );
  }

  /// Resolves the best Forui theme for [context], honoring touch vs desktop width and brightness.
  static FThemeData foruiThemeForContext(BuildContext context, {Brightness? brightness}) {
    final width = MediaQuery.maybeSizeOf(context)?.width;
    final effectiveBrightness = brightness ?? Brightness.dark;
    final isTouch = width != null && width < 768;
    final platform = defaultTargetPlatform;
    final isTouchPlatform =
        !kIsWeb &&
        (platform == TargetPlatform.android ||
            platform == TargetPlatform.iOS ||
            platform == TargetPlatform.fuchsia);
    final useTouch = isTouch || (width == null && isTouchPlatform);
    if (effectiveBrightness == Brightness.light) {
      return useTouch ? foruiLightTouchTheme : foruiLightDesktopTheme;
    }
    return useTouch ? foruiTouchTheme : foruiDesktopTheme;
  }

  /// Wraps [child] in [FTheme] (plus [FToaster] and [FTooltipGroup] for full
  /// screens or when [withToaster] is true) only when missing in [context]
  /// (useful inside dialogs, sheets, or standalone widget tests).
  static Widget ensureForuiTheme(
    BuildContext context,
    Widget child, {
    bool? withToaster,
    Brightness? brightness,
  }) {
    final isScreen =
        child is FScaffold ||
        (child is PrimaryScrollController && child.child is FScaffold);
    final needToaster = withToaster ?? isScreen;
    final hasAccessibility =
        context.findAncestorWidgetOfExactType<FAccessibilityScope>() != null;
    final effectiveBrightness = brightness ?? context.theme.colors.brightness;
    final hasCorrectForui =
        hasAccessibility && context.theme.colors.brightness == effectiveBrightness;
    final hasToaster =
        !needToaster || context.findAncestorStateOfType<FToasterState>() != null;
    final hasTooltipGroup =
        !needToaster ||
        context.findAncestorWidgetOfExactType<FTooltipGroup>() != null;
    final hasMaterial =
        !isScreen || context.findAncestorWidgetOfExactType<Material>() != null;

    if (hasCorrectForui && hasToaster && hasTooltipGroup && hasMaterial) {
      return child;
    }

    var wrapped = child;
    if (!hasMaterial) {
      wrapped = Material(type: MaterialType.transparency, child: wrapped);
    }
    if (!hasTooltipGroup) {
      wrapped = FTooltipGroup(child: wrapped);
    }
    if (!hasToaster) {
      wrapped = FToaster(child: wrapped);
    }
    if (!hasCorrectForui) {
      wrapped = FTheme(data: foruiThemeForContext(context, brightness: effectiveBrightness), child: wrapped);
    }
    return wrapped;
  }

  // ── Text Theme (Bundled Epilogue) ───────────────────────────────────
  static TextTheme get _textTheme {
    return TextTheme(
      displayLarge: sora(
        fontSize: 30,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.9,
        height: 1.2,
        color: textPrimary,
      ),
      displayMedium: sora(
        fontSize: 26,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.7,
        height: 1.25,
        color: textPrimary,
      ),
      displaySmall: sora(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.5,
        height: 1.3,
        color: textPrimary,
      ),
      headlineLarge: sora(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        height: 1.3,
        color: textPrimary,
      ),
      headlineMedium: sora(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: textPrimary,
      ),
      headlineSmall: sora(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: textPrimary,
      ),
      titleLarge: sora(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: textPrimary,
      ),
      titleMedium: sora(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: textPrimary,
      ),
      titleSmall: sora(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.0,
        color: textPrimary,
      ),
      bodyLarge: sora(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: textPrimary,
      ),
      bodyMedium: sora(
        fontSize: 13.5,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: textPrimary,
      ),
      bodySmall: sora(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: textSecondary,
      ),
      labelLarge: sora(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        color: textPrimary,
      ),
      labelMedium: sora(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        color: textSecondary,
      ),
      labelSmall: sora(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        color: textSecondary,
      ),
    );
  }

  // ── Full Material ThemeData (Synced with Forui) ──────────────────
  static ThemeData get darkTheme {
    final approx = foruiTouchTheme.toApproximateMaterialTheme();
    return approx.copyWith(
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      textTheme: _textTheme,
      scaffoldBackgroundColor: black,
      splashFactory: NoSplash.splashFactory,
      pageTransitionsTheme: appPageTransitionsTheme,
      textSelectionTheme: TextSelectionThemeData(
        selectionColor: heartRed.withValues(alpha: 0.35),
        selectionHandleColor: heartRed,
        cursorColor: heartRed,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: const IconThemeData(color: white, size: 20),
        titleTextStyle: sora(
          color: white,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
      ),
      cardTheme: CardThemeData(
        color: darkGray,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLg),
          side: const BorderSide(color: borderGray, width: 0.8),
        ),
        margin: EdgeInsets.zero,
      ),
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
            return sora(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: white,
              letterSpacing: 0,
            );
          }
          return sora(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: textSecondary,
            letterSpacing: 0,
          );
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: white,
          foregroundColor: black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 22),
          textStyle: sora(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: white,
          foregroundColor: black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 22),
          textStyle: sora(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: white,
          backgroundColor: Colors.transparent,
          side: const BorderSide(color: borderGray, width: 1.0),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 22),
          textStyle: sora(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: textSecondary,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
          textStyle: sora(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.0,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        fillColor: Colors.transparent,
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
        labelStyle: sora(color: textSecondary, fontSize: 13.5),
        hintStyle: sora(color: textTertiary, fontSize: 13.5),
        prefixIconColor: textSecondary,
        suffixIconColor: textSecondary,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: offBlack,
        surfaceTintColor: Colors.transparent,
        constraints: BoxConstraints(maxWidth: 640),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radiusSheet)),
        ),
        showDragHandle: false,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: offBlack,
        surfaceTintColor: Colors.transparent,
        constraints: const BoxConstraints(maxWidth: 480),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXl),
          side: const BorderSide(color: borderGray, width: 0.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        titleTextStyle: sora(
          color: white,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: sora(
          color: textSecondary,
          fontSize: 13.5,
          height: 1.5,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: darkGray,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: borderGray, width: 0.8),
        ),
        textStyle: sora(
          color: white,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: darkGray,
        contentTextStyle: sora(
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
      chipTheme: ChipThemeData(
        backgroundColor: darkGray,
        selectedColor: white,
        disabledColor: darkGray,
        labelStyle: sora(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: textSecondary,
        ),
        secondaryLabelStyle: sora(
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
      dividerTheme: const DividerThemeData(
        color: borderGray,
        thickness: 0.8,
        space: 0,
      ),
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
      sliderTheme: SliderThemeData(
        activeTrackColor: white,
        inactiveTrackColor: borderGray,
        thumbColor: white,
        overlayColor: white.withValues(alpha: 0.1),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        trackHeight: 3.0,
        showValueIndicator: ShowValueIndicator.never,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: white,
        strokeWidth: 2.2,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: white,
        unselectedLabelColor: textSecondary,
        indicatorColor: white,
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: borderGray,
        labelStyle: sora(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: sora(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
      ),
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

  // ── Light Text Theme (Bundled Epilogue) ─────────────────────────────────
  static TextTheme get _lightTextTheme {
    return TextTheme(
      displayLarge: sora(
        fontSize: 30,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.9,
        height: 1.2,
        color: lightTextPrimary,
      ),
      displayMedium: sora(
        fontSize: 26,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.7,
        height: 1.25,
        color: lightTextPrimary,
      ),
      displaySmall: sora(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.5,
        height: 1.3,
        color: lightTextPrimary,
      ),
      headlineLarge: sora(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        height: 1.3,
        color: lightTextPrimary,
      ),
      headlineMedium: sora(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: lightTextPrimary,
      ),
      headlineSmall: sora(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.4,
        color: lightTextPrimary,
      ),
      titleLarge: sora(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: lightTextPrimary,
      ),
      titleMedium: sora(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: lightTextPrimary,
      ),
      titleSmall: sora(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.0,
        color: lightTextPrimary,
      ),
      bodyLarge: sora(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: lightTextPrimary,
      ),
      bodyMedium: sora(
        fontSize: 13.5,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: lightTextPrimary,
      ),
      bodySmall: sora(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: lightTextSecondary,
      ),
      labelLarge: sora(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        color: lightTextPrimary,
      ),
      labelMedium: sora(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        color: lightTextSecondary,
      ),
      labelSmall: sora(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0,
        color: lightTextSecondary,
      ),
    );
  }

  // ── Full Material ThemeData Light (Synced with Forui) ────────────────
  static ThemeData get lightTheme {
    final approx = foruiLightTouchTheme.toApproximateMaterialTheme();
    return approx.copyWith(
      brightness: Brightness.light,
      colorScheme: lightColorScheme,
      textTheme: _lightTextTheme,
      scaffoldBackgroundColor: lightBackground,
      splashFactory: NoSplash.splashFactory,
      pageTransitionsTheme: appPageTransitionsTheme,
      textSelectionTheme: TextSelectionThemeData(
        selectionColor: heartRed.withValues(alpha: 0.35),
        selectionHandleColor: heartRed,
        cursorColor: heartRed,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        iconTheme: const IconThemeData(color: lightTextPrimary, size: 20),
        titleTextStyle: sora(
          color: lightTextPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
      ),
      cardTheme: CardThemeData(
        color: lightSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusLg),
          side: const BorderSide(color: lightBorder, width: 0.8),
        ),
        margin: EdgeInsets.zero,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: lightBackground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 62,
        indicatorColor: lightTextPrimary,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: lightSurface, size: 22);
          }
          return const IconThemeData(color: lightTextSecondary, size: 22);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return sora(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: lightSurface,
              letterSpacing: 0,
            );
          }
          return sora(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: lightTextSecondary,
            letterSpacing: 0,
          );
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: lightTextPrimary,
          foregroundColor: lightSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 22),
          textStyle: sora(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: lightTextPrimary,
          foregroundColor: lightSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          elevation: 0,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 22),
          textStyle: sora(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: lightTextPrimary,
          backgroundColor: Colors.transparent,
          side: const BorderSide(color: lightBorder, width: 1.0),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusMd),
          ),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 22),
          textStyle: sora(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: lightTextSecondary,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
          textStyle: sora(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.0,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        fillColor: Colors.transparent,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: const BorderSide(color: lightBorder, width: 0.8),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: const BorderSide(color: lightBorder, width: 0.8),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: const BorderSide(color: lightTextPrimary, width: 1.0),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: const BorderSide(color: errorRed, width: 1.0),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          borderSide: const BorderSide(color: errorRed, width: 1.2),
        ),
        labelStyle: sora(color: lightTextSecondary, fontSize: 13.5),
        hintStyle: sora(color: lightTextTertiary, fontSize: 13.5),
        prefixIconColor: lightTextSecondary,
        suffixIconColor: lightTextSecondary,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: lightSurface,
        surfaceTintColor: Colors.transparent,
        constraints: BoxConstraints(maxWidth: 640),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radiusSheet)),
        ),
        showDragHandle: false,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: lightSurface,
        surfaceTintColor: Colors.transparent,
        constraints: const BoxConstraints(maxWidth: 480),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusXl),
          side: const BorderSide(color: lightBorder, width: 0.8),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        titleTextStyle: sora(
          color: lightTextPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
        contentTextStyle: sora(
          color: lightTextSecondary,
          fontSize: 13.5,
          height: 1.5,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: lightSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: lightBorder, width: 0.8),
        ),
        textStyle: sora(
          color: lightTextPrimary,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: lightSurfaceComponent,
        contentTextStyle: sora(
          color: lightTextPrimary,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: lightBorder, width: 0.8),
        ),
        elevation: 6,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: lightSurfaceComponent,
        selectedColor: lightTextPrimary,
        disabledColor: lightSurfaceComponent,
        labelStyle: sora(
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
          color: lightTextSecondary,
        ),
        secondaryLabelStyle: sora(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: lightSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusSm),
          side: const BorderSide(color: lightBorder, width: 0.8),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      dividerTheme: const DividerThemeData(
        color: lightBorder,
        thickness: 0.8,
        space: 0,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return lightTextPrimary;
          return lightTextSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return lightTextPrimary.withValues(alpha: 0.3);
          }
          return lightBorder;
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: lightTextPrimary,
        inactiveTrackColor: lightBorder,
        thumbColor: lightTextPrimary,
        overlayColor: lightTextPrimary.withValues(alpha: 0.1),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
        trackHeight: 3.0,
        showValueIndicator: ShowValueIndicator.never,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: lightTextPrimary,
        strokeWidth: 2.2,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: lightTextPrimary,
        unselectedLabelColor: lightTextSecondary,
        indicatorColor: lightTextPrimary,
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: lightBorder,
        labelStyle: sora(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: sora(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.dragged)) {
            return lightTextPrimary.withValues(alpha: 0.35);
          }
          return lightTextPrimary.withValues(alpha: 0.18);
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

  // ── Theme-Aware Color Getters ────────────────────────────────────────────
  /// Returns the appropriate canvas background color for the current theme
  static Color canvasColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightBackground : black;
  }

  /// Returns the appropriate surface color for cards/sheets
  static Color surfaceColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightSurface : offBlack;
  }

  /// Returns the appropriate elevated surface color
  static Color elevatedSurfaceColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightSurfaceElevated : darkGray;
  }

  /// Returns the appropriate component surface color
  static Color componentSurfaceColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightSurfaceComponent : mediumGray;
  }

  /// Returns the appropriate hover surface color
  static Color hoverSurfaceColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightSurfaceHover : subtleGray;
  }

  /// Returns the appropriate border color
  static Color borderColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightBorder : borderGray;
  }

  /// Returns the appropriate lighter border color
  static Color borderLightColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightBorderLight : borderLight;
  }

  /// Returns the appropriate primary text color
  static Color textPrimaryColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightTextPrimary : textPrimary;
  }

  /// Returns the appropriate secondary text color
  static Color textSecondaryColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightTextSecondary : textSecondary;
  }

  /// Returns the appropriate tertiary text color
  static Color textTertiaryColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightTextTertiary : textTertiary;
  }

  /// Returns the appropriate shimmer color
  static Color shimmerColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightShimmer : shimmer;
  }

  /// Returns the appropriate icon color for on-surface elements
  static Color iconColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightTextPrimary : white;
  }

  /// Returns the appropriate divider color
  static Color dividerColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightBorder : borderGray;
  }

  /// Returns the appropriate input fill color
  static Color inputFillColor(BuildContext context) {
    return Colors.transparent;
  }

  /// Returns the appropriate scaffold background color
  static Color scaffoldBackgroundColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightBackground : black;
  }

  /// Returns the appropriate card background color
  static Color cardBackgroundColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightSurface : darkGray;
  }

  /// Returns the appropriate bottom sheet background color
  static Color bottomSheetBackgroundColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightSurface : offBlack;
  }

  /// Returns the appropriate dialog background color
  static Color dialogBackgroundColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightSurface : offBlack;
  }

  /// Returns the appropriate modal/sheet background color
  static Color modalBackgroundColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light ? lightSurface : offBlack;
  }

  /// Returns the appropriate overlay/scrim color
  static Color scrimColor(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return brightness == Brightness.light
        ? Colors.black.withValues(alpha: 0.5)
        : Colors.black.withValues(alpha: 0.7);
  }
}

/// Shared decoration helpers adhering to the design system tokens
class AppDecorations {
  AppDecorations._();

  /// Standard solid card container decoration
  static BoxDecoration card(BuildContext context, {double borderRadius = AppTheme.radiusLg}) =>
      BoxDecoration(
        color: AppTheme.cardBackgroundColor(context),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: AppTheme.borderColor(context), width: 0.8),
      );

  /// Elevated surface container (e.g. secondary sections, modal content)
  static BoxDecoration elevatedSurface(BuildContext context, {
    double borderRadius = AppTheme.radiusMd,
  }) =>
      BoxDecoration(
        color: AppTheme.componentSurfaceColor(context),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: AppTheme.borderColor(context), width: 0.8),
      );

  /// Subtly bordered outline container
  static BoxDecoration outline(BuildContext context, {double borderRadius = AppTheme.radiusMd}) =>
      BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: AppTheme.borderColor(context), width: 0.8),
      );

  /// Standard drag handle for bottom sheets
  static Widget dragHandle(BuildContext context) => Center(
        child: Container(
          margin: const EdgeInsets.only(top: 12, bottom: 16),
          height: 4,
          width: 36,
          decoration: BoxDecoration(
            color: AppTheme.hoverSurfaceColor(context),
            borderRadius: BorderRadius.circular(AppTheme.radiusFull),
          ),
        ),
      );

  /// Standard bottom sheet container decoration
  static BoxDecoration bottomSheet(BuildContext context) => BoxDecoration(
        color: AppTheme.bottomSheetBackgroundColor(context),
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTheme.radiusSheet),
        ),
        border: Border(top: BorderSide(color: AppTheme.borderColor(context), width: 0.8)),
      );

  /// Standard input decoration matching the unified design system
  static InputDecoration input(BuildContext context, {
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
        filled: false,
        fillColor: AppTheme.inputFillColor(context),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          borderSide: BorderSide(color: AppTheme.borderColor(context), width: 0.8),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          borderSide: BorderSide(color: AppTheme.borderColor(context), width: 0.8),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          borderSide: BorderSide(color: AppTheme.textPrimaryColor(context), width: 1.0),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          borderSide: const BorderSide(color: AppTheme.heartRed, width: 0.8),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          borderSide: const BorderSide(color: AppTheme.heartRed, width: 1.0),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      );
}

/// Standardized dialog helpers powered by Forui [FDialog] & [FButton]
class AppDialogs {
  AppDialogs._();

  /// Displays a Forui [FDialogRoute] guaranteeing dark [FThemeData],
  /// [FAccessibilityScope], and [FToaster] even when triggered outside [MyApp].
  static Future<T?> showAppDialog<T>({
    required BuildContext context,
    required Widget Function(
      BuildContext context,
      FDialogStyle style,
      Animation<double> animation,
    )
    builder,
    bool useRootNavigator = false,
    bool barrierDismissible = true,
  }) {
    assert(debugCheckHasMediaQuery(context));
    final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
    final hasDarkForui =
        context.findAncestorWidgetOfExactType<FAccessibilityScope>() != null &&
        context.theme.colors.brightness == Brightness.dark;
    final resolvedTheme = hasDarkForui
        ? context.theme
        : AppTheme.foruiThemeForContext(
            context,
            brightness: context.theme.colors.brightness,
          );
    final localizations = FLocalizations.of(context) ?? FDefaultLocalizations();

    return navigator.push(
      FDialogRoute<T>(
        style: resolvedTheme.dialogRouteStyle,
        builder: (dialogCtx, animation) {
          final hasToaster =
              dialogCtx.findAncestorStateOfType<FToasterState>() != null;
          final content = builder(
            dialogCtx,
            resolvedTheme.dialogStyle,
            animation,
          );
          return hasToaster ? content : FToaster(child: content);
        },
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: navigator.context,
        ),
        capturedFTheme: AppTheme.capturedForuiTheme(context, navigator.context),
        barrierDismissible: barrierDismissible,
        barrierLabel: localizations.barrierLabel,
        barrierOnTapHint: localizations.barrierOnTapHint(
          localizations.dialogSemanticsLabel,
        ),
        useSafeArea: false,
      ),
    );
  }

  /// Displays a responsive confirmation dialog matching AroundU's Forui theme.
  static Future<bool?> showConfirmDialog({
    required BuildContext context,
    required String title,
    required String content,
    String cancelText = 'Cancel',
    String confirmText = 'Confirm',
    bool isDestructive = false,
  }) {
    return showAppDialog<bool>(
      context: context,
      builder: (ctx, style, animation) => FDialog.adaptive(
        animation: animation,
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
        horizontalBuilder: (dialogCtx, dialogStyle) => _buildConfirmContent(
          dialogCtx,
          dialogStyle,
          title: title,
          content: content,
          cancelText: cancelText,
          confirmText: confirmText,
          isDestructive: isDestructive,
          horizontalActions: true,
        ),
        verticalBuilder: (dialogCtx, dialogStyle) => _buildConfirmContent(
          dialogCtx,
          dialogStyle,
          title: title,
          content: content,
          cancelText: cancelText,
          confirmText: confirmText,
          isDestructive: isDestructive,
          horizontalActions: false,
        ),
      ),
    );
  }

  static Widget _buildConfirmContent(
    BuildContext ctx,
    FDialogStyle style, {
    required String title,
    required String content,
    required String cancelText,
    required String confirmText,
    required bool isDestructive,
    required bool horizontalActions,
  }) {
    final cancelBtn = FButton(
      variant: .outline,
      onPress: () => Navigator.pop(ctx, false),
      child: Text(cancelText),
    );
    final confirmBtn = FButton(
      variant: isDestructive ? .destructive : .primary,
      onPress: () => Navigator.pop(ctx, true),
      child: Text(confirmText),
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: style.titleTextStyle.copyWith(
              color: isDestructive ? AppTheme.errorRed : AppTheme.textPrimaryColor(ctx),
            ),
          ),
          const SizedBox(height: 10),
          Text(content, style: style.bodyTextStyle),
          const SizedBox(height: 22),
          if (horizontalActions)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              spacing: 10,
              children: [
                cancelBtn,
                confirmBtn,
              ],
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 10,
              children: [
                confirmBtn,
                cancelBtn,
              ],
            ),
        ],
      ),
    );
  }

  /// Displays a consistent info/alert modal dialog powered by Forui [FDialog].
  static Future<void> showInfoDialog(
    BuildContext context, {
    required String title,
    required String message,
    String buttonText = 'Got it',
    IconData? icon,
    Color? iconColor,
    bool barrierDismissible = true,
  }) {
    return showAppDialog<void>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (ctx, style, animation) => FDialog(
        animation: animation,
        constraints: const BoxConstraints(minWidth: 280, maxWidth: 440),
        builder: (dialogCtx, dialogStyle) => Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (icon != null) ...[
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: (iconColor ?? AppTheme.iconColor(dialogCtx))
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        icon,
                        color: iconColor ?? AppTheme.iconColor(dialogCtx),
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Text(title, style: dialogStyle.titleTextStyle),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(message, style: dialogStyle.bodyTextStyle),
              const SizedBox(height: 22),
              Align(
                alignment: Alignment.centerRight,
                child: FButton(
                  mainAxisSize: .min,
                  onPress: () => Navigator.pop(dialogCtx),
                  child: Text(buttonText),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Standardized user feedback using Forui [FToast] when [FToaster] is mounted,
/// with an automatic floating [SnackBar] fallback for standalone test harnesses.
class AppFeedback {
  AppFeedback._();

  static void showSuccess(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(
      context,
      message: message,
      icon: FLucideIcons.circleCheck,
      iconColor: AppTheme.activeGreen,
      duration: duration,
    );
  }

  static void showError(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 3),
  }) {
    _show(
      context,
      message: message,
      icon: FLucideIcons.circleAlert,
      iconColor: AppTheme.errorRed,
      duration: duration,
      isDestructive: true,
    );
  }

  static void showInfo(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(
      context,
      message: message,
      icon: FLucideIcons.info,
      iconColor: AppTheme.textSecondaryColor(context),
      duration: duration,
    );
  }

  static void showLike(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    _show(
      context,
      message: message,
      icon: FLucideIcons.heart,
      iconColor: AppTheme.heartRed,
      duration: duration,
    );
  }

  static BuildContext? _findToastTargetContext(BuildContext root) {
    if (root.findAncestorStateOfType<FToasterState>() != null) {
      return root;
    }
    if (root is! Element) return null;

    BuildContext? result;
    void search(Element element) {
      if (result != null) return;
      element.visitChildren((child) {
        if (result != null) return;
        if (child.widget is Navigator || child.widget is Overlay) {
          return;
        }
        if (child.findAncestorStateOfType<FToasterState>() != null) {
          result = child;
          return;
        }
        search(child);
      });
    }

    search(root);
    return result;
  }

  static bool _hasAvailableScaffold(BuildContext root) {
    if (root.findAncestorStateOfType<ScaffoldState>() != null) {
      return true;
    }
    if (root is! Element) return false;

    var found = false;
    void search(Element element) {
      if (found) return;
      element.visitChildren((child) {
        if (found) return;
        if (child is StatefulElement && child.state is ScaffoldState) {
          found = true;
          return;
        }
        search(child);
      });
    }

    search(root);
    return found;
  }

  static void _show(
    BuildContext context, {
    required String message,
    required IconData icon,
    required Color iconColor,
    required Duration duration,
    bool isDestructive = false,
  }) {
    final toastTarget = _findToastTargetContext(context);
    if (toastTarget != null) {
      showFToast(
        context: toastTarget,
        variant: isDestructive ? FToastVariant.destructive : FToastVariant.primary,
        duration: duration,
        icon: Icon(icon, color: iconColor, size: 18),
        title: Text(
          message,
          style: AppTheme.sora(
            color: AppTheme.textPrimaryColor(toastTarget),
            fontWeight: FontWeight.w500,
            fontSize: 13.5,
            height: 1.35,
          ),
        ),
        style: .delta(
          decoration: .value(
            ShapeDecoration(
              shape: RoundedSuperellipseBorder(
                side: BorderSide(
                  color: isDestructive
                      ? AppTheme.errorRed.withValues(alpha: 0.45)
                      : AppTheme.borderLightColor(toastTarget),
                  width: 0.9,
                ),
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              ),
              color: AppTheme.elevatedSurfaceColor(toastTarget),
            ),
          ),
        ),
      );
      return;
    }

    if (!_hasAvailableScaffold(context)) return;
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
                style: AppTheme.sora(
                  color: AppTheme.textPrimaryColor(context),
                  fontWeight: FontWeight.w500,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: AppTheme.cardBackgroundColor(context),
        elevation: 4,
        behavior: SnackBarBehavior.floating,
        width: isWide ? 420 : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          side: BorderSide(color: AppTheme.borderColor(context), width: 0.8),
        ),
        margin: isWide
            ? null
            : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        duration: duration,
      ),
    );
  }
}


