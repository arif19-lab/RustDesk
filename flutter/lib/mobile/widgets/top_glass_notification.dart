import 'dart:async';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Floating Top Liquid Glass Notification Banner (Dynamic Island Capsule style)
class TopGlassNotification {
  static OverlayEntry? _currentEntry;
  static Timer? _dismissTimer;

  static void show(
    BuildContext context, {
    required String message,
    Color accent = const Color(0xFF00FF41),
    IconData? icon,
    Duration duration = const Duration(milliseconds: 2500),
  }) {
    // Cancel any existing notification
    _dismissTimer?.cancel();
    try {
      _currentEntry?.remove();
    } catch (_) {}
    _currentEntry = null;

    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;

    final effectiveIcon = icon ?? _resolveIcon(message, accent);

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _TopGlassNotificationWidget(
        message: message,
        accent: accent,
        icon: effectiveIcon,
        duration: duration,
        onDismissed: () {
          if (_currentEntry == entry) {
            try {
              entry.remove();
            } catch (_) {}
            _currentEntry = null;
          }
        },
      ),
    );

    _currentEntry = entry;
    overlay.insert(entry);
  }

  static IconData _resolveIcon(String message, Color accent) {
    final lower = message.toLowerCase();
    if (lower.contains('panic') || lower.contains('trap')) {
      return Icons.warning_amber_rounded;
    } else if (lower.contains('unlock') || lower.contains('success') || lower.contains('saved') || lower.contains('clear')) {
      return Icons.check_circle_rounded;
    } else if (lower.contains('lock')) {
      return Icons.lock_rounded;
    } else if (lower.contains('privacy')) {
      return Icons.visibility_off_rounded;
    } else if (lower.contains('block')) {
      return Icons.block_rounded;
    } else if (lower.contains('reboot') || lower.contains('restart')) {
      return Icons.restart_alt_rounded;
    } else if (lower.contains('keyboard')) {
      return Icons.keyboard_rounded;
    } else if (lower.contains('cad') || lower.contains('delete')) {
      return Icons.keyboard_command_key_rounded;
    } else if (lower.contains('password')) {
      return Icons.vpn_key_rounded;
    } else if (lower.contains('error') || lower.contains('fail')) {
      return Icons.error_outline_rounded;
    }
    return Icons.notifications_active_rounded;
  }
}

class _TopGlassNotificationWidget extends StatefulWidget {
  final String message;
  final Color accent;
  final IconData icon;
  final Duration duration;
  final VoidCallback onDismissed;

  const _TopGlassNotificationWidget({
    Key? key,
    required this.message,
    required this.accent,
    required this.icon,
    required this.duration,
    required this.onDismissed,
  }) : super(key: key);

  @override
  State<_TopGlassNotificationWidget> createState() => _TopGlassNotificationWidgetState();
}

class _TopGlassNotificationWidgetState extends State<_TopGlassNotificationWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _slideAnimation;
  late Animation<double> _fadeAnimation;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );

    _slideAnimation = Tween<double>(begin: -1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Cubic(0.20, 1.30, 0.36, 1.0),
        reverseCurve: Curves.easeInBack,
      ),
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOut,
        reverseCurve: Curves.easeIn,
      ),
    );

    _controller.forward();

    _timer = Timer(widget.duration, () async {
      if (mounted) {
        await _controller.reverse();
        widget.onDismissed();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: true,
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              return Transform.translate(
                offset: Offset(0, _slideAnimation.value * 65),
                child: Opacity(
                  opacity: _fadeAnimation.value.clamp(0.0, 1.0),
                  child: child,
                ),
              );
            },
            child: Material(
              color: Colors.transparent,
              child: GestureDetector(
                onTap: () async {
                  _timer?.cancel();
                  await _controller.reverse();
                  widget.onDismissed();
                },
                child: AdaptiveGlass(
                  shape: const LiquidRoundedRectangle(borderRadius: 24),
                  quality: GlassQuality.standard,
                  useOwnLayer: true,
                  settings: LiquidGlassSettings.ios27Dark.copyWith(
                    glassColor: const Color(0x381E222A),
                    thickness: 34,
                    blur: 26,
                    frost: 18,
                    frostOpacity: 0.90,
                    refractiveIndex: 1.26,
                    chromaticAberration: 0.05,
                    rimLight: 1.50,
                    rimShade: 0.95,
                    rimShadeEnds: 0.5,
                    edgeAbsorption: 0.035,
                    shadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.55),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                      const BoxShadow(
                        color: Color(0x30FFFFFF),
                        blurRadius: 1.5,
                        offset: Offset(0, -1),
                      ),
                    ],
                  ),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 420),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 32,
                          height: 32,
                          child: AdaptiveGlass(
                            shape: const LiquidOval(),
                            quality: GlassQuality.standard,
                            useOwnLayer: true,
                            settings: LiquidGlassSettings.ios27Dark.copyWith(
                              glassColor: widget.accent.withValues(alpha: 0.25),
                              thickness: 30,
                              blur: 20,
                              rimLight: 1.8,
                              shadow: [
                                BoxShadow(
                                  color: widget.accent.withValues(alpha: 0.35),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Center(
                              child: Icon(
                                widget.icon,
                                color: widget.accent,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            widget.message,
                            style: const TextStyle(
                              color: Color(0xFFF1F5F9),
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
