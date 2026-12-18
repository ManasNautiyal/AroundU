import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'aroundu_ui.dart';

/// Theme-aware shadow color that works in both light and dark modes
Color _shadowColor(BuildContext context) {
  final isLight = Theme.of(context).brightness == Brightness.light;
  return isLight
      ? AppTheme.black.withValues(alpha: 0.1)
      : AppTheme.black.withValues(alpha: 0.32);
}

/// Standardized button variants for consistent UI across the app
enum AroundUButtonVariant {
  /// Primary action - filled with brand color
  primary,
  /// Secondary action - filled with surface color
  secondary,
  /// Outline action - bordered with transparent background
  outline,
  /// Ghost action - minimal, text-only appearance
  ghost,
  /// Destructive action - for delete/remove actions
  destructive,
}

/// Standardized button sizes
enum AroundUButtonSize {
  /// Small - 32px height, compact text
  sm,
  /// Medium - 40px height, standard text
  md,
  /// Large - 48px height, prominent text
  lg,
}

/// Configuration for button dimensions
class _ButtonDimensions {
  final double height;
  final double horizontalPadding;
  final double fontSize;
  final double iconSize;
  final double borderRadius;

  const _ButtonDimensions({
    required this.height,
    required this.horizontalPadding,
    required this.fontSize,
    required this.iconSize,
    required this.borderRadius,
  });

  static const _ButtonDimensions sm = _ButtonDimensions(
    height: 32,
    horizontalPadding: 12,
    fontSize: 12.5,
    iconSize: 15,
    borderRadius: 8,
  );

  static const _ButtonDimensions md = _ButtonDimensions(
    height: 40,
    horizontalPadding: 16,
    fontSize: 13.5,
    iconSize: 17,
    borderRadius: 10,
  );

  static const _ButtonDimensions lg = _ButtonDimensions(
    height: 48,
    horizontalPadding: 22,
    fontSize: 14.5,
    iconSize: 18,
    borderRadius: 12,
  );

  static _ButtonDimensions get(AroundUButtonSize size) {
    switch (size) {
      case AroundUButtonSize.sm:
        return sm;
      case AroundUButtonSize.md:
        return md;
      case AroundUButtonSize.lg:
        return lg;
    }
  }
}

/// Unified button component with consistent styling across the app
class AroundUButton extends StatelessWidget {
  final String label;
  final Widget? prefix;
  final Widget? suffix;
  final VoidCallback? onPress;
  final AroundUButtonVariant variant;
  final AroundUButtonSize size;
  final bool isLoading;
  final bool fullWidth;
  final String? tooltip;
  final bool enableHaptics;
  final bool disabled;

  const AroundUButton({
    super.key,
    required this.label,
    this.prefix,
    this.suffix,
    this.onPress,
    this.variant = AroundUButtonVariant.primary,
    this.size = AroundUButtonSize.lg,
    this.isLoading = false,
    this.fullWidth = false,
    this.tooltip,
    this.enableHaptics = true,
    this.disabled = false,
  });

  /// Creates a primary action button
  factory AroundUButton.primary({
    required String label,
    Widget? prefix,
    Widget? suffix,
    VoidCallback? onPress,
    AroundUButtonSize size = AroundUButtonSize.lg,
    bool isLoading = false,
    bool fullWidth = false,
    String? tooltip,
    bool enableHaptics = true,
    bool disabled = false,
  }) =>
      AroundUButton(
        label: label,
        prefix: prefix,
        suffix: suffix,
        onPress: onPress,
        variant: AroundUButtonVariant.primary,
        size: size,
        isLoading: isLoading,
        fullWidth: fullWidth,
        tooltip: tooltip,
        enableHaptics: enableHaptics,
        disabled: disabled,
      );

  /// Creates a secondary action button
  factory AroundUButton.secondary({
    required String label,
    Widget? prefix,
    Widget? suffix,
    VoidCallback? onPress,
    AroundUButtonSize size = AroundUButtonSize.lg,
    bool isLoading = false,
    bool fullWidth = false,
    String? tooltip,
    bool enableHaptics = true,
    bool disabled = false,
  }) =>
      AroundUButton(
        label: label,
        prefix: prefix,
        suffix: suffix,
        onPress: onPress,
        variant: AroundUButtonVariant.secondary,
        size: size,
        isLoading: isLoading,
        fullWidth: fullWidth,
        tooltip: tooltip,
        enableHaptics: enableHaptics,
        disabled: disabled,
      );

