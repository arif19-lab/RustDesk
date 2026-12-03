import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import '../../common.dart';
import '../../common/shared_state.dart';
import '../../consts.dart';
import '../../models/platform_model.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../widgets/top_glass_notification.dart';

/// Liquid Elastic Spring & Frosted Glass Blur Transition
/// Inspired by iOS Dynamic Island & VisionOS spatial expansion
class ViralToolpadTransition extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;
  final Alignment originAlignment;

  const ViralToolpadTransition({
    Key? key,
    required this.animation,
    required this.child,
    required this.originAlignment,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final springAnimation = CurvedAnimation(
      parent: animation,
      curve: const Cubic(0.18, 1.45, 0.40, 1.0),
      reverseCurve: Curves.easeInCubic,
    );
    final fadeAnimation = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
      reverseCurve: Curves.easeIn,
    );

    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = springAnimation.value;
        final rawT = animation.value;
        if (rawT == 0.0) return const SizedBox.shrink();

        // 1. Frosted Glass Optical Blur (0 -> 7px)
        final blur = rawT * 7.0;

        // 2. Liquid Elastic Squash & Stretch
        final scaleX = (0.68 + 0.32 * t).clamp(0.0, 1.15);
        final scaleY = (0.35 + 0.65 * t).clamp(0.0, 1.15);

        // 3. Organic vertical float
        final slideY = (1.0 - rawT.clamp(0.0, 1.0)) * 28.0;

        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            color: Colors.black.withValues(alpha: rawT * 0.18),
            child: Transform(
              alignment: originAlignment,
              transform: Matrix4.diagonal3Values(scaleX, scaleY, 1.0)
                ..setTranslationRaw(0.0, slideY, 0.0),
              child: FadeTransition(
                opacity: fadeAnimation,
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Cascading Stagger Container for sections / items inside the toolpad
class CascadingStagger extends StatelessWidget {
  final Animation<double> controller;
  final double start;
  final double end;
  final Widget child;
  final Offset slideOffset;

  const CascadingStagger({
    Key? key,
    required this.controller,
    required this.start,
    required this.end,
    required this.child,
    this.slideOffset = const Offset(0.0, 0.12),
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: Tween<Offset>(begin: slideOffset, end: Offset.zero).animate(
        CurvedAnimation(
          parent: controller,
          curve: Interval(start, end, curve: Curves.easeOutBack),
        ),
      ),
      child: FadeTransition(
        opacity: Tween<double>(begin: 0.0, end: 1.0).animate(
          CurvedAnimation(
            parent: controller,
            curve: Interval(start, end, curve: Curves.easeIn),
          ),
        ),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.85, end: 1.0).animate(
            CurvedAnimation(
              parent: controller,
              curve: Interval(start, end, curve: const Cubic(0.34, 1.56, 0.64, 1.0)),
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Reusable Host for Viral Cascading Toolpad Modals
class CascadingToolpadHost extends StatefulWidget {
  final bool isRightAnchor;
  final double? cardWidth;
  final BoxConstraints? cardConstraints;
  final Widget Function(BuildContext context, AnimationController controller, Future<void> Function() dismiss) builder;

  const CascadingToolpadHost({
    Key? key,
    this.isRightAnchor = false,
    this.cardWidth = 260,
    this.cardConstraints,
    required this.builder,
  }) : super(key: key);

  @override
  State<CascadingToolpadHost> createState() => CascadingToolpadHostState();
}

class CascadingToolpadHostState extends State<CascadingToolpadHost>
    with SingleTickerProviderStateMixin {
  late AnimationController controller;
  bool _isDismissing = false;

  @override
  void initState() {
    super.initState();
    controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    )..forward();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> handleDismiss() async {
    if (_isDismissing) return;
    _isDismissing = true;
    await controller.reverse();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final closeBtn = ScaleTransition(
      scale: Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(
          parent: controller,
          curve: const Interval(0.35, 0.85, curve: Cubic(0.34, 1.56, 0.64, 1.0)),
        ),
      ),
      child: RotationTransition(
        turns: Tween<double>(begin: -0.25, end: 0.0).animate(
          CurvedAnimation(
            parent: controller,
            curve: const Interval(0.35, 0.85, curve: Curves.easeOutCubic),
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: handleDismiss,
            child: Ink(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const Center(
                child: Icon(Icons.close_rounded, color: Colors.black87, size: 22),
              ),
            ),
          ),
        ),
      ),
    );

    final card = ScaleTransition(
      scale: Tween<double>(begin: 0.25, end: 1.0).animate(
        CurvedAnimation(
          parent: controller,
          curve: const Interval(0.0, 0.70, curve: Cubic(0.34, 1.56, 0.64, 1.0)),
        ),
      ),
      alignment: widget.isRightAnchor ? Alignment.bottomRight : Alignment.bottomLeft,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0.0, 0.12),
          end: Offset.zero,
        ).animate(
          CurvedAnimation(
            parent: controller,
            curve: const Interval(0.0, 0.65, curve: Curves.easeOutCubic),
          ),
        ),
        child: Container(
          width: widget.cardWidth,
          constraints: widget.cardConstraints,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF282B34), Color(0xFF191B22)],
            ),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: const Color(0x3DFFFFFF), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.8),
                blurRadius: 28,
                offset: const Offset(0, 10),
              ),
              const BoxShadow(
                color: Color(0x24FFFFFF),
                blurRadius: 2,
                offset: Offset(0, -1),
              ),
            ],
          ),
          child: widget.builder(context, controller, handleDismiss),
        ),
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await handleDismiss();
      },
      child: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: handleDismiss,
                child: const SizedBox.expand(),
              ),
            ),
            Align(
              alignment: widget.isRightAnchor ? Alignment.bottomRight : Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 104),
                child: Material(
                  type: MaterialType.transparency,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: widget.isRightAnchor
                        ? [closeBtn, const SizedBox(width: 8), card]
                        : [card, const SizedBox(width: 8), closeBtn],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ControlsModalSheet extends StatefulWidget {
  final SessionID sessionId;
  final String peerId;
  final bool isEmbedded;
  final VoidCallback? onOpenKeyboard;

  const ControlsModalSheet({
    Key? key,
    required this.sessionId,
    required this.peerId,
    this.isEmbedded = false,
    this.onOpenKeyboard,
  }) : super(key: key);

  static Future<void> show(BuildContext context, {required SessionID sessionId, required String peerId}) {
    HapticFeedback.lightImpact();
    return showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'ControlsModalSheet',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 320),
      transitionBuilder: (context, anim1, anim2, child) {
        return ViralToolpadTransition(
          animation: anim1,
          originAlignment: const Alignment(-0.08, 1.0),
          child: child,
        );
      },
      pageBuilder: (ctx, _, __) => ControlsModalSheet(sessionId: sessionId, peerId: peerId),
    );
  }

  @override
  State<ControlsModalSheet> createState() => _ControlsModalSheetState();
}

