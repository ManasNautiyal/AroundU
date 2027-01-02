import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

/// Friendly replacement for Flutter's red/grey error box, installed via
/// [ErrorWidget.builder]. Release builds show a plain message in the app's
/// colors; debug builds also show the exception. A long press copies the full
/// error details to the clipboard for bug reports.
class FriendlyErrorView extends StatefulWidget {
  const FriendlyErrorView({super.key, required this.details});

  final FlutterErrorDetails details;

  @override
  State<FriendlyErrorView> createState() => _FriendlyErrorViewState();
}

class _FriendlyErrorViewState extends State<FriendlyErrorView> {
  Timer? _timer;
  bool _copied = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    HapticFeedback.mediumImpact();
    await Clipboard.setData(
      ClipboardData(
        text:
            '${widget.details.exceptionAsString()}\n\n${widget.details.stack}',
      ),
    );
    if (!mounted) return;
    setState(() => _copied = true);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final bool isDark = cs.brightness == Brightness.dark;
    final Color surface = isDark ? const Color(0xFF111114) : cs.surface;
    final Color foreground = isDark ? const Color(0xFFFAFAFA) : cs.onSurface;
    final Color muted =
        isDark ? const Color(0xFFA1A1AA) : cs.onSurface.withValues(alpha: 0.65);

    // The view can land anywhere in the tree, including where no Material or
    // Directionality ancestor exists, so it provides its own.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        type: MaterialType.transparency,
        child: Semantics(
          container: true,
          label: 'Something went wrong. Restarting the app should fix it.',
          child: ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onLongPress: _copy,
              child: LayoutBuilder(
                builder: (context, c) {
                  final bool full = c.maxHeight.isFinite &&
                      c.maxHeight >= 320 &&
                      c.maxWidth.isFinite &&
                      c.maxWidth >= 300;
                  return Container(
                    width: c.hasBoundedWidth ? c.maxWidth : null,
                    height: c.hasBoundedHeight ? c.maxHeight : null,
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(full ? 0 : 20),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF27272F)
                            : const Color(0xFFCBD5E1),
                        width: 0.9,
                      ),
                    ),
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: full ? 56 : 36,
                              height: full ? 56 : 36,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFFEF4444)
                                    .withValues(alpha: 0.12),
                                border: Border.all(
                                  color: const Color(0xFFEF4444)
                                      .withValues(alpha: 0.35),
                                ),
                              ),
                              child: Icon(
                                _copied
                                    ? FLucideIcons.check
                                    : FLucideIcons.triangleAlert,
                                color: _copied
                                    ? const Color(0xFF22C55E)
                                    : const Color(0xFFEF4444),
                                size: full ? 24 : 18,
                              ),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              'Something went wrong',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Epilogue',
                                fontSize: full ? 17 : 13,
                                fontWeight: FontWeight.w600,
                                color: foreground,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Restarting the app should fix it.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: 'Epilogue',
                                fontSize: full ? 13 : 11.5,
                                color: muted,
                              ),
                            ),
                            if (kDebugMode) ...[
                              const SizedBox(height: 14),
                              Text(
                                widget.details.exceptionAsString(),
                                maxLines: full ? 8 : 3,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                  color: muted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