  /// Creates an outline action button
  factory AroundUButton.outline({
    required String label,
    Widget? prefix,
    Widget? suffix,
    VoidCallback? onPress,
    AroundUButtonSize size = AroundUButtonSize.lg,
    bool isLoading = false,
    bool fullWidth = false,
    String? tooltip,
    bool enableHaptics = true,
    bool disabled = false,
  }) =>
      AroundUButton(
        label: label,
        prefix: prefix,
        suffix: suffix,
        onPress: onPress,
        variant: AroundUButtonVariant.outline,
        size: size,
        isLoading: isLoading,
        fullWidth: fullWidth,
        tooltip: tooltip,
        enableHaptics: enableHaptics,
        disabled: disabled,
      );

  /// Creates a ghost action button
  factory AroundUButton.ghost({
    required String label,
    Widget? prefix,
    Widget? suffix,
    VoidCallback? onPress,
    AroundUButtonSize size = AroundUButtonSize.lg,
    bool isLoading = false,
    bool fullWidth = false,
    String? tooltip,
    bool enableHaptics = true,
    bool disabled = false,
  }) =>
      AroundUButton(
        label: label,
        prefix: prefix,
        suffix: suffix,
        onPress: onPress,
        variant: AroundUButtonVariant.ghost,
        size: size,
        isLoading: isLoading,
        fullWidth: fullWidth,
        tooltip: tooltip,
        enableHaptics: enableHaptics,
        disabled: disabled,
      );

  /// Creates a destructive action button
  factory AroundUButton.destructive({
    required String label,
    Widget? prefix,
    Widget? suffix,
    VoidCallback? onPress,
    AroundUButtonSize size = AroundUButtonSize.lg,
    bool isLoading = false,
    bool fullWidth = false,
    String? tooltip,
    bool enableHaptics = true,
    bool disabled = false,
  }) =>
      AroundUButton(
        label: label,
        prefix: prefix,
        suffix: suffix,
        onPress: onPress,
        variant: AroundUButtonVariant.destructive,
        size: size,
        isLoading: isLoading,
        fullWidth: fullWidth,
        tooltip: tooltip,
        enableHaptics: enableHaptics,
        disabled: disabled,
      );

  @override
  Widget build(BuildContext context) {
    final dimensions = _ButtonDimensions.get(size);
    final isDisabled = disabled || onPress == null || isLoading;
    final brightness = Theme.of(context).brightness;
    final isLight = brightness == Brightness.light;

    final Color? backgroundColor;
    final Color? foregroundColor;
    final BorderSide? borderSide;

    switch (variant) {
      case AroundUButtonVariant.primary:
        backgroundColor = isLight ? AppTheme.lightTextPrimary : AppTheme.white;
        foregroundColor = isLight ? AppTheme.lightSurface : AppTheme.black;
        borderSide = null;
        break;
      case AroundUButtonVariant.secondary:
        backgroundColor = isLight ? AppTheme.lightSurfaceComponent : AppTheme.mediumGray;
        foregroundColor = isLight ? AppTheme.lightTextPrimary : AppTheme.textPrimary;
        borderSide = null;
        break;
      case AroundUButtonVariant.outline:
        backgroundColor = Colors.transparent;
        foregroundColor = isLight ? AppTheme.lightTextPrimary : AppTheme.white;
        borderSide = BorderSide(
          color: isLight ? AppTheme.lightBorder : AppTheme.borderLight,
          width: 1.0,
        );
        break;
      case AroundUButtonVariant.ghost:
        backgroundColor = Colors.transparent;
        foregroundColor = isLight ? AppTheme.lightTextSecondary : AppTheme.textSecondary;
        borderSide = null;
        break;
      case AroundUButtonVariant.destructive:
        backgroundColor = AppTheme.errorRed;
        foregroundColor = isLight ? AppTheme.lightSurface : AppTheme.white;
        borderSide = null;
        break;
    }

    final btn = AroundUPressScale(
      enableHaptics: enableHaptics && !isDisabled,
      pressedScale: 0.97,
      onTap: isDisabled ? null : onPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        height: dimensions.height,
        padding: EdgeInsets.symmetric(horizontal: dimensions.horizontalPadding),
        decoration: BoxDecoration(
          color: isDisabled
              ? (isLight
                  ? AppTheme.lightTextTertiary.withValues(alpha: 0.3)
                  : AppTheme.textTertiary.withValues(alpha: 0.3))
              : backgroundColor,
           borderRadius: BorderRadius.circular(dimensions.borderRadius),
           border: borderSide != null ? Border.fromBorderSide(borderSide) : null,
         ),
         child: Center(
           child: Row(
             mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
             mainAxisAlignment: MainAxisAlignment.center,
             children: [
               if (isLoading)
                 SizedBox(
                   width: dimensions.iconSize,
                   height: dimensions.iconSize,
                   child: CircularProgressIndicator(
                     strokeWidth: 2,
                     valueColor: AlwaysStoppedAnimation<Color>(foregroundColor),
                   ),
                 )
                else if (prefix != null) ...[
                  IconTheme(
                    data: IconThemeData(size: dimensions.iconSize, color: foregroundColor),
                    child: prefix!,
                  ),
                  SizedBox(width: dimensions.fontSize * 0.5),
                ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.sora(
                    fontSize: dimensions.fontSize,
                    fontWeight: FontWeight.w600,
                    color: isDisabled
                        ? (isLight ? AppTheme.lightTextTertiary : AppTheme.textTertiary)
                        : foregroundColor,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
              if (suffix != null && !isLoading) ...[
                SizedBox(width: dimensions.fontSize * 0.5),
                IconTheme(
                  data: IconThemeData(size: dimensions.iconSize, color: foregroundColor),
                  child: suffix!,
                ),
              ],
            ],
          ),
        ),
      ),
    );

    final wrapped = MouseRegion(
      cursor: isDisabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(dimensions.borderRadius),
          color: isDisabled
              ? Colors.transparent
              : (() {
                  // We can't easily detect hover state here without a StatefulWidget
                  // The AroundUPressScale handles pressed state
                  return Colors.transparent;
                })(),
        ),
        child: btn,
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: wrapped);
    }
    return wrapped;
  }
}

