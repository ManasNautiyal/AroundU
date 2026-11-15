import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Wraps mobile screens in a clean, centered desktop frame when viewed
/// on wide desktop/laptop monitors (screen width > 650px).
///
/// Includes an optional toggle to expand to full-width (ideal for Admin Portal).
/// On mobile browsers or phone screens (width <= 650px), it passes the child through directly.
class DesktopWebWrapper extends StatefulWidget {
  final Widget child;
  final double defaultMaxWidth;

  const DesktopWebWrapper({
    super.key,
    required this.child,
    this.defaultMaxWidth = 480.0,
  });

  @override
  State<DesktopWebWrapper> createState() => _DesktopWebWrapperState();
}

class _DesktopWebWrapperState extends State<DesktopWebWrapper> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Only activate desktop framing on wide laptop/desktop displays
        if (constraints.maxWidth > 650) {
          final isWideMode = _isExpanded;

          return Scaffold(
            backgroundColor: const Color(0xFF0A0C10),
            body: Stack(
              children: [
                // Ambient background gradient
                Positioned.fill(
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment.center,
                        radius: 1.3,
                        colors: [
                          Color(0xFF1A1E29),
                          Color(0xFF090A0D),
                        ],
                      ),
                    ),
                  ),
                ),

                // Top Desktop Toolbar
                Positioned(
                  top: 12,
                  right: 24,
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF161920).withOpacity(0.9),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withOpacity(0.1)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.4),
                            blurRadius: 10,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: Colors.greenAccent,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            'AroundU Web',
                            style: GoogleFonts.inter(
                              color: Colors.white70,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 12),
                          InkWell(
                            onTap: () {
                              setState(() {
                                _isExpanded = !_isExpanded;
                              });
                            },
                            borderRadius: BorderRadius.circular(12),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              child: Row(
                                children: [
                                  Icon(
                                    isWideMode ? Icons.fullscreen_exit : Icons.fullscreen,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isWideMode ? 'Mobile View' : 'Expand View',
                                    style: const TextStyle(color: Colors.white, fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Centered App Container or Full Width
                Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isWideMode ? constraints.maxWidth : widget.defaultMaxWidth,
                      maxHeight: constraints.maxHeight,
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: Theme.of(context).scaffoldBackgroundColor,
                        boxShadow: isWideMode
                            ? null
                            : [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.6),
                                  blurRadius: 35,
                                  spreadRadius: 8,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                        border: isWideMode
                            ? null
                            : Border.symmetric(
                                vertical: BorderSide(
                                  color: Colors.white.withOpacity(0.08),
                                  width: 1,
                                ),
                              ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: widget.child,
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        // Pass through directly on mobile screens
        return widget.child;
      },
    );
  }
}
