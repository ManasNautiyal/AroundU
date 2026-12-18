import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'image_helper.dart';
export 'aroundu_buttons.dart';

/// Tactile press-scale wrapper giving interactive cards, chips, and buttons
/// a springy physical feel on tap without interfering with scroll gestures.
class AroundUPressScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final bool enableHaptics;

  const AroundUPressScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.96,
    this.enableHaptics = false,
  });

  @override
  State<AroundUPressScale> createState() => _AroundUPressScaleState();
}

class _AroundUPressScaleState extends State<AroundUPressScale> {
  bool _isPressed = false;

  void _setPressed(bool value) {
    if (_isPressed != value && mounted) {
      setState(() => _isPressed = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null && widget.onLongPress == null) {
      return widget.child;
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.enableHaptics) {
                  HapticFeedback.lightImpact();
                }
                widget.onTap!();
              },
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _isPressed ? widget.pressedScale : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: _isPressed ? Curves.easeOut : Curves.easeOutBack,
          child: AnimatedOpacity(
            opacity: _isPressed ? 0.9 : 1.0,
            duration: const Duration(milliseconds: 120),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Forui-styled user avatar backed by [getUserImageProvider] with crisp border,
/// smooth placeholder fallback, and optional status indicator dot.
class AroundUAvatar extends StatelessWidget {
  final String imageUrl;
  final double size;
  final Color? statusColor;
  final Color? ringColor;
  final double borderWidth;
  final VoidCallback? onTap;

  const AroundUAvatar({
    super.key,
    required this.imageUrl,
    this.size = 42,
    this.statusColor,
    this.ringColor,
    this.borderWidth = 1.0,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cleanUrl = imageUrl.trim();
    final avatarCore = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppTheme.componentSurfaceColor(context),
        border: Border.all(
          color: ringColor ?? AppTheme.borderColor(context),
          width: borderWidth,
        ),
      ),
      child: ClipOval(
        child: getUserImageWidget(
          cleanUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
        ),
      ),
    );

    final widgetWithDot = statusColor == null
        ? avatarCore
        : Stack(
            clipBehavior: Clip.none,
            children: [
              avatarCore,
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: (size * 0.28).clamp(9.0, 14.0),
                  height: (size * 0.28).clamp(9.0, 14.0),
                  decoration: BoxDecoration(
                    color: statusColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppTheme.scaffoldBackgroundColor(context), width: 2),
                  ),
                ),
              ),
            ],
          );

    if (onTap == null) return widgetWithDot;
    return AroundUPressScale(onTap: onTap, child: widgetWithDot);
  }
}