/// Icon-only button for compact actions
class AroundUIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPress;
  final AroundUButtonVariant variant;
  final AroundUButtonSize size;
  final String? tooltip;
  final bool enableHaptics;
  final bool disabled;

  const AroundUIconButton({
    super.key,
    required this.icon,
    this.onPress,
    this.variant = AroundUButtonVariant.ghost,
    this.size = AroundUButtonSize.md,
    this.tooltip,
    this.enableHaptics = true,
    this.disabled = false,
  });

  @override
  Widget build(BuildContext context) {
    final dimensions = _ButtonDimensions.get(size);
    final isDisabled = disabled || onPress == null;
    final brightness = Theme.of(context).brightness;
    final isLight = brightness == Brightness.light;

    Color foregroundColor;
    Color? backgroundColor;

    switch (variant) {
      case AroundUButtonVariant.primary:
        foregroundColor = isLight ? AppTheme.lightSurface : AppTheme.black;
        backgroundColor = isLight ? AppTheme.lightTextPrimary : AppTheme.white;
        break;
      case AroundUButtonVariant.secondary:
        foregroundColor = isLight ? AppTheme.lightTextPrimary : AppTheme.textPrimary;
        backgroundColor = isLight ? AppTheme.lightSurfaceComponent : AppTheme.mediumGray;
        break;
      case AroundUButtonVariant.outline:
        foregroundColor = isLight ? AppTheme.lightTextPrimary : AppTheme.white;
        backgroundColor = Colors.transparent;
        break;
      case AroundUButtonVariant.ghost:
        foregroundColor = isLight ? AppTheme.lightTextSecondary : AppTheme.textSecondary;
        backgroundColor = Colors.transparent;
        break;
      case AroundUButtonVariant.destructive:
        foregroundColor = isLight ? AppTheme.lightSurface : AppTheme.white;
        backgroundColor = AppTheme.errorRed;
        break;
    }

    final btn = AroundUPressScale(
      enableHaptics: enableHaptics && !isDisabled,
      pressedScale: 0.92,
      onTap: isDisabled ? null : onPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: dimensions.height,
        height: dimensions.height,
        decoration: BoxDecoration(
          color: isDisabled
              ? (isLight
                  ? AppTheme.lightTextTertiary.withValues(alpha: 0.3)
                  : AppTheme.textTertiary.withValues(alpha: 0.3))
              : backgroundColor,
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Icon(
            icon,
            size: dimensions.iconSize,
            color: isDisabled
                ? (isLight ? AppTheme.lightTextTertiary : AppTheme.textTertiary)
                : foregroundColor,
          ),
        ),
      ),
    );

    final wrapped = MouseRegion(
      cursor: isDisabled ? SystemMouseCursors.basic : SystemMouseCursors.click,
      child: btn,
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: wrapped);
    }
    return wrapped;
  }
}

/// Pill-shaped button for profile/actions (keeps existing AroundUProfilePillButton style)
class AroundUPillButton extends StatelessWidget {
  final String label;
  final Widget? icon;
  final VoidCallback? onPress;
  final bool isPrimary;
  final String? tooltip;
  final bool isLoading;