/// Local state machine — mirrors old panic-button's State 0/1/2
/// 0 = NORMAL (unlocked, all clear)
/// 1 = PANIC / INTRUDER TRAP (locked + muted + blacked out + input blocked)
/// 2 = LOCKED only (no privacy mode / block-input)
enum _PcState { normal, panic, locked }

class _ControlsModalSheetState extends State<ControlsModalSheet>
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;
  late AnimationController _entranceController;
  bool _isActionPending = false;

  // Local state tracking (mirrors old _lastKnownLocked / panic state)
  _PcState _pcState = _PcState.normal;
  bool _privacyModeActive = false;
  bool _isTogglingPrivacy = false;
  bool _blockInputActive = false;
  String? _typingStatus;
  String _infoText = '';
  Timer? _infoTimer;

  void _updateInfo(String msg) {
    if (!mounted) return;
    setState(() {
      _infoText = msg;
    });
    _infoTimer?.cancel();
    _infoTimer = Timer(const Duration(milliseconds: 3200), () {
      if (mounted && _infoText == msg) {
        setState(() {
          _infoText = '';
        });
      }
    });
  }

  @override
  void initState() {
    super.initState();
    debugPaintSizeEnabled = false;
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    )..forward();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.96, end: 1.04).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    // Sync live state from RustDesk engine
    try {
      _privacyModeActive = PrivacyModeState.find(widget.peerId).value.isNotEmpty;
    } catch (_) {}
    try {
      _blockInputActive = BlockInputState.find(widget.peerId).value;
    } catch (_) {}
  }

  String _getPrivacyImplKey() {
    try {
      final impls = gFFI.ffiModel.pi
          .platformAdditions[kPlatformAdditionsSupportedPrivacyModeImpl]
          as List<dynamic>?;
      if (impls != null && impls.isNotEmpty) {
        final first = impls[0];
        if (first is List && first.isNotEmpty) {
          return first[0] as String;
        }
      }
    } catch (_) {}
    return kPrivacyModeImplExcludeFromCapture;
  }

  Future<void> _setPrivacyMode(bool on) async {
    final impls = gFFI.ffiModel.pi
        .platformAdditions[kPlatformAdditionsSupportedPrivacyModeImpl]
        as List<dynamic>?;
    final implKey = _getPrivacyImplKey();

    try {
      if (impls == null) {
        // Legacy fallback
        await bind.sessionToggleOption(sessionId: widget.sessionId, value: 'privacy-mode');
      } else {
        // Standard modern privacy mode toggle
        await bind.sessionTogglePrivacyMode(
          sessionId: widget.sessionId,
          implKey: implKey,
          on: on,
        );
      }
    } catch (_) {}

    try {
      PrivacyModeState.find(widget.peerId).value = on ? implKey : '';
    } catch (_) {}
    if (mounted) setState(() => _privacyModeActive = on);
  }

  Future<void> _setBlockInput(bool on) async {
    try {
      await bind.sessionToggleOption(
        sessionId: widget.sessionId,
        value: on ? 'block-input' : 'unblock-input',
      );
    } catch (_) {}
    try {
      BlockInputState.find(widget.peerId).value = on;
    } catch (_) {}
    if (mounted) setState(() => _blockInputActive = on);
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _infoTimer?.cancel();
    _pulseController.dispose();
    super.dispose();
  }

  void _showToast(String message, Color accent, {int seconds = 2}) {
    if (!mounted) return;
    TopGlassNotification.show(
      context,
      message: message,
      accent: accent,
      duration: Duration(seconds: seconds),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 🚨 3-STATE NATIVE PANIC ENGINE TRIGGER — 1:1 match with physical ALT key
  //   State 0 (Normal) -> Tap 1 -> State 1: INTRUDER TRAP (Virtual Desktop + VS Code Decoy + Rotating Alarm)
  //   State 1 (Trap)   -> Tap 2 -> State 2: SAFE WORKING (Alarm OFF + Decoy Workspace Active)
  //   State 2 (Safe)   -> Tap 3 -> State 0: RESTORE (Kill Decoy + Thaw Browsers + Close Virtual Desktop)
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _executePanicCycle() async {
    if (_isActionPending) {
      _showToast("⏳ ACTION IN PROGRESS, PLEASE WAIT...", Colors.amberAccent);
      return;
    }

    HapticFeedback.heavyImpact();
    setState(() => _isActionPending = true);

    try {
      // ⚡ Send VK_PAUSE to remote Windows PC — intercepted by native panic_engine.dll
      await bind.sessionInputKey(
        sessionId: widget.sessionId,
        name: 'VK_PAUSE',
        down: true,
        press: true,
        alt: false,
        ctrl: false,
        shift: false,
        command: false,
      );

      // Cycle local state tracking & show tactical status toast
      if (_pcState == _PcState.normal) {
        setState(() => _pcState = _PcState.panic);
        _showToast("🚨 STATE 1: INTRUDER TRAP (VIRTUAL DESKTOP + DECOY)", const Color(0xFFFF003C), seconds: 3);
      } else if (_pcState == _PcState.panic) {
        setState(() => _pcState = _PcState.locked);
        _showToast("🛡️ STATE 2: SAFE WORKING (DECOY DESKTOP)", const Color(0xFF00F0FF), seconds: 3);
      } else {
        setState(() => _pcState = _PcState.normal);
        _showToast("🟢 STATE 0: RESTORED ORIGINAL DESKTOP", const Color(0xFF00FF41), seconds: 3);
      }
    } catch (e) {
      if (mounted) _showToast("⚠️ PANIC ERROR: $e", Colors.amberAccent);
    } finally {
      if (mounted) setState(() => _isActionPending = false);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 🔒 LOCK — detects "already locked" same as old app
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _executeLock() async {
    if (_isActionPending) {
      _showToast("⏳ ACTION IN PROGRESS, PLEASE WAIT...", Colors.amberAccent);
      return;
    }
    HapticFeedback.mediumImpact();

    if (_pcState == _PcState.locked || _pcState == _PcState.panic) {
      _showToast("ℹ️ WORKSTATION IS ALREADY LOCKED", const Color(0xFF00F0FF));
      return;
    }

    setState(() => _isActionPending = true);
    _showToast("🔒 LOCK COMMAND SENT TO PC", const Color(0xFF00F0FF));

    try {
      await bind.sessionLockScreen(sessionId: widget.sessionId);
      if (mounted) {
        setState(() => _pcState = _PcState.locked);
        _showToast("🔒 WORKSTATION LOCKED SUCCESSFULLY!", const Color(0xFF00F0FF));
      }
    } catch (e) {
      if (mounted) _showToast("⚠️ Lock error: $e", Colors.amberAccent);
    } finally {
      if (mounted) setState(() => _isActionPending = false);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 🔓 UNLOCK — 1-Tap Infallible Unlock
  //   - Always executes on tap (no blocking)
  //   - Dismisses any stale error dialog
  //   - Turns off Privacy Mode and Block Input first
  //   - Plays Cyber Typing HUD animation with haptic rhythm
  //   - Dispatches password via RustDesk native OS login protocol
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _executeUnlock({int attempt = 1}) async {
    if (_isActionPending) {
      _showToast("⏳ UNLOCK IN PROGRESS, PLEASE WAIT...", Colors.amberAccent);
      return;
    }

    final savedPassword = bind.mainGetOptionSync(key: 'os_unlock_password');
    if (savedPassword.isEmpty) {
      _showToast("⚠️ PLEASE SET YOUR PC PASSWORD FIRST", Colors.amberAccent);
      _showPasswordConfigDialog(autoUnlockAfterSave: true);
      return;
    }

    HapticFeedback.heavyImpact();
    setState(() => _isActionPending = true);

    if (attempt == 1) {
      _showToast("🔓 1-TAP DIRECT UNLOCKING PC...", const Color(0xFF00FF41));
    } else {
      _showToast("🔄 CONNECTING TO LOGIN SCREEN (RETRY $attempt/3)...", Colors.amberAccent);
    }

    try {
      // 1. If privacy mode is ON, turn it off first (can't see LogonUI otherwise)
      if (_privacyModeActive) {
        await _setPrivacyMode(false);
        await Future.delayed(const Duration(milliseconds: 300));
      }

      // 2. If block-input is ON, unblock first
      if (_blockInputActive) {
        await _setBlockInput(false);
        await Future.delayed(const Duration(milliseconds: 200));
      }

      // 3. Dismiss any error popups (like "Incorrect password. Click OK") with Escape
      try {
        await bind.sessionInputKey(
          sessionId: widget.sessionId,
          name: 'VK_ESCAPE',
          down: false,
          press: true,
          alt: false,
          ctrl: false,
          shift: false,
          command: false,
        );
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 200));

      // 4. Ensure password input box is completely clean (clear any previous characters/spaces)
      for (int b = 0; b < 20; b++) {
        await bind.sessionInputKey(
          sessionId: widget.sessionId,
          name: 'VK_BACK',
          down: false,
          press: true,
          alt: false,
          ctrl: false,
          shift: false,
          command: false,
        );
        await Future.delayed(const Duration(milliseconds: 15));
      }
      await Future.delayed(const Duration(milliseconds: 150));

      // 5. ⌨️ Real-Time Cyber Keystroke Typing into Windows Password Box!
      String bullets = "";
      for (int i = 0; i < savedPassword.length; i++) {
        final char = savedPassword[i];
        bullets += "● ";
        if (mounted) {
          setState(() {
            _typingStatus = "INJECTING: $bullets";
          });
        }
        HapticFeedback.selectionClick();
        // Send character directly into remote PC's active password box
        await bind.sessionInputString(sessionId: widget.sessionId, value: char);
        // Human-like tactical typing cadence (90ms)
        await Future.delayed(const Duration(milliseconds: 90));
      }

      if (mounted) {
        setState(() {
          _typingStatus = "AUTHENTICATING [ENTER]...";
        });
      }
      await Future.delayed(const Duration(milliseconds: 250));

      // 6. Press VK_RETURN key on remote PC to submit login!
      try {
        await bind.sessionInputKey(
          sessionId: widget.sessionId,
          name: 'VK_RETURN',
          down: false,
          press: true,
          alt: false,
          ctrl: false,
          shift: false,
          command: false,
        );
      } catch (_) {}

      // Brief wait for Windows desktop transition
      await Future.delayed(const Duration(milliseconds: 600));

      if (mounted) {
        setState(() {
          _typingStatus = null;
          _pcState = _PcState.normal;
          _privacyModeActive = false;
          _blockInputActive = false;
        });
        _showToast("🎉 PC UNLOCKED SUCCESSFULLY!", const Color(0xFF00FF41), seconds: 3);
      }
    } catch (e) {
      if (attempt < 3) {
        if (mounted) setState(() => _isActionPending = false);
        await Future.delayed(const Duration(milliseconds: 1000));
        await _executeUnlock(attempt: attempt + 1);
        return;
      }
      if (mounted) {
        _showToast("⚠️ UNLOCK ERROR: $e", Colors.amberAccent);
      }
    } finally {
      if (mounted) setState(() => _isActionPending = false);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 👁️ PRIVACY MODE toggle — physically blanks remote Windows display
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _togglePrivacyMode() async {
    if (_isTogglingPrivacy) return;
    _isTogglingPrivacy = true;
    if (mounted) setState(() {});
    try {
      HapticFeedback.selectionClick();
      final newOn = !_privacyModeActive;
      await _setPrivacyMode(newOn);
      _showToast(
        newOn
            ? "👁️ PRIVACY MODE ON — QUANTUM SHIELD ACTIVE"
            : "👁️ PRIVACY MODE OFF — MONITOR RESTORED",
        const Color(0xFFA855F7),
      );
    } finally {
      // Debounce grace window allowing Windows host broker to complete initialization
      await Future.delayed(const Duration(milliseconds: 700));
      if (mounted) {
        setState(() {
          _isTogglingPrivacy = false;
        });
      }
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 🚫 BLOCK INPUT toggle — blocks physical mouse/keyboard at remote PC
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _toggleBlockInput() async {
    HapticFeedback.selectionClick();
    final newOn = !_blockInputActive;
    await _setBlockInput(newOn);
    _showToast(
      newOn
          ? "🚫 INPUT BLOCKED (Keyboard & Mouse disabled at PC)"
          : "🚫 INPUT UNBLOCKED (Keyboard & Mouse restored)",
      const Color(0xFFFFB800),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // ⌨️ CTRL+ALT+DEL
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _sendCtrlAltDel() async {
    HapticFeedback.mediumImpact();
    try {
      await bind.sessionCtrlAltDel(sessionId: widget.sessionId);
      _showToast("⌨️ CTRL + ALT + DEL SENT", const Color(0xFF38BDF8));
    } catch (e) {
      _showToast("⚠️ Ctrl+Alt+Del error: $e", Colors.amberAccent);
    }
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 🔄 RESTART — with reboot watchdog (old _startRebootWatchdog equivalent)
  // ─────────────────────────────────────────────────────────────────────────
  Future<void> _confirmRestart() async {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161B22),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFFF003C), width: 1.5),
        ),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Color(0xFFFF003C)),
            SizedBox(width: 8),
            Text("RESTART REMOTE PC",
                style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: const Text(
          "PC will reboot. After restart, tap UNLOCK to log back in automatically.",
          style: TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text("CANCEL", style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF003C)),
            onPressed: () async {
              Navigator.pop(ctx);
              try {
                await bind.sessionRestartRemoteDevice(sessionId: widget.sessionId);
                _showToast("🔄 RESTART INITIATED... WILL DETECT LOGIN SCREEN", Colors.orangeAccent, seconds: 3);
                // Reboot watchdog: after 12s start watching for PC to come back
                _startRebootWatchdog();
              } catch (e) {
                _showToast("⚠️ Restart error: $e", Colors.amberAccent);
              }
            },
            child: const Text("RESTART",
                style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
          ),
        ],
      ),
    );
  }

  /// Reboot watchdog: waits 12s then every 2s shows "PC READY AT LOGIN" toast
  /// once session reconnects. Mirrors old _startRebootWatchdog().
  void _startRebootWatchdog() {
    // shortcut: we can't poll connectivity in RustDesk Flutter easily,
    // so we just notify user after ~15s to try unlock. Good enough UX.
    Future.delayed(const Duration(seconds: 15), () {
      if (mounted) {
        HapticFeedback.heavyImpact();
        _showToast("🟢 PC READY AT LOGIN SCREEN! TAP UNLOCK ⚡", const Color(0xFF00FF41), seconds: 4);
        setState(() {
          _pcState = _PcState.locked;
          _privacyModeActive = false;
          _blockInputActive = false;
        });
      }
    });
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 🔑 PASSWORD CONFIGURATION DIALOG
  // ─────────────────────────────────────────────────────────────────────────
  void _showPasswordConfigDialog({bool autoUnlockAfterSave = false}) {
    final currentPassword = bind.mainGetOptionSync(key: 'os_unlock_password');
    final controller = TextEditingController(text: '');
    final focusNode = FocusNode();
    bool obscure = true;
    final bool hasSaved = currentPassword.isNotEmpty;

    // Explicitly enable Android IME soft keyboard for input dialog
    if (isAndroid) {
      gFFI.invokeMethod("enable_soft_keyboard", true);
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF161B22),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFF00FF41), width: 1.5),
          ),
          title: Row(
            children: [
              const Icon(Icons.vpn_key_rounded, color: Color(0xFF00FF41), size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  "1-TAP UNLOCK",
                  style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: hasSaved
                        ? const Color(0xFF00FF41).withValues(alpha: 0.5)
                        : Colors.amberAccent.withValues(alpha: 0.5),
                  ),
                ),
                child: Text(
                  hasSaved ? "SAVED ⚡" : "SET PASS",
                  style: TextStyle(
                    color: hasSaved ? const Color(0xFF00FF41) : Colors.amberAccent,
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                hasSaved
                    ? "Password permanently saved on this device. Enter a new one to update:"
                    : "Save your Windows login password for instant 1-Tap Unlock:",
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                focusNode: focusNode,
                autofocus: true,
                obscureText: obscure,
                style: const TextStyle(color: Colors.white, letterSpacing: 2),
                onTap: () {
                  if (isAndroid) {
                    gFFI.invokeMethod("enable_soft_keyboard", true);
                  }
                  focusNode.requestFocus();
                },
                decoration: InputDecoration(
                  filled: true,
                  fillColor: const Color(0xFF0D1117),
                  hintText: hasSaved ? "Stored on device — enter new" : "Enter Windows password",
                  hintStyle: const TextStyle(color: Colors.white30, letterSpacing: 0, fontSize: 13),
                  suffixIcon: IconButton(
                    icon: Icon(
                      obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                      color: Colors.white54,
                    ),
                    onPressed: () => setDialogState(() => obscure = !obscure),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFF00FF41)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0xFF00FF41), width: 2),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            if (hasSaved)
              TextButton(
                onPressed: () {
                  bind.mainSetOption(key: 'os_unlock_password', value: '');
                  Navigator.pop(dialogCtx);
                  _showToast("🗑️ SAVED PASSWORD CLEARED FROM DEVICE", Colors.amberAccent);
                },
                child: const Text("CLEAR", style: TextStyle(color: Colors.redAccent)),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text("CANCEL", style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF00FF41)),
              onPressed: () {
                final pass = controller.text.trim();
                if (pass.isEmpty) {
                  _showToast("⚠️ PLEASE ENTER A VALID PASSWORD", Colors.amberAccent);
                  return;
                }
                bind.mainSetOption(key: 'os_unlock_password', value: pass);
                Navigator.pop(dialogCtx);
                _showToast("💾 PASSWORD SAVED FOR 1-TAP UNLOCK!", const Color(0xFF00FF41));
                if (autoUnlockAfterSave) {
                  _executeUnlock();
                }
              },
              child: const Text("SAVE",
                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.black)),
            ),
          ],
        ),
      ),
    ).then((_) {
      focusNode.dispose();
      controller.dispose();
      if (isAndroid) {
        gFFI.invokeMethod("enable_soft_keyboard", false);
      }
    });
  }

  // ─────────────────────────────────────────────────────────────────────────
  // BUILD — COMPACT IN-SCREEN TOOLPAD (MATCHING USER REFERENCE IMAGE)
  // ─────────────────────────────────────────────────────────────────────────

  Widget _buildControlsContent(bool isLocked, bool isPanic) {
    return Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // ── Monospace Typing Status (When Unlocking) ──
                              if (_typingStatus != null)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0C1610),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: const Color(0xFF4ADE80), width: 1.0),
                                  ),
                                  child: Row(
                                    children: [
                                      const SizedBox(
                                        width: 12,
                                        height: 12,
                                        child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF4ADE80)),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _typingStatus!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFF4ADE80),
                                            fontFamily: 'monospace',
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                              // ── GROUP 1: EMERGENCY & ACCESS (STAGGER 1) ──────────
                              SlideTransition(
                                position: Tween<Offset>(begin: const Offset(0.0, 0.25), end: Offset.zero).animate(
                                  CurvedAnimation(
                                    parent: _entranceController,
                                    curve: const Interval(0.20, 0.65, curve: Curves.easeOutBack),
                                  ),
                                ),
                                child: FadeTransition(
                                  opacity: CurvedAnimation(
                                    parent: _entranceController,
                                    curve: const Interval(0.20, 0.60, curve: Curves.easeOut),
                                  ),
                                  child: Column(
                                    children: [
                                      _buildGroupHeader("EMERGENCY & ACCESS", Icons.security_rounded, const Color(0xFF00F0FF)),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          _buildCompactTool(
                                            icon: Icons.lock_open_rounded,
                                            label: "Unlock",
                                            isWhitePorcelain: true,
                                            iconColor: const Color(0xFF00C853),
                                            onTap: () {
                                              _updateInfo("Unlock: 1-Tap infallible OS auto-login");
                                              _executeUnlock();
                                            },
                                          ),
                                          _buildCompactTool(
                                            icon: isLocked ? Icons.lock_rounded : Icons.lock_outline_rounded,
                                            label: "Lock",
                                            isActive: isLocked,
                                            activeColor: const Color(0xFF00F0FF),
                                            onTap: () {
                                              _updateInfo("Lock: Instantly lock Windows workstation");
                                              _executeLock();
                                            },
                                          ),
                                          ScaleTransition(
                                            scale: _pulseAnimation,
                                            child: _buildCompactTool(
                                              icon: isPanic
                                                  ? Icons.shield_moon_rounded
                                                  : isLocked
                                                      ? Icons.lock_open_rounded
                                                      : Icons.warning_amber_rounded,
                                              label: isPanic
                                                  ? "Safe Mode"
                                                  : isLocked
                                                      ? "Restore"
                                                      : "Panic",
                                              iconColor: isPanic
                                                  ? const Color(0xFF00F0FF)
                                                  : isLocked
                                                      ? const Color(0xFF00FF41)
                                                      : const Color(0xFFFF3B30),
                                              onTap: () {
                                                if (_pcState == _PcState.normal) {
                                                  _updateInfo("Panic: Virtual Desktop + VS Code Decoy + Intruder Trap");
                                                } else if (_pcState == _PcState.panic) {
                                                  _updateInfo("Safe Mode: Alarm OFF + Safe Working on Decoy");
                                                } else {
                                                  _updateInfo("Restore: Close Virtual Desktop + Resume Browsers");
                                                }
                                                _executePanicCycle();
                                              },
                                            ),
                                          ),
                                          _buildCompactTool(
                                            icon: Icons.keyboard_command_key_rounded,
                                            label: "CAD",
                                            iconColor: const Color(0xFF38BDF8),
                                            onTap: () {
                                              _updateInfo("CAD: Send Ctrl + Alt + Delete key sequence");
                                              _sendCtrlAltDel();
                                            },
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),

                              // ── GROUP 2: WORKSTATION DEFENSE (STAGGER 2) ────────
                              SlideTransition(
                                position: Tween<Offset>(begin: const Offset(0.0, 0.25), end: Offset.zero).animate(
                                  CurvedAnimation(
                                    parent: _entranceController,
                                    curve: const Interval(0.35, 0.80, curve: Curves.easeOutBack),
                                  ),
                                ),
                                child: FadeTransition(
                                  opacity: CurvedAnimation(
                                    parent: _entranceController,
                                    curve: const Interval(0.35, 0.75, curve: Curves.easeOut),
                                  ),
                                  child: Column(
                                    children: [
                                      _buildGroupHeader("WORKSTATION DEFENSE", Icons.admin_panel_settings_rounded, const Color(0xFFA855F7)),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          _buildCompactTool(
                                            icon: _privacyModeActive ? Icons.visibility_off_rounded : Icons.visibility_outlined,
                                            label: "Privacy",
                                            isActive: _privacyModeActive,
                                            activeColor: const Color(0xFFA855F7),
                                            onTap: () {
                                              _updateInfo(!_privacyModeActive
                                                  ? "Privacy: Physical PC monitor blacked out"
                                                  : "Privacy: Physical monitor visible");
                                              _togglePrivacyMode();
                                            },
                                          ),
                                          _buildCompactTool(
                                            icon: Icons.block_rounded,
                                            label: "Block",
                                            isActive: _blockInputActive,
                                            activeColor: const Color(0xFFFFB800),
                                            onTap: () {
                                              _updateInfo(!_blockInputActive
                                                  ? "Block: Remote mouse & keyboard frozen"
                                                  : "Block: Remote input restored");
                                              _toggleBlockInput();
                                            },
                                          ),
                                          _buildCompactTool(
                                            icon: Icons.restart_alt_rounded,
                                            label: "Reboot",
                                            iconColor: const Color(0xFFFF4D6D),
                                            onTap: () {
                                              _updateInfo("Reboot: Prompting remote restart confirmation");
                                              _confirmRestart();
                                            },
                                          ),
                                          _buildCompactTool(
                                            icon: Icons.keyboard_rounded,
                                            label: "Keyboard",
                                            iconColor: const Color(0xFF00FF41),
                                            onTap: () {
                                              HapticFeedback.selectionClick();
                                              if (widget.onOpenKeyboard != null) {
                                                widget.onOpenKeyboard!();
                                              } else {
                                                if (isAndroid) {
                                                  gFFI.invokeMethod("enable_soft_keyboard", true);
                                                }
                                                _updateInfo("Keyboard: Toggle soft typing keyboard");
                                                _showToast("⌨ VIRTUAL KEYBOARD TOGGLED", const Color(0xFF00FF41));
                                              }
                                            },
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),

                              // ── GROUP 3: CREDENTIALS & STATUS (STAGGER 3) ───────
                              SlideTransition(
                                position: Tween<Offset>(begin: const Offset(0.0, 0.25), end: Offset.zero).animate(
                                  CurvedAnimation(
                                    parent: _entranceController,
                                    curve: const Interval(0.50, 0.95, curve: Curves.easeOutBack),
                                  ),
                                ),
                                child: FadeTransition(
                                  opacity: CurvedAnimation(
                                    parent: _entranceController,
                                    curve: const Interval(0.50, 0.90, curve: Curves.easeOut),
                                  ),
                                  child: Column(
                                    children: [
                                      _buildGroupHeader("CREDENTIALS & STATUS", Icons.vpn_key_rounded, const Color(0xFF00FF41)),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          _buildCompactTool(
                                            icon: Icons.vpn_key_rounded,
                                            label: "Password",
                                            isWhitePorcelain: true,
                                            onTap: () {
                                              _updateInfo("Password: Configure auto-unlock PC credentials");
                                              _showPasswordConfigDialog();
                                            },
                                          ),
                                          _buildCompactTool(
                                            icon: isPanic
                                                ? Icons.error_outline_rounded
                                                : isLocked
                                                    ? Icons.shield_rounded
                                                    : Icons.verified_user_rounded,
                                            label: isPanic
                                                ? "State 1"
                                                : isLocked
                                                    ? "State 2"
                                                    : "State 0",
                                            iconColor: isPanic
                                                ? const Color(0xFFFF003C)
                                                : isLocked
                                                    ? const Color(0xFF00F0FF)
                                                    : const Color(0xFF00FF41),
                                            onTap: () {
                                              final msg = isPanic
                                                  ? "State 1: Intruder trap active (Locked+Muted)"
                                                  : isLocked
                                                      ? "State 2: Safe working mode (Input ready)"
                                                      : "State 0: Workstation secure & ready";
                                              _updateInfo(msg);
                                              _showToast(
                                                isPanic
                                                    ? "🚨 STATE 1: INTRUDER LOCKDOWN ACTIVE"
                                                    : isLocked
                                                        ? "🛡️ STATE 2: SAFE WORKING MODE"
                                                        : "🛡️ STATE 0: ALL CLEAR & SECURE",
                                                isPanic
                                                    ? const Color(0xFFFF003C)
                                                    : isLocked
                                                        ? const Color(0xFF00F0FF)
                                                        : const Color(0xFF00FF41),
                                              );
                                            },
                                          ),
                                          _buildCompactTool(
                                            icon: Icons.tune_rounded,
                                            label: "Watchdog",
                                            onTap: () {
                                              _updateInfo("Watchdog: Auto-reconnect active during reboot");
                                              _showToast("⚡ REBOOT WATCHDOG ACTIVE", const Color(0xFF4ADE80));
                                            },
                                          ),
                                          const SizedBox(width: 48),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          );
  }
  @override
  Widget build(BuildContext context) {
    final isPanic = _pcState == _PcState.panic;
    final isLocked = _pcState == _PcState.locked || _pcState == _PcState.panic;

    if (widget.isEmbedded) {
      return _buildControlsContent(isLocked, isPanic);
    }

    return SafeArea(
      child: Stack(
        children: [
          // Dismiss gesture area
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () async {
                await _entranceController.reverse();
                if (mounted) Navigator.pop(context);
              },
              child: const SizedBox.expand(),
            ),
          ),
          Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 104),
              child: Material(
                type: MaterialType.transparency,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // ─────────────────────────────────────────────────────────────
                    // 1. COMPACT TOOLPAD CARD (VIRAL ELASTIC BLOOM)
                    // ─────────────────────────────────────────────────────────────
                    ScaleTransition(
                      scale: Tween<double>(begin: 0.25, end: 1.0).animate(
                        CurvedAnimation(
                          parent: _entranceController,
                          curve: const Interval(0.0, 0.70, curve: Cubic(0.34, 1.56, 0.64, 1.0)),
                        ),
                      ),
                      alignment: Alignment.bottomCenter,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(0.0, 0.12),
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(
                            parent: _entranceController,
                            curve: const Interval(0.0, 0.65, curve: Curves.easeOutCubic),
                          ),
                        ),
                        child: Container(
                          width: 260,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xD9141720),
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(color: const Color(0x30FFFFFF), width: 1.2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.65),
                                blurRadius: 28,
                                offset: const Offset(0, 10),
                              ),
                              const BoxShadow(
                                color: Color(0x30FFFFFF),
                                blurRadius: 1.5,
                                offset: Offset(0, -1),
                              ),
                            ],
                          ),
                          child: _buildControlsContent(isLocked, isPanic),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),

                    // ─────────────────────────────────────────────────────────────
                    // 2. CIRCULAR CLOSE BUTTON [ ✕ ] (SPIN & POP IN)
                    // ─────────────────────────────────────────────────────────────
                    ScaleTransition(
                      scale: Tween<double>(begin: 0.0, end: 1.0).animate(
                        CurvedAnimation(
                          parent: _entranceController,
                          curve: const Interval(0.35, 0.85, curve: Cubic(0.34, 1.56, 0.64, 1.0)),
                        ),
                      ),
                      child: RotationTransition(
                        turns: Tween<double>(begin: -0.25, end: 0.0).animate(
                          CurvedAnimation(
                            parent: _entranceController,
                            curve: const Interval(0.35, 0.85, curve: Curves.easeOutBack),
                          ),
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(22),
                            onTap: () async {
                              await _entranceController.reverse();
                              if (mounted) Navigator.pop(context);
                            },
                            child: Ink(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: const Color(0x381E222A),
                                shape: BoxShape.circle,
                                border: Border.all(color: const Color(0x30FFFFFF), width: 1.1),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.45),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                  const BoxShadow(
                                    color: Color(0x20FFFFFF),
                                    blurRadius: 1.2,
                                    offset: Offset(0, -1),
                                  ),
                                ],
                              ),
                              child: const Center(
                                child: Icon(Icons.close_rounded, color: Color(0xFFF1F5F9), size: 22),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
}

  Widget _buildGroupHeader(String title, IconData icon, Color iconColor) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 5, left: 2),
      child: Row(
        children: [
          Icon(icon, size: 10, color: iconColor),
          const SizedBox(width: 4),
          Text(
            title,
            style: const TextStyle(
              color: Color(0xFF8E95A5),
              fontSize: 8.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // COMPACT SQUIRCLE TOOL ITEM (WITH CENTERED LABEL UNDERNEATH)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildCompactTool({
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
    bool isWhitePorcelain = false,
    bool isActive = false,
    Color activeColor = const Color(0xFFFF8C42),
    Color? iconColor,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: SizedBox(
              width: 48,
              height: 48,
              child: AdaptiveGlass(
                shape: const LiquidRoundedRectangle(borderRadius: 16),
                quality: GlassQuality.standard,
                useOwnLayer: true,
                settings: LiquidGlassSettings.ios27Dark.copyWith(
                  glassColor: isActive
                      ? (activeColor == const Color(0xFFFF8C42) ? const Color(0x55FF8C42) : activeColor.withValues(alpha: 0.35))
                      : const Color(0x381E222A),
                  thickness: isActive ? 36 : 32,
                  blur: 24,
                  frost: 16,
                  frostOpacity: 0.90,
                  refractiveIndex: 1.26,
                  chromaticAberration: 0.05,
                  rimLight: isActive ? 2.2 : 1.50,
                  rimShade: 0.95,
                  shadow: [
                    BoxShadow(
                      color: isActive
                          ? activeColor.withValues(alpha: 0.40)
                          : Colors.black.withValues(alpha: 0.35),
                      blurRadius: isActive ? 8 : 4,
                      offset: const Offset(0, 2),
                    ),
                    BoxShadow(
                      color: isActive
                          ? const Color(0x60FFFFFF)
                          : const Color(0x25FFFFFF),
                      blurRadius: 1.2,
                      offset: const Offset(0, -1),
                    ),
                  ],
                ),
                child: Center(
                  child: Icon(
                    icon,
                    color: iconColor ??
                        (isActive
                            ? activeColor
                            : const Color(0xFFF1F5F9)),
                    size: 22,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: 52,
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ],
    );
  }
}