/// Compact rounded pill badge using AroundU's theme-aware border language.
class AroundUStatusPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color? accentColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final VoidCallback? onTap;

  const AroundUStatusPill({
    super.key,
    required this.label,
    this.icon,
    this.accentColor,
    this.backgroundColor,
    this.borderColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = accentColor ?? AppTheme.textPrimaryColor(context);
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: backgroundColor ??
            (accentColor != null
                ? accentColor!.withValues(alpha: 0.12)
                : AppTheme.componentSurfaceColor(context)),
        borderRadius: BorderRadius.circular(AppTheme.radiusFull),
        border: Border.all(
          color: borderColor ??
              (accentColor != null
                  ? accentColor!.withValues(alpha: 0.32)
                  : AppTheme.borderColor(context)),
          width: 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13.5, color: fg),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.sora(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
                letterSpacing: -0.1,
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return pill;
    return AroundUPressScale(onTap: onTap, enableHaptics: true, child: pill);
  }
}

/// Unified Forui-styled loading indicator.
class AroundULoadingView extends StatelessWidget {
  final String? message;

  const AroundULoadingView({super.key, this.message});

  @override
  Widget build(BuildContext context) {
    return AppTheme.ensureForuiTheme(
      context,
      Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.componentSurfaceColor(context),
                border: Border.all(color: AppTheme.borderColor(context), width: 0.9),
              ),
              child: const Center(
                child: FCircularProgress(size: .lg),
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 16),
              Text(
                message!,
                style: AppTheme.sora(
                  color: AppTheme.textSecondaryColor(context),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Clean, expressive empty state without a surrounding card box.
class AroundUEmptyState extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String description;
  final Widget? action;

  const AroundUEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    this.iconColor,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return AppTheme.ensureForuiTheme(
      context,
      Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: AppTheme.componentSurfaceColor(context),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: (iconColor ?? AppTheme.borderLightColor(context))
                            .withValues(alpha: 0.45),
                        width: 0.9,
                      ),
                    ),
                    child: Icon(
                      icon,
                      size: 26,
                      color: iconColor ?? AppTheme.textSecondaryColor(context),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: AppTheme.sora(
                      color: AppTheme.textPrimaryColor(context),
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    description,
                    textAlign: TextAlign.center,
                    style: AppTheme.sora(
                      color: AppTheme.textSecondaryColor(context),
                      fontSize: 13.5,
                      height: 1.5,
                    ),
                  ),
                  if (action != null) ...[
                    const SizedBox(height: 20),
                    action!,
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows a responsive Forui modal sheet: slides up cleanly on touch/narrow
/// screens via [showFSheet] and presents as a centered sheet card on wide viewports.
Future<T?> showAroundUModalSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxWidth = 520,
  bool barrierDismissible = true,
  bool draggable = true,
}) {
  final isWide = MediaQuery.sizeOf(context).width >= 720;

  if (isWide) {
    return AppDialogs.showAppDialog<T>(
      context: context,
      barrierDismissible: barrierDismissible,
      builder: (dialogCtx, style, animation) => FDialog(
        animation: animation,
        constraints: BoxConstraints(minWidth: 320, maxWidth: maxWidth),
        builder: (innerCtx, _) => ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusXl),
          child: builder(innerCtx),
        ),
      ),
    );
  }

  assert(debugCheckHasMediaQuery(context));
  final navigator = Navigator.of(context);
  final hasDarkForui =
      context.findAncestorWidgetOfExactType<FAccessibilityScope>() != null &&
      context.theme.colors.brightness == Brightness.dark;
  final resolvedTheme = hasDarkForui
      ? context.theme
      : AppTheme.foruiThemeForContext(context);
  final localizations = FLocalizations.of(context) ?? FDefaultLocalizations();

  return navigator.push(
    FModalSheetRoute<T>(
      style: resolvedTheme.modalSheetStyle,
      side: FLayout.btt,
      mainAxisMaxRatio: null,
      barrierDismissible: barrierDismissible,
      draggable: draggable,
      capturedFTheme: AppTheme.capturedForuiTheme(context, navigator.context),
      capturedThemes: InheritedTheme.capture(
        from: context,
        to: navigator.context,
      ),
      barrierLabel: localizations.barrierLabel,
      barrierOnTapHint: localizations.barrierOnTapHint(
        localizations.sheetSemanticsLabel,
      ),
      builder: (sheetCtx) => AppTheme.ensureForuiTheme(
        sheetCtx,
        withToaster: false,
        Material(
          color: AppTheme.bottomSheetBackgroundColor(sheetCtx),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppTheme.radiusSheet),
            ),
            side: BorderSide(color: AppTheme.borderColor(sheetCtx), width: 0.9),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: maxWidth,
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.92,
            ),
            child: builder(sheetCtx),
          ),
        ),
      ),
    ),
  );
}

/// Minimal inline profile metric (`600 Likes`, `100 Posts`) rendered directly on canvas.
class AroundUProfileStat extends StatelessWidget {
  final int value;
  final String label;
  final String? tooltip;
  final VoidCallback? onTap;