  const AroundUPillButton({
    super.key,
    required this.label,
    this.icon,
    this.onPress,
    this.isPrimary = false,
    this.tooltip,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDisabled = onPress == null || isLoading;
    final brightness = Theme.of(context).brightness;
    final isLight = brightness == Brightness.light;

    final Color backgroundColor;
    final Color foregroundColor;
    final BorderSide? borderSide;

    if (isPrimary) {
      backgroundColor = isLight ? AppTheme.lightTextPrimary : AppTheme.white;
      foregroundColor = isLight ? AppTheme.lightSurface : AppTheme.black;
      borderSide = null;
    } else {
      backgroundColor = isLight ? AppTheme.lightSurface : AppTheme.darkGray;
      foregroundColor = isLight ? AppTheme.lightTextPrimary : AppTheme.textPrimary;
      borderSide = BorderSide(
        color: isLight ? AppTheme.lightBorder : AppTheme.borderLight,
        width: 0.9,
      );
    }

    final btn = AroundUPressScale(
      enableHaptics: !isDisabled,
      pressedScale: 0.98,
      onTap: isDisabled ? null : onPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: isDisabled
              ? (isLight
                  ? AppTheme.lightTextTertiary.withValues(alpha: 0.3)
                  : AppTheme.textTertiary.withValues(alpha: 0.3))
              : backgroundColor,
          borderRadius: BorderRadius.circular(AppTheme.radiusFull),
          border: borderSide != null ? Border.fromBorderSide(borderSide) : null,
          boxShadow: [
            BoxShadow(
              color: _shadowColor(context),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLoading)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(foregroundColor),
                ),
              )
              else if (icon != null) ...[
                IconTheme(
                  data: IconThemeData(size: 16, color: foregroundColor),
                  child: icon!,
                ),
                const SizedBox(width: 8),
              ],
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: AppTheme.sora(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: isDisabled
                        ? (isLight ? AppTheme.lightTextTertiary : AppTheme.textTertiary)
                        : foregroundColor,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

/// Segmented button group for mutually exclusive options
class AroundUSegmentedButton<T> extends StatefulWidget {
  final List<AroundUSegment<T>> segments;
  final T? selectedValue;
  final ValueChanged<T?> onChanged;
  final AroundUButtonSize size;

  const AroundUSegmentedButton({
    super.key,
    required this.segments,
    required this.selectedValue,
    required this.onChanged,
    this.size = AroundUButtonSize.md,
  });

  @override
  State<AroundUSegmentedButton<T>> createState() => _AroundUSegmentedButtonState<T>();
}

class _AroundUSegmentedButtonState<T> extends State<AroundUSegmentedButton<T>> {
  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isLight = brightness == Brightness.light;

    return Container(
      decoration: BoxDecoration(
        color: isLight ? AppTheme.lightSurfaceComponent : AppTheme.mediumGray,
        borderRadius: BorderRadius.circular(_ButtonDimensions.get(widget.size).borderRadius),
        border: Border.all(
          color: isLight ? AppTheme.lightBorder : AppTheme.borderGray,
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: widget.segments.asMap().entries.map((entry) {
          final index = entry.key;
          final segment = entry.value;
          final isSelected = segment.value == widget.selectedValue;
          final isFirst = index == 0;
          final isLast = index == widget.segments.length - 1;

          return AroundUPressScale(
            enableHaptics: true,
            onTap: () => widget.onChanged(segment.value),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: EdgeInsets.symmetric(
                horizontal: _ButtonDimensions.get(widget.size).horizontalPadding,
                vertical: _ButtonDimensions.get(widget.size).height * 0.3,
              ),
              decoration: BoxDecoration(
                color: isSelected
                    ? (isLight ? AppTheme.surfaceColor(context) : AppTheme.componentSurfaceColor(context))
                    : Colors.transparent,
                borderRadius: BorderRadius.horizontal(
                  left: isFirst ? Radius.circular(_ButtonDimensions.get(widget.size).borderRadius) : Radius.zero,
                  right: isLast ? Radius.circular(_ButtonDimensions.get(widget.size).borderRadius) : Radius.zero,
                ),
                border: !isFirst
                    ? Border(
                        left: BorderSide(
                          color: AppTheme.borderColor(context),
                          width: 0.8,
                        ),
                      )
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (segment.icon != null) ...[
                    Icon(
                      segment.icon,
                      size: _ButtonDimensions.get(widget.size).iconSize,
                      color: isSelected
                          ? AppTheme.textPrimaryColor(context)
                          : AppTheme.textSecondaryColor(context),
                    ),
                    SizedBox(width: _ButtonDimensions.get(widget.size).fontSize * 0.5),
                  ],
                  Text(
                    segment.label,
                    style: AppTheme.sora(
                      fontSize: _ButtonDimensions.get(widget.size).fontSize,
                      fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                      color: isSelected
                          ? AppTheme.textPrimaryColor(context)
                          : AppTheme.textSecondaryColor(context),
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class AroundUSegment<T> {
  final T value;
  final String label;
  final IconData? icon;

  const AroundUSegment({
    required this.value,
    required this.label,
    this.icon,
  });
}