  const AroundUProfileStat({
    super.key,
    required this.value,
    required this.label,
    this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          '$value',
          style: AppTheme.sora(
            fontWeight: FontWeight.w700,
            fontSize: 15.5,
            color: AppTheme.textPrimaryColor(context),
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTheme.sora(
            fontSize: 14.5,
            fontWeight: FontWeight.w400,
            color: AppTheme.textSecondaryColor(context),
          ),
        ),
      ],
    );

    final padded = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
      child: row,
    );

    final interactive = onTap != null
        ? AroundUPressScale(
            enableHaptics: true,
            pressedScale: 0.96,
            onTap: onTap,
            child: padded,
          )
        : padded;

    if (tooltip == null || tooltip!.isEmpty) {
      return interactive;
    }
    return Tooltip(message: tooltip!, child: interactive);
  }
}

/// Pill-shaped Forui action button matching AroundU's minimal profile aesthetic.
class AroundUProfilePillButton extends StatelessWidget {
  final String label;
  final Widget? icon;
  final VoidCallback? onPress;
  final bool isPrimary;
  final String? tooltip;

  const AroundUProfilePillButton({
    super.key,
    required this.label,
    this.icon,
    this.onPress,
    this.isPrimary = false,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final btn = AroundUPressScale(
      enableHaptics: onPress != null,
      pressedScale: 0.98,
      child: FButton(
        variant: isPrimary ? .primary : .outline,
        size: .lg,
        style: .delta(
          decoration: .delta([
            .all(
              .boxDelta(
                color: isPrimary ? AppTheme.accentWhite : AppTheme.componentSurfaceColor(context),
                border: isPrimary
                    ? null
                    : Border.all(color: AppTheme.borderColor(context), width: 0.9),
                borderRadius: BorderRadius.circular(AppTheme.radiusFull),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.scrimColor(context),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
            ),
            .exact(
              {.hovered, .pressed},
              .boxDelta(
                color: isPrimary ? AppTheme.accentWhite : AppTheme.hoverSurfaceColor(context),
              ),
            ),
          ]),
        ),
        onPress: onPress,
        prefix: icon,
        child: Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: AppTheme.sora(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: isPrimary ? AppTheme.black : AppTheme.textPrimaryColor(context),
                letterSpacing: -0.1,
              ),
            ),
          ),
        ),
      ),
    );

    if (tooltip == null || tooltip!.isEmpty) {
      return btn;
    }
    return Tooltip(message: tooltip!, child: btn);
  }
}

/// Minimal small horizontal scroll button (previous/next chevron) for
/// horizontally paged content such as photo slides.
///
/// Desktop-only: renders nothing unless [AppTheme.isDesktopLayout] is true,
/// so mobile screens where horizontal paging is done by swiping tapping
/// never show scroll buttons at any width or on mobile web. At 30px it is
/// deliberately much smaller than a regular icon button, just large enough
/// for a precise mouse click, with a tooltip naming its direction.
class AroundUHorizontalScrollButton extends StatelessWidget {
  /// True for the previous (left chevron) button, false for next (right).
  final bool isPrevious;
  final VoidCallback onPress;
  final String tooltip;

  const AroundUHorizontalScrollButton({
    super.key,
    required this.isPrevious,
    required this.onPress,
    required this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    if (!AppTheme.isDesktopLayout(context)) {
      return const SizedBox.shrink();
    }
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bgColor = isLight ? AppTheme.lightSurfaceHover : AppTheme.black.withValues(alpha: 0.55);
    final borderColor = isLight ? AppTheme.lightBorderLight : AppTheme.white.withValues(alpha: 0.18);
    final iconColor = isLight ? AppTheme.textPrimaryColor(context) : AppTheme.white;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: AroundUPressScale(
          enableHaptics: true,
          pressedScale: 0.92,
          onTap: onPress,
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: bgColor,
              border: Border.all(
                color: borderColor,
                width: 0.8,
              ),
            ),
            child: Center(
              child: Icon(
                isPrevious
                    ? FLucideIcons.chevronLeft
                    : FLucideIcons.chevronRight,
                size: 15,
                color: iconColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}


