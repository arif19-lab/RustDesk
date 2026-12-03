import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common/shared_state.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart';
import 'package:flutter_hbb/gemini/gemini.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'package:flutter_hbb/mobile/widgets/gesture_help.dart';
import 'package:flutter_hbb/models/chat_model.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:flutter_svg/svg.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import '../../common.dart';
import '../../common/widgets/overlay.dart';
import '../../common/widgets/dialog.dart';
import '../../common/widgets/remote_input.dart';
import '../../models/input_model.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';
import '../../models/shortcut_model.dart';
import '../../utils/image.dart';
import '../widgets/custom_scale_widget.dart';
import '../widgets/dialog.dart';
import 'controls_page.dart';
import '../widgets/top_glass_notification.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse.dart';
import 'package:flutter_hbb/mobile/widgets/floating_mouse_widgets.dart';

final initText = '1' * 1024;

// Workaround for Android (default input method, Microsoft SwiftKey keyboard) when using physical keyboard.
// When connecting a physical keyboard, `KeyEvent.physicalKey.usbHidUsage` are wrong is using Microsoft SwiftKey keyboard.
// https://github.com/flutter/flutter/issues/159384
// https://github.com/flutter/flutter/issues/159383
void _disableAndroidSoftKeyboard({bool? isKeyboardVisible}) {
  if (isAndroid) {
    if (isKeyboardVisible != true) {
      // `enable_soft_keyboard` will be set to `true` when clicking the keyboard icon, in `openKeyboard()`.
      gFFI.invokeMethod("enable_soft_keyboard", false);
    }
  }
}

bool handleMobileLocalKeyEvent(KeyEvent event,
    {required bool remoteFocused, required InputModel inputModel}) {
  if (event is KeyUpEvent && inputModel.isViewOnly) {
    // View-only skips normal modifier cleanup; stale physical keys would
    // otherwise look like touch selections in the input helper.
    inputModel.handleKeyUpEventModifiers(event);
  }
  if (!remoteFocused &&
      event is KeyUpEvent &&
      const [
        PhysicalKeyboardKey.controlLeft,
        PhysicalKeyboardKey.controlRight,
        PhysicalKeyboardKey.altLeft,
        PhysicalKeyboardKey.altRight,
        PhysicalKeyboardKey.shiftLeft,
        PhysicalKeyboardKey.shiftRight,
        PhysicalKeyboardKey.metaLeft,
        PhysicalKeyboardKey.metaRight,
      ].contains(event.physicalKey)) {
    // Local UI may consume key-ups while the remote input path still owns
    // the modifiers pressed before focus moved.
    inputModel.handleKeyEvent(event);
  }
  return false;
}

class RemotePage extends StatefulWidget {
  RemotePage(
      {Key? key,
      required this.id,
      this.loginMethod = '',
      this.password,
      this.isSharedPassword,
      this.forceRelay})
      : super(key: key);

  final String id;
  final String loginMethod;
  final String? password;
  final bool? isSharedPassword;
  final bool? forceRelay;

  @override
  State<RemotePage> createState() => _RemotePageState(id);
}

class _RemotePageState extends State<RemotePage> with WidgetsBindingObserver, TickerProviderStateMixin {
  Timer? _timer;
  bool _showBar = !isWebDesktop;
  bool _showGestureHelp = false;
  String _value = '';
  Orientation? _currentOrientation;
  AnimationController? _dockMorphController;
  Animation<double>? _dockCurved;

  AnimationController get _morphCtrl {
    if (_dockMorphController == null) _initDockAnimation();
    return _dockMorphController!;
  }

  Animation<double> get _morphCurvedAnim {
    if (_dockCurved == null) _initDockAnimation();
    return _dockCurved!;
  }

  void _initDockAnimation() {
    _dockMorphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
      reverseDuration: const Duration(milliseconds: 300),
    );
    _dockCurved = CurvedAnimation(
      parent: _dockMorphController!,
      curve: Curves.easeOutQuart,
      reverseCurve: Curves.easeInQuart,
    );
  }

  AnimationController? _extraBtnReactionController;
  AnimationController get _extraBtnCtrl {
    if (_extraBtnReactionController == null) _initExtraBtnAnimation();
    return _extraBtnReactionController!;
  }

  void _initExtraBtnAnimation() {
    _extraBtnReactionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
  }
  int _activePanelIndex = -1; // -1: collapsed, 0: Display, 1: Chat, 2: Controls, 3: More
  int _displayedPanelIndex = -1; // Tracks panel during smooth open/close morphing transitions
  final _uniqueKey = UniqueKey();
  Timer? _iosKeyboardWorkaroundTimer;

  final _blockableOverlayState = BlockableOverlayState();

  final keyboardVisibilityController = KeyboardVisibilityController();
  late final StreamSubscription<bool> keyboardSubscription;
  final FocusNode _mobileFocusNode = FocusNode();
  final FocusNode _physicalFocusNode = FocusNode();
  var _showEdit = false; // use soft keyboard

  Worker? _waylandKeyboardGateWorker;
  bool _waylandKeyboardGateInitialized = false;

  InputModel get inputModel => gFFI.inputModel;
  SessionID get sessionId => gFFI.sessionId;

  final TextEditingController _textController =
      TextEditingController(text: initText);

  _RemotePageState(String id) {
    initSharedStates(id);
    gFFI.chatModel.voiceCallStatus.value = VoiceCallStatus.notStarted;
    GeminiLiveService.instance.activeRemoteSessionId = sessionId;
    gFFI.dialogManager.loadMobileActionsOverlayVisible();
  }

  @override
  void initState() {
    super.initState();
    try {
      LiquidGlassWidgets.initialize(enablePerformanceMonitor: false);
    } catch (_) {}
    _initDockAnimation();
    gFFI.ffiModel.updateEventListener(sessionId, widget.id);
    gFFI.start(
      widget.id,
      loginMethod: widget.loginMethod,
      password: widget.password,
      isSharedPassword: widget.isSharedPassword,
      forceRelay: widget.forceRelay,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
      gFFI.dialogManager
          .showLoading(translate('Connecting...'), onCancel: closeConnection);
    });
    WakelockManager.enable(_uniqueKey);
    _physicalFocusNode.requestFocus();
    HardwareKeyboard.instance.addHandler(_handleLocalKeyEvent);
    gFFI.inputModel.resetModifiers();
    gFFI.inputModel.listenToMouse(true);
    gFFI.qualityMonitorModel.checkShowQualityMonitor(sessionId);
    keyboardSubscription =
        keyboardVisibilityController.onChange.listen(onSoftKeyboardChanged);
    gFFI.chatModel
        .changeCurrentKey(MessageKey(widget.id, ChatModel.clientModeID));
    _blockableOverlayState.applyFfi(gFFI);
    gFFI.imageModel.addCallbackOnFirstImage((String peerId) {
      gFFI.recordingModel
          .updateStatus(bind.sessionGetIsRecording(sessionId: gFFI.sessionId));
      if (gFFI.recordingModel.start) {
        showToast(translate('Automatically record outgoing sessions'));
      }
      if (isMobile) {
        bind.sessionSetViewStyle(sessionId: gFFI.sessionId, value: kRemoteViewStyleAdaptive)
            .then((_) => gFFI.canvasModel.resetToMinScale());
        gFFI.ffiModel.virtualMouseMode.setShowVirtualMouse(true);
      }
      _disableAndroidSoftKeyboard(
          isKeyboardVisible: keyboardVisibilityController.isVisible);
      // Seed shortcut action callbacks once the session is ready, so that
      // global keyboard shortcuts work even if the user never opens the
      // toolbar menu. The returned list is intentionally discarded — the
      // side effect of registering callbacks (inside toolbarControls) is
      // what we want here.
      if (mounted) {
        toolbarControls(context, widget.id, gFFI);
        // Mobile has no DesktopTabController, so tab-switch shortcuts will
        // log a no-handler debug line if a user binds one.
        registerSessionShortcutActions(gFFI);
        _registerMobileChatShortcut();
        registerToolbarShortcuts(context, widget.id, gFFI);
      }
    });
    WidgetsBinding.instance.addObserver(this);

    inputModel.keyboardInputAllowed = true;

    // Wayland sessions may use clipboard-based text input on the controlled side.
    // Require explicit user confirmation before allowing soft-keyboard and
    // clipboard-assisted text input. Physical keyboard events are not gated here.
    _waylandKeyboardGateWorker = ever(gFFI.ffiModel.pi.isSet, (bool isSet) {
      if (isSet) {
        _initWaylandKeyboardGateIfNeeded();
      }
    });
    if (gFFI.ffiModel.pi.isSet.value) {
      _initWaylandKeyboardGateIfNeeded();
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    setState(() {});
  }

  @override
  Future<void> dispose() async {
    HardwareKeyboard.instance.removeHandler(_handleLocalKeyEvent);
    WidgetsBinding.instance.removeObserver(this);
    // Close the session up-front. `gFFI.close()` below only calls `sessionClose`
    // after several awaits (canvas save, image update, the `enable_soft_keyboard`
    // platform call), so if the app is backgrounded while this page is disposing,
    // dispose can be suspended before reaching it and the connection is never torn
    // down. The reconnect then re-attaches to the leaked session and is stuck on
    // "Connecting...". Dispatching it here makes teardown happen synchronously on
    // pop; the `sessionClose` in `gFFI.close()` becomes a no-op once removed.
    unawaited(bind.sessionClose(sessionId: sessionId));
    // https://github.com/flutter/flutter/issues/64935
    _morphCtrl.dispose();
    _extraBtnReactionController?.dispose();
    super.dispose();
    gFFI.dialogManager.hideMobileActionsOverlay(store: false);
    if (GeminiLiveService.instance.activeRemoteSessionId == sessionId) {
      GeminiLiveService.instance.activeRemoteSessionId = null;
    }
    gFFI.inputModel.listenToMouse(false);
    gFFI.imageModel.disposeImage();
    gFFI.cursorModel.disposeImages();
    await gFFI.invokeMethod("enable_soft_keyboard", true);
    _mobileFocusNode.dispose();
    _physicalFocusNode.dispose();
    clearWaylandKeyboardPromptSuppressedForConnection(sessionId.toString());
    _waylandKeyboardGateWorker?.dispose();
    inputModel.keyboardInputAllowed = true;
    await gFFI.close();
    _timer?.cancel();
    _iosKeyboardWorkaroundTimer?.cancel();
    gFFI.dialogManager.dismissAll();
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
        overlays: SystemUiOverlay.values);
    WakelockManager.disable(_uniqueKey);
    await keyboardSubscription.cancel();
    removeSharedStates(widget.id);
    // `on_voice_call_closed` should be called when the connection is ended.
    // The inner logic of `on_voice_call_closed` will check if the voice call is active.
    // Only one client is considered here for now.
    gFFI.chatModel.onVoiceCallClosed("End connection");
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      trySyncClipboard();
    }
  }

  // For client side
  // When swithing from other app to this app, try to sync clipboard.
  void trySyncClipboard() {
    gFFI.invokeMethod("try_sync_clipboard");
  }

  bool _shouldGateKeyboardForWayland() {
    if (!(isAndroid || isIOS)) return false;
    final pi = gFFI.ffiModel.pi;
    return pi.platform == kPeerPlatformLinux && pi.isWayland;
  }

  void _initWaylandKeyboardGateIfNeeded() {
    if (!mounted) return;
    if (_waylandKeyboardGateInitialized) return;
    if (!_shouldGateKeyboardForWayland()) return;

    _waylandKeyboardGateInitialized = true;

    final allowWaylandKeyboard =
        mainGetPeerBoolOptionSync(widget.id, kPeerOptionAllowWaylandKeyboard);
    if (!shouldShowWaylandKeyboardPrompt(
      connectionId: sessionId.toString(),
      isWaylandPeer: _shouldGateKeyboardForWayland(),
      allowWaylandKeyboardRemembered: allowWaylandKeyboard,
    )) {
      inputModel.keyboardInputAllowed = true;
      return;
    }

    inputModel.keyboardInputAllowed = false;

    // Ensure soft keyboard is not active before user confirms.
    _showEdit = false;
    gFFI.invokeMethod("enable_soft_keyboard", false);
    _mobileFocusNode.unfocus();
    _physicalFocusNode.requestFocus();
    setState(() {});
  }

  // to-do: It should be better to use transparent color instead of the bgColor.
  // But for now, the transparent color will cause the canvas to be white.
  // I'm sure that the white color is caused by the Overlay widget in BlockableOverlay.
  // But I don't know why and how to fix it.
  Widget emptyOverlay(Color bgColor) => BlockableOverlay(
        /// the Overlay key will be set with _blockableOverlayState in BlockableOverlay
        /// see override build() in [BlockableOverlay]
        state: _blockableOverlayState,
        underlying: Container(
          color: bgColor,
        ),
      );

  void onSoftKeyboardChanged(bool visible) {
    if (!visible) {
      if (isMobile) {
        gFFI.canvasModel.setKeyboardHeight(0.0);
      }
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
      // [pi.version.isNotEmpty] -> check ready or not, avoid login without soft-keyboard
      if (gFFI.chatModel.chatWindowOverlayEntry == null &&
          gFFI.ffiModel.pi.version.isNotEmpty) {
        gFFI.invokeMethod("enable_soft_keyboard", false);
      }

      // Workaround for iOS: physical keyboard input fails after virtual keyboard is hidden
      // https://github.com/flutter/flutter/issues/39900
      // https://github.com/rustdesk/rustdesk/discussions/11843#discussioncomment-13499698 - Virtual keyboard issue
      if (isIOS) {
        _iosKeyboardWorkaroundTimer?.cancel();
        _iosKeyboardWorkaroundTimer = Timer(Duration(milliseconds: 100), () {
          if (!mounted || gFFI.chatModel.inputNode.hasFocus) return;
          _physicalFocusNode.unfocus();
          _iosKeyboardWorkaroundTimer = Timer(Duration(milliseconds: 50), () {
            if (!mounted || gFFI.chatModel.inputNode.hasFocus) return;
            _physicalFocusNode.requestFocus();
          });
        });
      }
    } else {
      _iosKeyboardWorkaroundTimer?.cancel();
      _iosKeyboardWorkaroundTimer = null;
      _timer?.cancel();
      _timer = Timer(kMobileDelaySoftKeyboardFocus, () {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
            overlays: SystemUiOverlay.values);
        _mobileFocusNode.requestFocus();
      });
    }
    // update for Scaffold
    setState(() {});
  }

  void _handleIOSSoftKeyboardInput(String newValue) {
    var oldValue = _value;
    _value = newValue;
    var i = newValue.length - 1;
    for (; i >= 0 && newValue[i] != '1'; --i) {}
    var j = oldValue.length - 1;
    for (; j >= 0 && oldValue[j] != '1'; --j) {}
    if (i < j) j = i;
    var subNewValue = newValue.substring(j + 1);
    var subOldValue = oldValue.substring(j + 1);

    // get common prefix of subNewValue and subOldValue
    var common = 0;
    for (;
        common < subOldValue.length &&
            common < subNewValue.length &&
            subNewValue[common] == subOldValue[common];
        ++common) {}

    // get newStr from subNewValue
    var newStr = "";
    if (subNewValue.length > common) {
      newStr = subNewValue.substring(common);
    }

    // Set the value to the old value and early return if is still composing. (1 && 2)
    // 1. The composing range is valid
    // 2. The new string is shorter than the composing range.
    if (_textController.value.isComposingRangeValid) {
      final composingLength = _textController.value.composing.end -
          _textController.value.composing.start;
      if (composingLength > newStr.length) {
        _value = oldValue;
        return;
      }
    }

    // Delete the different part in the old value.
    for (i = 0; i < subOldValue.length - common; ++i) {
      inputModel.inputKey('VK_BACK');
    }

    // Input the new string.
    if (newStr.length > 1) {
      bind.sessionInputString(sessionId: sessionId, value: newStr);
    } else {
      inputChar(newStr);
    }
  }

  void _handleNonIOSSoftKeyboardInput(String newValue) {
    var oldValue = _value;
    _value = newValue;
    if (oldValue.isNotEmpty &&
        newValue.isNotEmpty &&
        oldValue[0] == '1' &&
        newValue[0] != '1') {
      // clipboard
      oldValue = '';
    }
    // This length-only diff assumes the IME appends at the end. If an IME
    // leaves the caret inside paired punctuation, later insertions can replay
    // the closing symbol: "()" -> "(a)" sends ")" instead of "a". This is a
    // client text-diff issue, independent of the host keyboard layout.
    if (newValue.length == oldValue.length) {
      // ?
    } else if (newValue.length < oldValue.length) {
      final char = 'VK_BACK';
      inputModel.inputKey(char);
    } else {
      final content = newValue.substring(oldValue.length);
      if (content.length > 1) {
        if (oldValue != '' &&
            content.length == 2 &&
            (content == '""' ||
                content == '()' ||
                content == '[]' ||
                content == '<>' ||
                content == "{}" ||
                content == '”“' ||
                content == '《》' ||
                content == '（）' ||
                content == '【】')) {
          // can not only input content[0], because when input ], [ are also auo insert, which cause ] never be input
          bind.sessionInputString(sessionId: sessionId, value: content);
          _openKeyboardUnlocked();
          return;
        }
        bind.sessionInputString(sessionId: sessionId, value: content);
      } else {
        inputChar(content);
      }
    }
  }

  // handle mobile virtual keyboard
  void handleSoftKeyboardInput(String newValue) {
    if (!inputModel.keyboardInputAllowed) {
      return;
    }
    if (isIOS) {
      _handleIOSSoftKeyboardInput(newValue);
    } else {
      _handleNonIOSSoftKeyboardInput(newValue);
    }
  }

  void inputChar(String char) {
    if (!inputModel.keyboardInputAllowed) {
      return;
    }
    if (char == '\n') {
      char = 'VK_RETURN';
    } else if (char == ' ') {
      char = 'VK_SPACE';
    }
    inputModel.inputKey(char);
  }

  void openKeyboard() {
    final allowWaylandKeyboard =
        mainGetPeerBoolOptionSync(widget.id, kPeerOptionAllowWaylandKeyboard);
    if (shouldShowWaylandKeyboardPrompt(
      connectionId: sessionId.toString(),
      isWaylandPeer: _shouldGateKeyboardForWayland(),
      allowWaylandKeyboardRemembered: allowWaylandKeyboard,
    )) {
      inputModel.keyboardInputAllowed = false;
      showWaylandKeyboardInputWarningDialog(
        id: widget.id,
        connectionId: sessionId.toString(),
        ffi: gFFI,
        onEnable: () async {
          _openKeyboardUnlocked();
        },
      );
      return;
    }
    _openKeyboardUnlocked();
  }

  void _openKeyboardUnlocked() {
    inputModel.keyboardInputAllowed = true;
    gFFI.invokeMethod("enable_soft_keyboard", true);
    // destroy first, so that our _value trick can work
    _value = initText;
    _textController.text = _value;
    setState(() => _showEdit = false);
    _timer?.cancel();
    _timer = Timer(kMobileDelaySoftKeyboard, () {
      // show now, and sleep a while to requestFocus to
      // make sure edit ready, so that keyboard won't show/hide/show/hide happen
      setState(() => _showEdit = true);
      _timer?.cancel();
      _timer = Timer(kMobileDelaySoftKeyboardFocus, () {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
            overlays: SystemUiOverlay.values);
        _mobileFocusNode.requestFocus();
      });
    });
  }

  Widget _bottomWidget() => _showGestureHelp
      ? getGestureHelp()
      : (_showBar && gFFI.ffiModel.pi.displays.isNotEmpty
          ? getOriginalBottomAppBar()
          : const Offstage());

  @override
  Widget build(BuildContext context) {
    final orientation = MediaQuery.of(context).orientation;
    final isPortrait = orientation == Orientation.portrait;
    final viewInsets = MediaQuery.of(context).viewInsets;

    final keyboardIsVisible =
        keyboardVisibilityController.isVisible && _showEdit;
    final isConnected = gFFI.ffiModel.pi.isSet.isTrue &&
        gFFI.ffiModel.waitForFirstImage.isFalse;
    final showActionButton = isConnected &&
        (!_showBar || keyboardIsVisible || _showGestureHelp);

    if (isMobile) {
      final double effectiveKbHeight = keyboardIsVisible || viewInsets.bottom > 60.0
          ? viewInsets.bottom
          : 0.0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          gFFI.canvasModel.setKeyboardHeight(effectiveKbHeight);
        }
      });
    }

    return WillPopScope(
      onWillPop: () async {
        if (_activePanelIndex != -1) {
          _collapseDockPanel();
          return false;
        }
        if (_showGestureHelp) {
          setState(() {
            _showGestureHelp = false;
          });
          return false;
        }
        if (_showBar) {
          setState(() {
            _showBar = false;
          });
          return false;
        }
        clientClose(sessionId, gFFI);
        return false;
      },
      child: Scaffold(
          backgroundColor: const Color(0xFF060910),
          extendBody: true,
          // workaround for https://github.com/rustdesk/rustdesk/issues/3131
          floatingActionButtonLocation: keyboardIsVisible
              ? FABLocation(FloatingActionButtonLocation.endFloat, 0, -35)
              : null,
          floatingActionButton: !showActionButton
              ? null
              : FloatingActionButton(
                  mini: !keyboardIsVisible,
                  child: Icon(
                    (keyboardIsVisible || _showGestureHelp)
                        ? Icons.expand_more
                        : Icons.expand_less,
                    color: Colors.white,
                  ),
                  backgroundColor: MyTheme.accent,
                  onPressed: () {
                    setState(() {
                      if (keyboardIsVisible) {
                        _showEdit = false;
                        gFFI.invokeMethod("enable_soft_keyboard", false);
                        _mobileFocusNode.unfocus();
                        _physicalFocusNode.requestFocus();
                      } else if (_showGestureHelp) {
                        _showGestureHelp = false;
                      } else {
                        _showBar = !_showBar;
                      }
                    });
                  }),
          bottomNavigationBar: Obx(() {
            final isConnected = gFFI.ffiModel.pi.isSet.isTrue &&
                gFFI.ffiModel.waitForFirstImage.isFalse;
            if (!isConnected) {
              return const SizedBox.shrink();
            }
            return isPortrait
                ? getCyberBottomDock()
                : SafeArea(
                    top: false,
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        () {
                          gFFI.ffiModel.tryShowAndroidActionsOverlay();
                          return const Offstage();
                        }(),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildAnimatedDockPanel(),
                            _bottomWidget(),
                          ],
                        ),
                      ],
                    ),
                  );
          }),
          body: Obx(
            () => getRawPointerAndKeyBody(Overlay(
              initialEntries: [
                OverlayEntry(builder: (context) {
                  return Container(
                    color: const Color(0xFF060910),
                    child: isWebDesktop
                        ? getBodyForDesktopWithListener()
                        : SafeArea(
                            bottom: false,
                            child:
                                OrientationBuilder(builder: (ctx, orientation) {
                              if (_currentOrientation != orientation) {
                                if (_activePanelIndex != -1) {
                                  _collapseDockPanel();
                                }
                                Timer(const Duration(milliseconds: 200), () {
                                  gFFI.dialogManager
                                      .resetMobileActionsOverlay(ffi: gFFI);
                                  _currentOrientation = orientation;
                                  gFFI.canvasModel.updateViewStyle();
                                });
                              }
                              return Stack(
                                fit: StackFit.expand,
                                children: [
                                  Positioned.fill(
                                    child: Container(
                                      color: MyTheme.canvasColor,
                                      child: inputModel.isPhysicalMouse.value
                                          ? getBodyForMobile()
                                          : RawTouchGestureDetectorRegion(
                                              child: getBodyForMobile(),
                                              ffi: gFFI,
                                            ),
                                    ),
                                  ),
                                  AnimatedBuilder(
                                    animation: _morphCurvedAnim,
                                    builder: (context, _) {
                                      final t = _morphCurvedAnim.value;
                                      if (t == 0.0) return const SizedBox.shrink();
                                      return Positioned.fill(
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: _collapseDockPanel,
                                          child: Container(
                                            color: Colors.black.withValues(alpha: 0.50 * t),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              );
                            }),
                          ),
                  );
                })
              ],
            )),
          )),
    );
  }

  bool _handleLocalKeyEvent(KeyEvent event) => handleMobileLocalKeyEvent(event,
      remoteFocused: _physicalFocusNode.hasPrimaryFocus, inputModel: inputModel);

  Widget getRawPointerAndKeyBody(Widget child) {
    final ffiModel = Provider.of<FfiModel>(context);
    return RawPointerMouseRegion(
      cursor: ffiModel.keyboard ? SystemMouseCursors.none : MouseCursor.defer,
      inputModel: inputModel,
      // Disable RawKeyFocusScope before the connecting is established.
      // The "Delete" key on the soft keyboard may be grabbed when inputting the password dialog.
      child: gFFI.ffiModel.pi.isSet.isTrue
          ? RawKeyFocusScope(
              focusNode: _physicalFocusNode,
              inputModel: inputModel,
              child: child)
          : child,
    );
  }


  void _openDockPanel(int index) {
    HapticFeedback.selectionClick();
    final wasClosed = _activePanelIndex == -1;
    setState(() {
      _activePanelIndex = index;
      _displayedPanelIndex = index;
      _showEdit = false;
    });
    try {
      if (wasClosed) {
        _morphCtrl.forward(from: 0.0);
      } else {
        _morphCtrl.forward();
      }
    } catch (_) {}
  }

  void _collapseDockPanel() {
    HapticFeedback.lightImpact();
    inputModel.resetModifiers();
    if (mounted) {
      setState(() {
        _activePanelIndex = -1;
      });
    }
    try {
      _morphCtrl.reverse().then((_) {
        if (mounted && _activePanelIndex == -1) {
          setState(() {
            _displayedPanelIndex = -1;
          });
        }
      });
    } catch (_) {}
  }

  double get _targetDockHeight {
    final mediaQuery = MediaQuery.of(context);
    final screenHeight = mediaQuery.size.height;
    final topPadding = mediaQuery.padding.top;
    final bottomPadding = mediaQuery.padding.bottom;
    final isPortrait = mediaQuery.orientation == Orientation.portrait;
    final effectiveIdx = _displayedPanelIndex >= 0 ? _displayedPanelIndex : _activePanelIndex;

    if (!isPortrait) {
      // Landscape mode: screen height is compact (typically 360-420px). Bottom bar is ~48px.
      final maxLandscapeHeight = math.max(200.0, screenHeight - topPadding - bottomPadding - 64.0);
      switch (effectiveIdx) {
        case 0:
          return math.min(maxLandscapeHeight, 280.0); // Display
        case 1:
          return 132.0; // Chat (fixed height for 2 buttons)
        case 2:
          return math.min(maxLandscapeHeight, 280.0); // Controls
        case 3:
          return math.min(maxLandscapeHeight, 270.0); // Actions
        default:
          return math.min(maxLandscapeHeight, 260.0);
      }
    }

    switch (effectiveIdx) {
      case 0:
        // Display panel: slightly reduced height, sits lower from top
        final availableHeight = screenHeight - topPadding - bottomPadding - 68 - 90;
        return math.max(460.0, availableHeight);
      case 1:
        return 132.0; // Chat: comfortable height with clean bottom gap
      case 2:
        return 395.0; // Controls
      case 3:
        return 280.0; // Quick Tools / Actions
      case 4:
        return 350.0; // Cyber Keyboard
      default:
        return 300.0;
    }
  }

  double get _targetDockWidth {
    final mediaQuery = MediaQuery.of(context);
    final screenWidth = mediaQuery.size.width;
    final isPortrait = mediaQuery.orientation == Orientation.portrait;
    final effectiveIdx = _displayedPanelIndex >= 0 ? _displayedPanelIndex : _activePanelIndex;

    if (!isPortrait) {
      switch (effectiveIdx) {
        case 0:
          return math.min(screenWidth - 28, 350.0); // Display
        case 1:
          return 240.0; // Chat
        case 2:
          return math.min(screenWidth - 32, 480.0); // Controls
        case 3:
          return math.min(screenWidth - 32, 540.0); // Actions
        default:
          return math.min(screenWidth - 32, 480.0);
      }
    }

    switch (effectiveIdx) {
      case 0:
        return math.min(screenWidth - 28, 335.0); // Display: compact responsive width
      case 1:
        return 230.0; // Chat: comfortable width for 2 buttons
      default:
        return screenWidth - 28;
    }
  }

  Alignment get _targetDockAlignment {
    final isPortrait = MediaQuery.of(context).orientation == Orientation.portrait;
    final effectiveIdx = _displayedPanelIndex >= 0 ? _displayedPanelIndex : _activePanelIndex;
    if (!isPortrait) {
      switch (effectiveIdx) {
        case 0:
          return Alignment.bottomLeft;
        default:
          return Alignment.bottomCenter;
      }
    }
    switch (effectiveIdx) {
      case 0:
        return Alignment.bottomLeft; // Display: anchored to the left above tab 0
      default:
        return Alignment.bottomCenter;
    }
  }

  Widget _buildActivePanelBody() {
    final effectiveIdx = _displayedPanelIndex >= 0 ? _displayedPanelIndex : _activePanelIndex;
    switch (effectiveIdx) {
      case 0:
        return _buildDisplayPanelInline();
      case 1:
        return _buildChatPanelInline();
      case 2:
        return ControlsModalSheet(
          sessionId: sessionId,
          peerId: widget.id,
          isEmbedded: true,
          onOpenKeyboard: () {
            _collapseDockPanel();
            openKeyboard();
          },
        );
      case 3:
        return _buildActionsPanelInline();
      default:
        return const SizedBox.shrink();
    }
  }

  Widget _buildChatPanelInline() {
    final isInVoice = [
      VoiceCallStatus.waitingForResponse,
      VoiceCallStatus.connected
    ].contains(gFFI.chatModel.voiceCallStatus.value);

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          Expanded(
            child: Center(
              child: _buildChatToolItem(
                icon: Icons.chat_bubble_rounded,
                label: "Text Chat",
                isWhitePorcelain: true,
                iconColor: const Color(0xFF00C853),
                onTap: () {
                  _collapseDockPanel();
                  onPressedTextChat(widget.id);
                },
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: _buildChatToolItem(
                icon: isInVoice ? Icons.call_end_rounded : Icons.call_rounded,
                label: isInVoice ? "End Call" : "Voice Call",
                isActive: isInVoice,
                activeColor: const Color(0xFFFF3B30),
                iconColor: isInVoice ? const Color(0xFFFF3B30) : const Color(0xFF00FF41),
                onTap: () {
                  _collapseDockPanel();
                  if (isInVoice) {
                    bind.sessionCloseVoiceCall(sessionId: sessionId);
                  } else {
                    bind.sessionRequestVoiceCall(sessionId: sessionId);
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionsPanelInline() {
    final pi = gFFI.ffiModel.pi;
    final mobileActionMenus = _getMobileActionMenus();
    final isRecording = gFFI.recordingModel.start.obs;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildDisplayGroupHeader("SESSION & STREAM", Icons.stream_rounded, iconColor: const Color(0xFF00F0FF)),
        Row(
          children: [
            Expanded(
              child: Center(
                child: _buildDisplayTool(
                  icon: Icons.power_settings_new_rounded,
                  label: "Disconnect",
                  isWhitePorcelain: true,
                  iconColor: const Color(0xFFFF3B30),
                  onTap: () {
                    _collapseDockPanel();
                    clientClose(sessionId, gFFI);
                  },
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: _buildDisplayTool(
                  icon: Icons.refresh_rounded,
                  label: "Refresh",
                  iconColor: const Color(0xFF00F0FF),
                  onTap: () {
                    sessionRefreshVideo(sessionId, pi);
                  },
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: Obx(() => _buildDisplayTool(
                  icon: isRecording.value ? Icons.stop_circle_rounded : Icons.fiber_manual_record_rounded,
                  label: isRecording.value ? "Recording" : "Record",
                  isActive: isRecording.value,
                  activeColor: const Color(0xFFFF3B30),
                  iconColor: isRecording.value ? const Color(0xFFFF3B30) : Colors.white,
                  onTap: () {
                    gFFI.recordingModel.toggle();
                    final cur = gFFI.recordingModel.start;
                    isRecording.value = cur;
                  },
                )),
              ),
            ),
            Expanded(
              child: Center(
                child: _buildDisplayTool(
                  icon: Icons.filter_center_focus_rounded,
                  label: "Reset View",
                  iconColor: const Color(0xFFFFB800),
                  onTap: () {
                    gFFI.cursorModel.reset();
                  },
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _buildDisplayGroupHeader("INPUT & UTILITIES", Icons.build_circle_rounded, iconColor: const Color(0xFF00FF41)),
        Row(
          children: [
            Expanded(
              child: Center(
                child: _buildDisplayTool(
                  icon: Icons.keyboard_rounded,
                  label: "Keyboard",
                  iconColor: const Color(0xFF00FF41),
                  onTap: () {
                    _collapseDockPanel();
                    openKeyboard();
                  },
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: _buildDisplayTool(
                  icon: Icons.content_paste_go_rounded,
                  label: "Paste Text",
                  iconColor: const Color(0xFF00FF41),
                  onTap: () async {
                    final data = await Clipboard.getData(Clipboard.kTextPlain);
                    if (data != null && data.text != null && data.text!.isNotEmpty) {
                      bind.sessionInputString(sessionId: sessionId, value: data.text!);
                      TopGlassNotification.show(context, message: "📋 Text pasted to remote screen", accent: const Color(0xFF00FF41));
                    }
                  },
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: _buildDisplayTool(
                  icon: Icons.admin_panel_settings_rounded,
                  label: "Elevate",
                  iconColor: const Color(0xFFA855F7),
                  onTap: () {
                    if (gFFI.elevationModel.showRequestMenu) {
                      _collapseDockPanel();
                      showRequestElevationDialog(sessionId, gFFI.dialogManager);
                    }
                  },
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: _buildDisplayTool(
                  icon: Icons.touch_app_rounded,
                  label: "Touch Help",
                  iconColor: const Color(0xFFFF8C42),
                  onTap: () {
                    _collapseDockPanel();
                    setState(() => _showGestureHelp = true);
                  },
                ),
              ),
            ),
          ],
        ),
        if (mobileActionMenus.isNotEmpty) ...[
          const SizedBox(height: 8),
          _buildDisplayGroupHeader("REMOTE ANDROID", Icons.phone_android_rounded, iconColor: const Color(0xFF38BDF8)),
          Row(
            children: [
              Expanded(
                child: Center(
                  child: _buildDisplayTool(
                    icon: Icons.arrow_back_rounded,
                    label: "Back",
                    iconColor: const Color(0xFF38BDF8),
                    onTap: () => gFFI.inputModel.onMobileBack(),
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: _buildDisplayTool(
                    icon: Icons.home_rounded,
                    label: "Home",
                    iconColor: const Color(0xFF38BDF8),
                    onTap: () => gFFI.inputModel.onMobileHome(),
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: _buildDisplayTool(
                    icon: Icons.view_agenda_rounded,
                    label: "Apps",
                    iconColor: const Color(0xFF38BDF8),
                    onTap: () => gFFI.inputModel.onMobileApps(),
                  ),
                ),
              ),
              Expanded(
                child: Center(
                  child: _buildDisplayTool(
                    icon: Icons.power_settings_new_rounded,
                    label: "Power",
                    iconColor: const Color(0xFFFF3B30),
                    onTap: () => gFFI.inputModel.onMobilePower(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildDisplayPanelInline() {
    return MobileDisplayPanelInline(
      peerId: widget.id,
      onCollapse: _collapseDockPanel,
    );
  }

  Widget _buildPanelContent(int effectiveIdx) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: Row(
            children: [
              const SizedBox(width: 28),
              Expanded(
                child: Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0x35FFFFFF),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
              GestureDetector(
                onTap: _collapseDockPanel,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0x381E222A),
                    border: Border.all(
                      color: const Color(0x30FFFFFF),
                      width: 1.0,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x20FFFFFF),
                        blurRadius: 1.2,
                        offset: Offset(0, -1),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: Color(0xFFF1F5F9),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (effectiveIdx != 1)
          const Divider(
            height: 1,
            thickness: 0.6,
            color: Color(0x20FFFFFF),
          ),
        Expanded(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            padding: EdgeInsets.fromLTRB(
              10,
              effectiveIdx == 1 ? 2 : 8,
              10,
              8,
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(
                key: ValueKey<int>(effectiveIdx),
                child: _buildActivePanelBody(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFloatingTabBox({
    required IconData icon,
    required bool active,
  }) {
    return SizedBox(
      width: 55,
      height: 55,
      child: AdaptiveGlass(
        shape: const LiquidOval(),
        quality: GlassQuality.standard,
        useOwnLayer: true,
        settings: LiquidGlassSettings.ios27Dark.copyWith(
          glassColor: active ? const Color(0x55FF8C42) : const Color(0x381E222A),
          thickness: active ? 38 : 34,
          blur: 26,
          frost: 18,
          frostOpacity: 0.90,
          refractiveIndex: 1.26,
          chromaticAberration: 0.05,
          rimLight: active ? 2.2 : 1.50,
          rimShade: 0.95,
          rimShadeEnds: 0.5,
          edgeAbsorption: 0.035,
          shadow: [
            BoxShadow(
              color: active ? const Color(0x60FF8C42) : Colors.black.withValues(alpha: 0.45),
              blurRadius: active ? 12 : 8,
              spreadRadius: active ? 1.5 : 0.5,
              offset: const Offset(0, 3),
            ),
            BoxShadow(
              color: active ? const Color(0x60FFFFFF) : const Color(0x30FFFFFF),
              blurRadius: 1.5,
              offset: const Offset(0, -1),
            ),
          ],
        ),
        child: Center(
          child: AnimatedScale(
            scale: active ? 1.08 : 1.0,
            duration: const Duration(milliseconds: 180),
            child: Icon(
              icon,
              size: 26,
              color: active ? const Color(0xFFFF8C42) : const Color(0xFFF1F5F9),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAnimatedDockPanel() {
    return AnimatedBuilder(
      animation: _morphCurvedAnim,
      builder: (context, _) {
        final t = _morphCurvedAnim.value;
        if (_displayedPanelIndex == -1 && t == 0.0) {
          return const SizedBox.shrink();
        }
        final effectiveIdx = _displayedPanelIndex >= 0 ? _displayedPanelIndex : _activePanelIndex;
        final targetW = _targetDockWidth;
        final targetH = _targetDockHeight;
        final currentH = targetH * t;
        if (currentH <= 0.5) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.only(bottom: 6.0),
          child: FadeTransition(
            opacity: _morphCurvedAnim,
            child: Align(
              alignment: _targetDockAlignment,
              child: Padding(
                padding: EdgeInsets.only(
                  left: effectiveIdx == 0 ? 12 : 14,
                  right: 14,
                ),
                child: SizedBox(
                  width: targetW,
                  height: currentH,
                  child: Container(
                    clipBehavior: Clip.antiAliasWithSaveLayer,
                    decoration: BoxDecoration(
                      color: const Color(0xF2121622),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: const Color(0x35FFFFFF),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.60),
                          blurRadius: 32,
                          offset: const Offset(0, 10),
                        ),
                        const BoxShadow(
                          color: Color(0x25FFFFFF),
                          blurRadius: 1.5,
                          offset: Offset(0, -1),
                        ),
                      ],
                    ),
                    child: OverflowBox(
                      alignment: Alignment.topCenter,
                      minWidth: 0.0,
                      maxWidth: targetW,
                      minHeight: targetH,
                      maxHeight: targetH,
                      child: _buildPanelContent(effectiveIdx),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget getCyberBottomDock() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 1. Expanded Tool Sheet (Fluid 60px Glide, Height Unroll & Dissolve)
            _buildAnimatedDockPanel(),

            // 2. Liquid Glass TabBar with Authentic Fluid Indicator Animation from mess_manager
            Center(
              child: GlassTabBar.bottom(
                quality: GlassQuality.standard,
                barHeight: 68,
                selectedIndex: (_activePanelIndex >= 0 && _activePanelIndex < 3) ? _activePanelIndex : 0,
                showIndicator: _activePanelIndex >= 0 && _activePanelIndex < 3,
                onTabSelected: (index) {
                  if (_activePanelIndex == index) {
                    _collapseDockPanel();
                  } else {
                    _openDockPanel(index);
                  }
                },
                enableBlend: true,
                blendAmount: 14.0,
                spacing: 6.0,
                indicatorPinchStrength: 1.15,
                glowDuration: const Duration(milliseconds: 500),
                magnification: 1.25,
                innerBlur: 3.5,
                pressScale: 1.06,
                indicatorExpansion: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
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
                      blurRadius: 28,
                      offset: const Offset(0, 10),
                    ),
                    BoxShadow(
                      color: const Color(0x30FFFFFF),
                      blurRadius: 1.5,
                      offset: const Offset(0, -1),
                    ),
                  ],
                ),
                indicatorSettings: LiquidGlassSettings.ios27Indicator.copyWith(
                  thickness: 38,
                  ambientRim: 0.32,
                  refractiveIndex: 1.34,
                  chromaticAberration: 0.06,
                  rimLight: 2.2,
                  rimShade: 1.35,
                  rimShadeEnds: 0.58,
                  shadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                selectedIconColor: const Color(0xFFFF8C42),
                unselectedIconColor: const Color(0xFF94A3B8),
                selectedLabelColor: const Color(0xFFFF8C42),
                unselectedLabelColor: const Color(0xFF94A3B8),
                selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.2),
                unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600, letterSpacing: 0.2),
                tabs: [
                  GlassTab(
                    icon: _buildFloatingTabBox(
                      icon: Icons.desktop_windows_outlined,
                      active: false,
                    ),
                    activeIcon: _buildFloatingTabBox(
                      icon: Icons.desktop_windows_rounded,
                      active: _activePanelIndex == 0,
                    ),
                  ),
                  GlassTab(
                    icon: _buildFloatingTabBox(
                      icon: Icons.chat_bubble_outline_rounded,
                      active: false,
                    ),
                    activeIcon: _buildFloatingTabBox(
                      icon: Icons.chat_bubble_rounded,
                      active: _activePanelIndex == 1,
                    ),
                  ),
                  GlassTab(
                    icon: _buildFloatingTabBox(
                      icon: Icons.tune_rounded,
                      active: false,
                    ),
                    activeIcon: _buildFloatingTabBox(
                      icon: Icons.tune_rounded,
                      active: _activePanelIndex == 2,
                    ),
                  ),
                ],
                extraButton: GlassTabBarExtraButton(
                  size: 68,
                  icon: Listener(
                    onPointerDown: (_) => _extraBtnCtrl.forward(from: 0.0),
                    child: AnimatedBuilder(
                      animation: _extraBtnCtrl,
                      builder: (context, child) {
                        final tSquish = _extraBtnCtrl.value;
                        final squish = math.sin(tSquish * math.pi * 2.2) * math.exp(-3.2 * tSquish);
                        return Transform.scale(
                          scale: 1.0 - (0.09 * squish),
                          child: child,
                        );
                      },
                      child: SizedBox(
                        width: 55,
                        height: 55,
                        child: AdaptiveGlass(
                          shape: const LiquidOval(),
                          quality: GlassQuality.standard,
                          useOwnLayer: true,
                          settings: LiquidGlassSettings.ios27Dark.copyWith(
                            glassColor: _activePanelIndex == 3
                                ? const Color(0x55FF8C42)
                                : const Color(0x381E222A),
                            thickness: _activePanelIndex == 3 ? 38 : 34,
                            blur: 26,
                            frost: 18,
                            frostOpacity: 0.90,
                            refractiveIndex: 1.26,
                            chromaticAberration: 0.05,
                            rimLight: _activePanelIndex == 3 ? 2.2 : 1.50,
                            rimShade: 0.95,
                            rimShadeEnds: 0.5,
                            edgeAbsorption: 0.035,
                            shadow: [
                              BoxShadow(
                                color: _activePanelIndex == 3
                                    ? const Color(0x60FF8C42)
                                    : Colors.black.withValues(alpha: 0.45),
                                blurRadius: _activePanelIndex == 3 ? 12 : 8,
                                spreadRadius: _activePanelIndex == 3 ? 1.5 : 0.5,
                                offset: const Offset(0, 3),
                              ),
                              BoxShadow(
                                color: _activePanelIndex == 3
                                    ? const Color(0x60FFFFFF)
                                    : const Color(0x30FFFFFF),
                                blurRadius: 1.5,
                                offset: const Offset(0, -1),
                              ),
                            ],
                          ),
                          child: Center(
                            child: AnimatedRotation(
                              turns: _activePanelIndex == 3 ? 0.125 : 0.0,
                              duration: const Duration(milliseconds: 250),
                              curve: Curves.easeOutCubic,
                              child: _activePanelIndex == 3
                                  ? const Icon(Icons.close_rounded, size: 26, color: Color(0xFFFF8C42))
                                  : const Icon(Icons.bolt_rounded, size: 26, color: Color(0xFFF1F5F9)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  label: 'Actions',
                  placement: GlassExtraButtonPlacement.right,
                  onTap: () {
                    _extraBtnCtrl.forward(from: 0.0);
                    if (_activePanelIndex == 3) {
                      _collapseDockPanel();
                    } else {
                      _openDockPanel(3);
                    }
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget getOriginalBottomAppBar() {
    final ffiModel = Provider.of<FfiModel>(context);
    return BottomAppBar(
      elevation: 0,
      color: const Color(0xFF060910),
      child: Row(
        mainAxisSize: MainAxisSize.max,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Row(
              children: <Widget>[
                    IconButton(
                      color: Colors.white,
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        clientClose(sessionId, gFFI);
                      },
                    ),
                    IconButton(
                      color: _activePanelIndex == 0 ? const Color(0xFFFF8C42) : Colors.white,
                      icon: const Icon(Icons.tv),
                      onPressed: () {
                        if (_activePanelIndex == 0) {
                          _collapseDockPanel();
                        } else {
                          _openDockPanel(0);
                        }
                      },
                    )
                  ] +
                  (isWebDesktop || ffiModel.viewOnly || !ffiModel.keyboard
                      ? []
                      : gFFI.ffiModel.isPeerAndroid
                          ? [
                              IconButton(
                                  color: Colors.white,
                                  icon: const Icon(Icons.keyboard),
                                  onPressed: openKeyboard),
                              IconButton(
                                color: _activePanelIndex == 2 ? const Color(0xFFFF8C42) : Colors.white,
                                icon: const Icon(Icons.tune_rounded),
                                onPressed: () {
                                  if (_activePanelIndex == 2) {
                                    _collapseDockPanel();
                                  } else {
                                    _openDockPanel(2);
                                  }
                                },
                              ),
                              IconButton(
                                color: Colors.white,
                                icon: const Icon(Icons.build),
                                onPressed: () => gFFI.dialogManager
                                    .toggleMobileActionsOverlay(ffi: gFFI),
                              )
                            ]
                          : [
                              IconButton(
                                  color: Colors.white,
                                  icon: const Icon(Icons.keyboard),
                                  onPressed: openKeyboard),
                              IconButton(
                                color: _activePanelIndex == 2 ? const Color(0xFFFF8C42) : Colors.white,
                                icon: Icon(gFFI.ffiModel.touchMode
                                    ? Icons.touch_app
                                    : Icons.mouse),
                                onPressed: () {
                                  if (_activePanelIndex == 2) {
                                    _collapseDockPanel();
                                  } else {
                                    _openDockPanel(2);
                                  }
                                },
                              ),
                            ]) +
                  (isWeb
                      ? []
                      : <Widget>[
                          futureBuilder(
                              future: gFFI.invokeMethod(
                                  "get_value", "KEY_IS_SUPPORT_VOICE_CALL"),
                              hasData: (isSupportVoiceCall) => IconButton(
                                    color: _activePanelIndex == 1 ? const Color(0xFFFF8C42) : Colors.white,
                                    icon: isAndroid && isSupportVoiceCall
                                        ? SvgPicture.asset('assets/chat.svg',
                                            colorFilter: ColorFilter.mode(
                                                _activePanelIndex == 1 ? const Color(0xFFFF8C42) : Colors.white,
                                                BlendMode.srcIn))
                                        : const Icon(Icons.message),
                                    onPressed: () {
                                      if (_activePanelIndex == 1) {
                                        _collapseDockPanel();
                                      } else {
                                        _openDockPanel(1);
                                      }
                                    },
                                  ))
                        ]) +
                  [
                    IconButton(
                      color: _activePanelIndex == 3 ? const Color(0xFFFF8C42) : Colors.white,
                      icon: const Icon(Icons.more_vert),
                      onPressed: () {
                        if (_activePanelIndex == 3) {
                          _collapseDockPanel();
                        } else {
                          _openDockPanel(3);
                        }
                      },
                    ),
                  ]),
          Obx(() => IconButton(
                color: Colors.white,
                icon: const Icon(Icons.expand_more),
                onPressed: gFFI.ffiModel.waitForFirstImage.isTrue
                    ? null
                    : () {
                        if (_activePanelIndex != -1) {
                          _collapseDockPanel();
                        }
                        setState(() => _showBar = !_showBar);
                      },
              )),
        ],
      ),
    );
  }

  bool get showCursorPaint =>
      !gFFI.ffiModel.isPeerAndroid &&
      !gFFI.canvasModel.cursorEmbedded &&
      !gFFI.inputModel.relativeMouseMode.value;

  Widget _buildHiddenSoftKeyboardField() {
    return SizedBox(
      width: 0,
      height: 0,
      child: !_showEdit
          ? Container()
          : TextFormField(
              textInputAction: TextInputAction.newline,
              autocorrect: false,
              autofocus: true,
              focusNode: _mobileFocusNode,
              maxLines: null,
              controller: _textController,
              keyboardType: TextInputType.multiline,
              onChanged: handleSoftKeyboardInput,
            ).workaroundFreezeLinuxMint(),
    );
  }

  Widget getBodyForMobile() {
    return Container(
      color: MyTheme.canvasColor,
      child: Stack(
        children: () {
          final paints = [
            ImagePaint(ffiModel: gFFI.ffiModel),
            _buildHiddenSoftKeyboardField(),
          ];
          final isConnected = gFFI.ffiModel.pi.isSet.isTrue &&
              gFFI.ffiModel.waitForFirstImage.isFalse;
          if (isConnected) {
            paints.add(
              Positioned(
                top: 10,
                right: 10,
                child: QualityMonitor(gFFI.qualityMonitorModel),
              ),
            );
            final padTop = MediaQuery.of(context).padding.top;
            paints.add(
              GeminiDraggableRemoteAvatar(
                size: 76,
                initialOffset: Offset(14, padTop + 12),
              ),
            );
            if (showCursorPaint) {
              paints.add(CursorPaint(widget.id));
            }
            if (gFFI.ffiModel.touchMode) {
              paints.add(FloatingMouse(
                ffi: gFFI,
              ));
            } else {
              paints.add(FloatingMouseWidgets(
                ffi: gFFI,
              ));
            }
          }
          return paints;
        }(),
      ),
    );
  }

  Widget getBodyForDesktopWithListener() {
    final ffiModel = Provider.of<FfiModel>(context);
    var paints = <Widget>[ImagePaint(ffiModel: ffiModel)];
    if (showCursorPaint) {
      final cursor = bind.sessionGetToggleOptionSync(
          sessionId: sessionId, arg: 'show-remote-cursor');
      if (ffiModel.keyboard || cursor) {
        paints.add(CursorPaint(widget.id));
      }
    }
    return Container(
        color: MyTheme.canvasColor, child: Stack(children: paints));
  }

  List<TTextMenu> _getMobileActionMenus() {
    if (gFFI.ffiModel.pi.platform != kPeerPlatformAndroid ||
        !gFFI.ffiModel.keyboard) {
      return [];
    }
    final enabled = versionCmp(gFFI.ffiModel.pi.version, '1.2.7') >= 0;
    if (!enabled) return [];
    return [
      TTextMenu(
        child: Text(translate('Back')),
        onPressed: () => gFFI.inputModel.onMobileBack(),
      ),
      TTextMenu(
        child: Text(translate('Home')),
        onPressed: () => gFFI.inputModel.onMobileHome(),
      ),
      TTextMenu(
        child: Text(translate('Apps')),
        onPressed: () => gFFI.inputModel.onMobileApps(),
      ),
      TTextMenu(
        child: Text(translate('Volume up')),
        onPressed: () => gFFI.inputModel.onMobileVolumeUp(),
      ),
      TTextMenu(
        child: Text(translate('Volume down')),
        onPressed: () => gFFI.inputModel.onMobileVolumeDown(),
      ),
      TTextMenu(
        child: Text(translate('Power')),
        onPressed: () => gFFI.inputModel.onMobilePower(),
      ),
    ];
  }

  void showActions(String id) async {
    final pi = gFFI.ffiModel.pi;
    final mobileActionMenus = _getMobileActionMenus();
    final isRecording = gFFI.recordingModel.start.obs;
    final infoText = ''.obs;
    Timer? infoTimer;

    void updateInfo(String msg) {
      infoText.value = msg;
      infoTimer?.cancel();
      infoTimer = Timer(const Duration(milliseconds: 3200), () {
        if (infoText.value == msg) {
          infoText.value = '';
        }
      });
    }

    HapticFeedback.lightImpact();
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'ActionsMenu',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 320),
      transitionBuilder: (context, anim1, anim2, child) {
        return ViralToolpadTransition(
          animation: anim1,
          originAlignment: const Alignment(0.85, 1.0),
          child: child,
        );
      },
      pageBuilder: (context, _, __) {
        return CascadingToolpadHost(
          isRightAnchor: true,
          cardWidth: 260,
          cardConstraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.72,
          ),
          builder: (ctx, anim, dismiss) {
            return ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Live Info HUD (Animated Explanation Badge)
                    CascadingStagger(
                      controller: anim,
                      start: 0.15,
                      end: 0.55,
                      child: Obx(() => Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF141720),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(
                            color: infoText.value.isNotEmpty
                                ? const Color(0xFF00F0FF).withValues(alpha: 0.6)
                                : const Color(0x22FFFFFF),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              infoText.value.isNotEmpty
                                  ? Icons.info_outline_rounded
                                  : Icons.tune_rounded,
                              size: 12,
                              color: infoText.value.isNotEmpty
                                  ? const Color(0xFF00F0FF)
                                  : const Color(0xFF00FF41),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                child: Text(
                                  infoText.value.isNotEmpty
                                      ? infoText.value
                                      : (isRecording.value ? "Session Tools • Recording Active" : "Session Tools • Remote Active"),
                                  key: ValueKey(infoText.value + isRecording.value.toString()),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: infoText.value.isNotEmpty
                                        ? Colors.white
                                        : const Color(0xFF9EA6B8),
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    decoration: TextDecoration.none,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )),
                    ),

                    // GROUP 1: SESSION & STREAM
                    CascadingStagger(
                      controller: anim,
                      start: 0.20,
                      end: 0.65,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildDisplayGroupHeader("SESSION & STREAM", Icons.stream_rounded, iconColor: const Color(0xFF00F0FF)),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _buildDisplayTool(
                                icon: Icons.power_settings_new_rounded,
                                label: "Disconnect",
                                isWhitePorcelain: true,
                                iconColor: const Color(0xFFFF3B30),
                                onTap: () async {
                                  await dismiss();
                                  clientClose(sessionId, gFFI);
                                },
                              ),
                              _buildDisplayTool(
                                icon: Icons.refresh_rounded,
                                label: "Refresh",
                                iconColor: const Color(0xFF00F0FF),
                                onTap: () {
                                  sessionRefreshVideo(sessionId, pi);
                                  updateInfo("Video refreshed: Re-synced display frames");
                                },
                              ),
                              Obx(() => _buildDisplayTool(
                                icon: isRecording.value ? Icons.stop_circle_rounded : Icons.fiber_manual_record_rounded,
                                label: isRecording.value ? "Recording" : "Record",
                                isActive: isRecording.value,
                                activeColor: const Color(0xFFFF3B30),
                                iconColor: isRecording.value ? const Color(0xFFFF3B30) : Colors.white,
                                onTap: () {
                                  gFFI.recordingModel.toggle();
                                  final cur = gFFI.recordingModel.start;
                                  isRecording.value = cur;
                                  updateInfo(cur ? "Session recording started" : "Session recording saved");
                                },
                              )),
                              _buildDisplayTool(
                                icon: Icons.filter_center_focus_rounded,
                                label: "Reset View",
                                iconColor: const Color(0xFFFFB800),
                                onTap: () {
                                  gFFI.cursorModel.reset();
                                  updateInfo("Canvas scale & viewport reset to default");
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),

                    // GROUP 2: INPUT & UTILITIES
                    CascadingStagger(
                      controller: anim,
                      start: 0.35,
                      end: 0.80,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildDisplayGroupHeader("INPUT & UTILITIES", Icons.build_circle_rounded, iconColor: const Color(0xFF00FF41)),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              _buildDisplayTool(
                                icon: Icons.content_paste_go_rounded,
                                label: "Paste Text",
                                iconColor: const Color(0xFF00FF41),
                                onTap: () async {
                                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                                  if (data != null && data.text != null && data.text!.isNotEmpty) {
                                    bind.sessionInputString(sessionId: sessionId, value: data.text!);
                                    updateInfo("Sent clipboard text to remote PC");
                                  } else {
                                    updateInfo("Clipboard text is empty");
                                  }
                                },
                              ),
                              _buildDisplayTool(
                                icon: Icons.admin_panel_settings_rounded,
                                label: "Elevate",
                                iconColor: const Color(0xFFA855F7),
                                onTap: () async {
                                  if (gFFI.elevationModel.showRequestMenu) {
                                    await dismiss();
                                    showRequestElevationDialog(sessionId, gFFI.dialogManager);
                                  } else {
                                    updateInfo("Elevation menu not required or unavailable");
                                  }
                                },
                              ),
                              _buildDisplayTool(
                                icon: Icons.rate_review_rounded,
                                label: "Audit Note",
                                iconColor: const Color(0xFF38BDF8),
                                onTap: () async {
                                  await dismiss();
                                  showAuditDialog(gFFI);
                                },
                              ),
                              _buildDisplayTool(
                                icon: Icons.touch_app_rounded,
                                label: "Touch Help",
                                iconColor: const Color(0xFFFF8C42),
                                onTap: () async {
                                  await dismiss();
                                  setState(() {
                                    _showGestureHelp = true;
                                  });
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // OPTIONAL GROUP 3: ANDROID REMOTE NAVIGATION
                    if (mobileActionMenus.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      CascadingStagger(
                        controller: anim,
                        start: 0.50,
                        end: 0.95,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildDisplayGroupHeader("REMOTE ANDROID", Icons.phone_android_rounded, iconColor: const Color(0xFF38BDF8)),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                _buildDisplayTool(
                                  icon: Icons.arrow_back_rounded,
                                  label: "Back",
                                  iconColor: const Color(0xFF38BDF8),
                                  onTap: () {
                                    gFFI.inputModel.onMobileBack();
                                    updateInfo("Sent Android Back action");
                                  },
                                ),
                                _buildDisplayTool(
                                  icon: Icons.home_rounded,
                                  label: "Home",
                                  iconColor: const Color(0xFF38BDF8),
                                  onTap: () {
                                    gFFI.inputModel.onMobileHome();
                                    updateInfo("Sent Android Home action");
                                  },
                                ),
                                _buildDisplayTool(
                                  icon: Icons.view_agenda_rounded,
                                  label: "Apps",
                                  iconColor: const Color(0xFF38BDF8),
                                  onTap: () {
                                    gFFI.inputModel.onMobileApps();
                                    updateInfo("Sent Android Apps overview");
                                  },
                                ),
                                _buildDisplayTool(
                                  icon: Icons.power_settings_new_rounded,
                                  label: "Power",
                                  iconColor: const Color(0xFFFF3B30),
                                  onTap: () {
                                    gFFI.inputModel.onMobilePower();
                                    updateInfo("Sent Android Power toggle");
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                _buildDisplayTool(
                                  icon: Icons.volume_up_rounded,
                                  label: "Vol +",
                                  iconColor: const Color(0xFF00FF41),
                                  onTap: () {
                                    gFFI.inputModel.onMobileVolumeUp();
                                    updateInfo("Volume Up sent to remote Android");
                                  },
                                ),
                                const SizedBox(width: 14),
                                _buildDisplayTool(
                                  icon: Icons.volume_down_rounded,
                                  label: "Vol -",
                                  iconColor: const Color(0xFFFFB800),
                                  onTap: () {
                                    gFFI.inputModel.onMobileVolumeDown();
                                    updateInfo("Volume Down sent to remote Android");
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    ).then((_) {
      infoTimer?.cancel();
      if (isMobile) {
        bind.sessionSetViewStyle(sessionId: gFFI.sessionId, value: kRemoteViewStyleAdaptive)
            .then((_) => gFFI.canvasModel.resetToMinScale());
        gFFI.ffiModel.virtualMouseMode.setShowVirtualMouse(true);
      }
      _disableAndroidSoftKeyboard();
    });
  }

  void _registerMobileChatShortcut() {
    if (!isMobile) return;
    gFFI.shortcutModel.register(kShortcutActionToggleChat,
        () => onPressedTextChat(widget.id, requestSoftKeyboard: false));
  }

  onPressedTextChat(String id, {bool requestSoftKeyboard = true}) {
    if (gFFI.chatModel.chatWindowOverlayEntry == null) {
      setState(() => _showEdit = false);
    }
    gFFI.chatModel.changeCurrentKey(MessageKey(id, ChatModel.clientModeID));
    gFFI.chatModel.toggleChatOverlay(requestSoftKeyboard: requestSoftKeyboard);
  }

  showChatOptions(String id) async {
    onPressVoiceCall() => bind.sessionRequestVoiceCall(sessionId: sessionId);
    onPressEndVoiceCall() => bind.sessionCloseVoiceCall(sessionId: sessionId);

    final isInVoice = [
      VoiceCallStatus.waitingForResponse,
      VoiceCallStatus.connected
    ].contains(gFFI.chatModel.voiceCallStatus.value);

    HapticFeedback.lightImpact();
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'ChatMenu',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 320),
      transitionBuilder: (context, anim1, anim2, child) {
        return ViralToolpadTransition(
          animation: anim1,
          originAlignment: const Alignment(-0.35, 1.0),
          child: child,
        );
      },
      pageBuilder: (context, _, __) {
        return CascadingToolpadHost(
          isRightAnchor: false,
          cardWidth: null,
          builder: (ctx, anim, dismiss) {
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Tool 1: Text Chat (Porcelain White Squircle)
                  CascadingStagger(
                    controller: anim,
                    start: 0.20,
                    end: 0.70,
                    child: _buildChatToolItem(
                      icon: Icons.chat_bubble_rounded,
                      label: "Text Chat",
                      isWhitePorcelain: true,
                      iconColor: const Color(0xFF00C853),
                      onTap: () async {
                        await dismiss();
                        onPressedTextChat(widget.id);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Tool 2: Voice Call
                  CascadingStagger(
                    controller: anim,
                    start: 0.35,
                    end: 0.85,
                    child: _buildChatToolItem(
                      icon: isInVoice ? Icons.call_end_rounded : Icons.call_rounded,
                      label: isInVoice ? "End Call" : "Voice Call",
                      isActive: isInVoice,
                      activeColor: const Color(0xFFFF3B30),
                      iconColor: isInVoice ? const Color(0xFFFF3B30) : const Color(0xFF00FF41),
                      onTap: () async {
                        await dismiss();
                        if (isInVoice) {
                          onPressEndVoiceCall();
                        } else {
                          onPressVoiceCall();
                        }
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildChatToolItem({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isWhitePorcelain = false,
    bool isActive = false,
    Color activeColor = const Color(0xFF00FF41),
    Color? iconColor,
  }) {
    return _buildDisplayTool(
      icon: icon,
      label: label,
      onTap: onTap,
      isWhitePorcelain: isWhitePorcelain,
      isActive: isActive,
      activeColor: activeColor,
      iconColor: iconColor,
    );
  }

  /// aka changeTouchMode
  BottomAppBar getGestureHelp() {
    return BottomAppBar(
        child: SingleChildScrollView(
            controller: ScrollController(),
            padding: EdgeInsets.symmetric(vertical: 10),
            child: GestureHelp(
              touchMode: gFFI.ffiModel.touchMode,
              onTouchModeChange: (t) {
                gFFI.ffiModel.toggleTouchMode();
                final v = gFFI.ffiModel.touchMode ? 'Y' : 'N';
                bind.mainSetLocalOption(key: kOptionTouchMode, value: v);
              },
              virtualMouseMode: gFFI.ffiModel.virtualMouseMode,
              inputModel: gFFI.inputModel,
            )));
  }

  // * Currently mobile does not enable map mode
  // void changePhysicalKeyboardInputMode() async {
  //   var current = await bind.sessionGetKeyboardMode(id: widget.id) ?? "legacy";
  //   gFFI.dialogManager.show((setState, close) {
  //     void setMode(String? v) async {
  //       await bind.sessionSetKeyboardMode(id: widget.id, value: v ?? "");
  //       setState(() => current = v ?? '');
  //       Future.delayed(Duration(milliseconds: 300), close);
  //     }
  //
  //     return CustomAlertDialog(
  //         title: Text(translate('Physical Keyboard Input Mode')),
  //         content: Column(mainAxisSize: MainAxisSize.min, children: [
  //           getRadio('Legacy mode', 'legacy', current, setMode),
  //           getRadio('Map mode', 'map', current, setMode),
  //         ]));
  //   }, clickMaskDismiss: true);
  // }
}

class MobileDisplayPanelInline extends StatefulWidget {
  final String peerId;
  final VoidCallback onCollapse;

  const MobileDisplayPanelInline({
    Key? key,
    required this.peerId,
    required this.onCollapse,
  }) : super(key: key);

  @override
  State<MobileDisplayPanelInline> createState() => _MobileDisplayPanelInlineState();
}

class _MobileDisplayPanelInlineState extends State<MobileDisplayPanelInline> {
  bool _loading = true;
  List<TRadioMenu<String>> _viewStyleRadios = [];
  List<TRadioMenu<String>> _imageQualityRadios = [];
  List<TRadioMenu<String>> _codecRadios = [];
  List<TToggleMenu> _cursorToggles = [];
  List<TToggleMenu> _displayToggles = [];
  List<TToggleMenu> _privacyModeList = [];
  late RxString _viewStyle;
  late RxString _imageQuality;
  late RxString _codec;
  late List<RxBool> _rxCursorToggleValues;
  late List<RxBool> _rxDisplayToggleValues;

  @override
  void initState() {
    super.initState();
    _loadMenus();
  }

  @override
  void reassemble() {
    super.reassemble();
    _loadMenus();
  }

  void _loadMenus() async {
    final privacyModeState = PrivacyModeState.find(widget.peerId);

    final viewStyleRadios = await toolbarViewStyle(context, widget.peerId, gFFI);
    final imageQualityRadios = await toolbarImageQuality(context, widget.peerId, gFFI);
    final codecRadios = await toolbarCodec(context, widget.peerId, gFFI);
    final cursorToggles = await toolbarCursor(context, widget.peerId, gFFI);
    if (isMobile) {
      cursorToggles.add(
        TToggleMenu(
          child: Text(translate('Show virtual mouse')),
          value: gFFI.ffiModel.virtualMouseMode.showVirtualMouse,
          onChanged: (value) async {
            if (value == null) return;
            gFFI.ffiModel.virtualMouseMode.setShowVirtualMouse(value);
            await bind.mainSetLocalOption(
              key: kOptionShowVirtualMouse,
              value: value ? 'Y' : 'N',
            );
          },
        ),
      );
    }
    final displayToggles = await toolbarDisplayToggle(context, widget.peerId, gFFI);

    if (isMobile) {
      displayToggles.insert(
        0,
        TToggleMenu(
          child: Text(translate('Lock canvas')),
          value: gFFI.canvasModel.locked,
          onChanged: (value) => gFFI.canvasModel.setLocked(value == true),
        ),
      );
    }

    List<TToggleMenu> privacyModeList = [];
    if ((gFFI.ffiModel.pi.features.privacyMode && gFFI.ffiModel.keyboard) ||
        privacyModeState.isNotEmpty) {
      privacyModeList = toolbarPrivacyMode(privacyModeState, context, widget.peerId, gFFI);
      if (privacyModeList.length == 1) {
        displayToggles.add(privacyModeList[0]);
      }
    }

    if (!mounted) return;

    setState(() {
      _viewStyleRadios = viewStyleRadios;
      _imageQualityRadios = imageQualityRadios;
      _codecRadios = codecRadios;
      _cursorToggles = cursorToggles;
      _displayToggles = displayToggles;
      _privacyModeList = privacyModeList;

      _viewStyle = (viewStyleRadios.isNotEmpty ? viewStyleRadios[0].groupValue : '').obs;
      _imageQuality = (imageQualityRadios.isNotEmpty ? imageQualityRadios[0].groupValue : '').obs;
      _codec = (codecRadios.isNotEmpty ? codecRadios[0].groupValue : '').obs;

      _rxCursorToggleValues = cursorToggles.map((e) => e.value.obs).toList();
      _rxDisplayToggleValues = displayToggles.map((e) => e.value.obs).toList();
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 36),
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Color(0xFFFF8C42),
            ),
          ),
        ),
      );
    }

    final pi = gFFI.ffiModel.pi;
    final privacyModeState = PrivacyModeState.find(widget.peerId);

    // 1. Multi-monitor buttons
    var displays = <Widget>[];
    final image = gFFI.ffiModel.getConnectionImageText();
    if (image != null) {
      displays.add(Padding(padding: const EdgeInsets.only(top: 4, bottom: 4), child: image));
    }
    if (pi.displays.length > 1 &&
        pi.currentDisplay != kAllDisplayValue &&
        (privacyModeState.isEmpty ||
            allowDisplaySwitchInPrivacyMode(pi, privacyModeState.value))) {
      final cur = pi.currentDisplay;
      final children = <Widget>[];
      for (var i = 0; i < pi.displays.length; ++i) {
        final isSelected = i == cur;
        children.add(InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            if (i == cur) return;
            openMonitorInTheSameTab(i, gFFI, pi);
            widget.onCollapse();
            TopGlassNotification.show(
              context,
              message: "🖥️ Switched to Display ${i + 1}",
              accent: const Color(0xFFFF8C42),
            );
          },
          child: Container(
            width: 44,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isSelected ? const Color(0xFFFF8C42) : const Color(0x30FFFFFF),
                width: 1.2,
              ),
              color: isSelected ? const Color(0x35FF8C42) : const Color(0x18FFFFFF),
            ),
            child: Center(
              child: Text(
                (i + 1).toString(),
                style: TextStyle(
                  color: isSelected ? const Color(0xFFFF8C42) : Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        ));
      }
      displays.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          children: children,
        ),
      ));
    }

    // 2. View Style Radios
    final viewStyleWidgets = [
      for (var e in _viewStyleRadios)
        Obx(() => getRadio<String>(
          e.child,
          e.value,
          _viewStyle.value,
          e.onChanged != null
              ? (v) {
                  e.onChanged?.call(v);
                  if (v != null) _viewStyle.value = v;
                }
              : null,
        )),
      Obx(() => _viewStyle.value == kRemoteViewStyleCustom
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: MobileCustomScaleControls(ffi: gFFI),
            )
          : const SizedBox.shrink()),
    ];

    // 3. Image Quality Radios
    final imageQualityWidgets = [
      for (var e in _imageQualityRadios)
        Obx(() => getRadio<String>(
          e.child,
          e.value,
          _imageQuality.value,
          e.onChanged != null
              ? (v) {
                  e.onChanged?.call(v);
                  if (v != null) _imageQuality.value = v;
                }
              : null,
        )),
    ];

    // 4. Codec Radios
    final codecWidgets = [
      for (var e in _codecRadios)
        Obx(() => getRadio<String>(
          e.child,
          e.value,
          _codec.value,
          e.onChanged != null
              ? (v) {
                  e.onChanged?.call(v);
                  if (v != null) _codec.value = v;
                }
              : null,
        )),
    ];

    // 5. Resolution & Virtual display menus
    var popupDialogMenus = <Widget>[];
    final resolution = getResolutionMenu(gFFI, widget.peerId);
    if (resolution != null) {
      popupDialogMenus.add(ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        visualDensity: VisualDensity.compact,
        title: resolution.child,
        trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Color(0x80FFFFFF)),
        onTap: () {
          widget.onCollapse();
          resolution.onPressed?.call();
        },
      ));
    }
    final virtualDisplayMenu = getVirtualDisplayMenu(gFFI, widget.peerId);
    if (virtualDisplayMenu != null) {
      popupDialogMenus.add(ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        visualDensity: VisualDensity.compact,
        title: virtualDisplayMenu.child,
        trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Color(0x80FFFFFF)),
        onTap: () {
          widget.onCollapse();
          virtualDisplayMenu.onPressed?.call();
        },
      ));
    }

    // 6. Cursor & Display Toggles
    final cursorTogglesList = _cursorToggles
        .asMap()
        .entries
        .map((e) => Obx(() => CheckboxListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          visualDensity: VisualDensity.compact,
          value: _rxCursorToggleValues[e.key].value,
          onChanged: e.value.onChanged != null
              ? (v) {
                  e.value.onChanged?.call(v);
                  if (v != null) _rxCursorToggleValues[e.key].value = v;
                }
              : null,
          title: e.value.child,
        )))
        .toList();

    final displayTogglesList = _displayToggles
        .asMap()
        .entries
        .map((e) => Obx(() => CheckboxListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          visualDensity: VisualDensity.compact,
          value: _rxDisplayToggleValues[e.key].value,
          onChanged: e.value.onChanged != null
              ? (v) {
                  e.value.onChanged?.call(v);
                  if (v != null) _rxDisplayToggleValues[e.key].value = v;
                }
              : null,
          title: e.value.child,
        )))
        .toList();

    // 7. Privacy mode widget
    Widget privacyModeWidget = const SizedBox.shrink();
    if (_privacyModeList.length > 1) {
      privacyModeWidget = ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        visualDensity: VisualDensity.compact,
        title: Text(translate('Privacy mode')),
        trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: Color(0x80FFFFFF)),
        onTap: () {
          widget.onCollapse();
          setPrivacyModeDialog(gFFI.dialogManager, _privacyModeList, privacyModeState);
        },
      );
    }

    const divider = Divider(height: 12, thickness: 0.6, color: Color(0x20FFFFFF));

    return Theme(
      data: Theme.of(context).copyWith(
        unselectedWidgetColor: const Color(0x80FFFFFF),
        radioTheme: RadioThemeData(
          fillColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const Color(0xFFFF8C42);
            }
            return const Color(0x60FFFFFF);
          }),
        ),
        checkboxTheme: CheckboxThemeData(
          fillColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const Color(0xFFFF8C42);
            }
            return const Color(0x60FFFFFF);
          }),
          checkColor: WidgetStateProperty.all(Colors.black),
        ),
        listTileTheme: const ListTileThemeData(
          textColor: Colors.white,
          iconColor: Colors.white70,
          dense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 0),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...displays,
          if (displays.isNotEmpty) divider,
          _DisplayDropdownSection(
            title: translate('View mode'),
            currentDisplay: Obx(() {
              final cur = _viewStyle.value;
              String label = "Adaptive";
              for (var r in _viewStyleRadios) {
                if (r.value == cur) {
                  if (r.child is Text) label = (r.child as Text).data ?? cur;
                }
              }
              return Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13, fontWeight: FontWeight.w400),
              );
            }),
            children: viewStyleWidgets,
          ),
          _DisplayDropdownSection(
            title: translate('Image Quality'),
            currentDisplay: Obx(() {
              final cur = _imageQuality.value;
              String label = "Balanced";
              for (var r in _imageQualityRadios) {
                if (r.value == cur) {
                  if (r.child is Text) label = (r.child as Text).data ?? cur;
                }
              }
              return Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13, fontWeight: FontWeight.w400),
              );
            }),
            children: imageQualityWidgets,
          ),
          if (_codecRadios.isNotEmpty)
            _DisplayDropdownSection(
              title: translate('Codec'),
              currentDisplay: Obx(() {
                final cur = _codec.value;
                String label = "Auto";
                for (var r in _codecRadios) {
                  if (r.value == cur) {
                    if (r.child is Text) label = (r.child as Text).data ?? cur;
                  }
                }
                return Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13, fontWeight: FontWeight.w400),
                );
              }),
              children: codecWidgets,
            ),
          if (popupDialogMenus.isNotEmpty || cursorTogglesList.isNotEmpty || displayTogglesList.isNotEmpty)
            divider,
          ...popupDialogMenus,
          if (popupDialogMenus.isNotEmpty && (cursorTogglesList.isNotEmpty || displayTogglesList.isNotEmpty))
            divider,
          ...cursorTogglesList,
          if (cursorTogglesList.isNotEmpty && displayTogglesList.isNotEmpty)
            divider,
          ...displayTogglesList,
          privacyModeWidget,
        ],
      ),
    );
  }
}

class _DisplayDropdownSection extends StatefulWidget {
  final String title;
  final Widget? currentDisplay;
  final List<Widget> children;

  const _DisplayDropdownSection({
    Key? key,
    required this.title,
    this.currentDisplay,
    required this.children,
  }) : super(key: key);

  @override
  State<_DisplayDropdownSection> createState() => _DisplayDropdownSectionState();
}

class _DisplayDropdownSectionState extends State<_DisplayDropdownSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          visualDensity: VisualDensity.compact,
          title: Text(
            widget.title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.currentDisplay != null) ...[
                widget.currentDisplay!,
                const SizedBox(width: 8),
              ],
              AnimatedRotation(
                turns: _expanded ? 0.25 : 0.0,
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                child: const Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 14,
                  color: Color(0x80FFFFFF),
                ),
              ),
            ],
          ),
          onTap: () => setState(() => _expanded = !_expanded),
        ),
        AnimatedCrossFade(
          firstChild: const SizedBox.shrink(),
          secondChild: Container(
            margin: const EdgeInsets.only(left: 8, right: 8, bottom: 4),
            decoration: BoxDecoration(
              color: const Color(0x10FFFFFF),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...widget.children,
                const SizedBox(height: 2),
              ],
            ),
          ),
          crossFadeState: _expanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 200),
        ),
      ],
    );
  }
}

class KeyHelpTools extends StatelessWidget {
  final bool keyboardIsVisible;
  final bool showGestureHelp;
  final VoidCallback? onDismissKeyboard;

  bool get requestShow => false;

  const KeyHelpTools({
    Key? key,
    required this.keyboardIsVisible,
    required this.showGestureHelp,
    this.onDismissKeyboard,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

class ImagePaint extends StatelessWidget {
  final FfiModel ffiModel;
  ImagePaint({Key? key, required this.ffiModel}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final m = Provider.of<ImageModel>(context);
    final c = Provider.of<CanvasModel>(context);
    var s = c.scale;
    if (ffiModel.isPeerLinux) {
      final displays = ffiModel.pi.getCurDisplays();
      if (displays.isNotEmpty) {
        s = s / displays[0].scale;
      }
    }
    final adjust = c.getAdjustY();
    debugPrint("DEBUG_CANVAS: ImagePaint: c.x=${c.x}, c.y=${c.y}, s=$s, img=${m.image?.width}x${m.image?.height}, size=${c.size}");
    return CustomPaint(
      painter: ImagePainter(
          image: m.image, x: c.x / s, y: (c.y + adjust) / s, scale: s),
    );
  }
}

class CursorPaint extends StatelessWidget {
  late final String id;
  CursorPaint(this.id);

  @override
  Widget build(BuildContext context) {
    final m = Provider.of<CursorModel>(context);
    final c = Provider.of<CanvasModel>(context);
    final ffiModel = Provider.of<FfiModel>(context);
    final s = c.scale;
    double hotx = m.hotx;
    double hoty = m.hoty;
    var image = m.image;
    if (image == null) {
      if (preDefaultCursor.image != null) {
        image = preDefaultCursor.image;
        hotx = preDefaultCursor.image!.width / 2;
        hoty = preDefaultCursor.image!.height / 2;
      }
    }
    if (preForbiddenCursor.image != null &&
        !ffiModel.viewOnly &&
        !ffiModel.keyboard &&
        !ShowRemoteCursorState.find(id).value) {
      image = preForbiddenCursor.image;
      hotx = preForbiddenCursor.image!.width / 2;
      hoty = preForbiddenCursor.image!.height / 2;
    }
    if (image == null) {
      return Offstage();
    }

    final minSize = 12.0;
    double mins =
        minSize / (image.width > image.height ? image.width : image.height);
    double factor = 1.0;
    if (s < mins) {
      factor = s / mins;
    }
    final s2 = s < mins ? mins : s;
    final adjust = c.getAdjustY();
    return CustomPaint(
      painter: ImagePainter(
          image: image,
          x: (m.x - hotx) * factor + c.x / s2,
          y: (m.y - hoty) * factor + (c.y + adjust) / s2,
          scale: s2),
    );
  }
}

void showOptions(
    BuildContext context, String id, OverlayDialogManager dialogManager) async {
  final pi = gFFI.ffiModel.pi;

  List<TRadioMenu<String>> viewStyleRadios =
      await toolbarViewStyle(context, id, gFFI);
  List<TRadioMenu<String>> imageQualityRadios =
      await toolbarImageQuality(context, id, gFFI);
  List<TRadioMenu<String>> codecRadios = await toolbarCodec(context, id, gFFI);
  List<TToggleMenu> cursorToggles = await toolbarCursor(context, id, gFFI);

  final viewStyle =
      (viewStyleRadios.isNotEmpty ? viewStyleRadios[0].groupValue : kRemoteViewStyleAdaptive).obs;
  final imageQuality =
      (imageQualityRadios.isNotEmpty ? imageQualityRadios[0].groupValue : kRemoteImageQualityBalanced).obs;
  final codec = (codecRadios.isNotEmpty ? codecRadios[0].groupValue : '').obs;
  final isLocked = gFFI.canvasModel.locked.obs;
  final cursorEnabled = (cursorToggles.isNotEmpty ? cursorToggles[0].value : true).obs;
  final isFollowCursor = (cursorToggles.length > 1 ? cursorToggles[1].value : false).obs;
  final isQualityMonitor = bind.sessionGetToggleOptionSync(
          sessionId: gFFI.sessionId, arg: 'show-quality-monitor').obs;

  final infoText = ''.obs;
  Timer? infoTimer;
  void updateInfo(String msg) {
    infoText.value = msg;
    infoTimer?.cancel();
    infoTimer = Timer(const Duration(milliseconds: 3200), () {
      if (infoText.value == msg) {
        infoText.value = '';
      }
    });
  }

  HapticFeedback.lightImpact();
  showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'DisplayOptionsMenu',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 320),
    transitionBuilder: (context, anim1, anim2, child) {
      return ViralToolpadTransition(
        animation: anim1,
        originAlignment: const Alignment(-0.85, 1.0),
        child: child,
      );
    },
        pageBuilder: (context, _, __) {
      return CascadingToolpadHost(
        isRightAnchor: false,
        cardWidth: 260,
        cardConstraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.72,
        ),
        builder: (ctx, anim, dismiss) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Live Info HUD (Animated Explanation Badge)
                  CascadingStagger(
                    controller: anim,
                    start: 0.15,
                    end: 0.50,
                    child: Obx(() => Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141720),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: infoText.value.isNotEmpty
                              ? const Color(0xFFFF8C42).withValues(alpha: 0.6)
                              : const Color(0x22FFFFFF),
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            infoText.value.isNotEmpty
                                ? Icons.info_outline_rounded
                                : Icons.sensors_rounded,
                            size: 12,
                            color: infoText.value.isNotEmpty
                                ? const Color(0xFFFF8C42)
                                : const Color(0xFF00FF41),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              child: Text(
                                infoText.value.isNotEmpty
                                    ? infoText.value
                                    : "Display & Stream Control • Tap for info",
                                key: ValueKey(infoText.value),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: infoText.value.isNotEmpty
                                      ? Colors.white
                                      : const Color(0xFF9EA6B8),
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w600,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )),
                  ),

                  // Zoom slider if custom scale is active
                  Obx(() => viewStyle.value == kRemoteViewStyleCustom
                      ? Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: MobileCustomScaleControls(ffi: gFFI),
                        )
                      : const SizedBox.shrink()),

                  // GROUP 1: VIEW & SCALING
                  CascadingStagger(
                    controller: anim,
                    start: 0.20,
                    end: 0.60,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildDisplayGroupHeader("VIEW & SCALING", Icons.aspect_ratio_rounded),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Obx(() => _buildDisplayTool(
                              icon: Icons.fit_screen_rounded,
                              label: "Fit Screen",
                              isActive: viewStyle.value == kRemoteViewStyleAdaptive,
                              activeColor: const Color(0xFFFF8C42),
                              onTap: () {
                                bind.sessionSetViewStyle(
                                        sessionId: gFFI.sessionId,
                                        value: kRemoteViewStyleAdaptive)
                                    .then((_) => gFFI.canvasModel.updateViewStyle());
                                viewStyle.value = kRemoteViewStyleAdaptive;
                                updateInfo("Adaptive: Fit to full mobile screen");
                              },
                            )),
                            Obx(() => _buildDisplayTool(
                              icon: Icons.aspect_ratio_rounded,
                              label: "Original",
                              isActive: viewStyle.value == kRemoteViewStyleOriginal,
                              activeColor: const Color(0xFFFF8C42),
                              onTap: () {
                                bind.sessionSetViewStyle(
                                        sessionId: gFFI.sessionId,
                                        value: kRemoteViewStyleOriginal)
                                    .then((_) => gFFI.canvasModel.updateViewStyle());
                                viewStyle.value = kRemoteViewStyleOriginal;
                                updateInfo("Original: 1:1 pixel mapping without scale");
                              },
                            )),
                            Obx(() => _buildDisplayTool(
                              icon: Icons.zoom_in_rounded,
                              label: "Zoom",
                              isActive: viewStyle.value == kRemoteViewStyleCustom,
                              activeColor: const Color(0xFF00F0FF),
                              onTap: () {
                                bind.sessionSetViewStyle(
                                        sessionId: gFFI.sessionId,
                                        value: kRemoteViewStyleCustom)
                                    .then((_) => gFFI.canvasModel.updateViewStyle());
                                viewStyle.value = kRemoteViewStyleCustom;
                                updateInfo("Custom scale: Adjust slider to zoom");
                              },
                            )),
                            Obx(() => _buildDisplayTool(
                              icon: isLocked.value ? Icons.lock_rounded : Icons.lock_open_rounded,
                              label: isLocked.value ? "Locked" : "Lock View",
                              isActive: isLocked.value,
                              activeColor: const Color(0xFFFFB800),
                              iconColor: isLocked.value ? const Color(0xFFFFB800) : Colors.white,
                              onTap: () {
                                final next = !isLocked.value;
                                gFFI.canvasModel.setLocked(next);
                                isLocked.value = next;
                                updateInfo(next ? "Canvas locked: Pan & pinch disabled" : "Canvas unlocked: Normal navigation");
                              },
                            )),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // GROUP 2: STREAM & QUALITY
                  CascadingStagger(
                    controller: anim,
                    start: 0.35,
                    end: 0.75,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildDisplayGroupHeader("STREAM & QUALITY", Icons.high_quality_rounded),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Obx(() => _buildDisplayTool(
                              icon: Icons.high_quality_rounded,
                              label: "HD Quality",
                              isActive: imageQuality.value == kRemoteImageQualityBest,
                              activeColor: const Color(0xFF00FF41),
                              iconColor: imageQuality.value == kRemoteImageQualityBest
                                  ? const Color(0xFF00FF41)
                                  : Colors.white,
                              onTap: () {
                                bind.sessionSetImageQuality(
                                    sessionId: gFFI.sessionId,
                                    value: kRemoteImageQualityBest);
                                imageQuality.value = kRemoteImageQualityBest;
                                updateInfo("HD Stream: Maximum visual clarity & 60 FPS");
                              },
                            )),
                            Obx(() => _buildDisplayTool(
                              icon: Icons.speed_rounded,
                              label: "Balanced",
                              isActive: imageQuality.value == kRemoteImageQualityBalanced,
                              activeColor: const Color(0xFF38BDF8),
                              iconColor: imageQuality.value == kRemoteImageQualityBalanced
                                  ? const Color(0xFF38BDF8)
                                  : Colors.white,
                              onTap: () {
                                bind.sessionSetImageQuality(
                                    sessionId: gFFI.sessionId,
                                    value: kRemoteImageQualityBalanced);
                                imageQuality.value = kRemoteImageQualityBalanced;
                                updateInfo("Balanced: Optimal performance & speed");
                              },
                            )),
                            Obx(() => _buildDisplayTool(
                              icon: Icons.offline_bolt_rounded,
                              label: "Fast / Low",
                              isActive: imageQuality.value == kRemoteImageQualityLow,
                              activeColor: const Color(0xFFFFB800),
                              iconColor: imageQuality.value == kRemoteImageQualityLow
                                  ? const Color(0xFFFFB800)
                                  : Colors.white,
                              onTap: () {
                                bind.sessionSetImageQuality(
                                    sessionId: gFFI.sessionId,
                                    value: kRemoteImageQualityLow);
                                imageQuality.value = kRemoteImageQualityLow;
                                updateInfo("Fast / Low: Smooth playback on slow networks");
                              },
                            )),
                            Obx(() => _buildDisplayTool(
                              icon: Icons.movie_creation_rounded,
                              label: codec.value.isEmpty ? "Codec" : codec.value.toUpperCase(),
                              isActive: codec.value.isNotEmpty && codec.value != 'auto',
                              activeColor: const Color(0xFFA855F7),
                              iconColor: codec.value.isNotEmpty && codec.value != 'auto'
                                  ? const Color(0xFFA855F7)
                                  : Colors.white,
                              onTap: () {
                                if (codecRadios.isNotEmpty) {
                                  final curIdx = codecRadios.indexWhere((e) => e.value == codec.value);
                                  final nextIdx = (curIdx + 1) % codecRadios.length;
                                  final nextItem = codecRadios[nextIdx];
                                  nextItem.onChanged?.call(nextItem.value);
                                  codec.value = nextItem.value;
                                  updateInfo("Video Codec: ${nextItem.value.toUpperCase()} active");
                                } else {
                                  updateInfo("Default codec active");
                                }
                              },
                            )),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // GROUP 3: DISPLAY & ACTIONS
                  CascadingStagger(
                    controller: anim,
                    start: 0.50,
                    end: 0.88,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildDisplayGroupHeader("DISPLAY & ACTIONS", Icons.tv_rounded),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _buildDisplayTool(
                              icon: Icons.desktop_windows_rounded,
                              label: pi.displays.length > 1
                                  ? "Disp ${pi.currentDisplay + 1}/${pi.displays.length}"
                                  : "Display 1",
                              isWhitePorcelain: true,
                              iconColor: const Color(0xFFFF8C42),
                              onTap: () async {
                                if (pi.displays.length > 1) {
                                  final nextDisplay =
                                      (pi.currentDisplay + 1) % pi.displays.length;
                                  await dismiss();
                                  openMonitorInTheSameTab(nextDisplay, gFFI, pi);
                                } else {
                                  updateInfo("Single physical display active");
                                }
                              },
                            ),
                            _buildDisplayTool(
                              icon: Icons.settings_overscan_rounded,
                              label: "Resolution",
                              isWhitePorcelain: true,
                              iconColor: const Color(0xFF00C853),
                              onTap: () async {
                                final resMenu = getResolutionMenu(gFFI, id);
                                if (resMenu != null) {
                                  await dismiss();
                                  resMenu.onPressed?.call();
                                } else {
                                  showToast("Resolution is managed by remote OS");
                                }
                              },
                            ),
                            Obx(() => _buildDisplayTool(
                              icon: Icons.speed_outlined,
                              label: "FPS Stats",
                              isActive: isQualityMonitor.value,
                              activeColor: const Color(0xFF00FF41),
                              iconColor: isQualityMonitor.value ? const Color(0xFF00FF41) : Colors.white,
                              onTap: () async {
                                await bind.sessionToggleOption(
                                    sessionId: gFFI.sessionId, value: 'show-quality-monitor');
                                final next = !isQualityMonitor.value;
                                isQualityMonitor.value = next;
                                gFFI.qualityMonitorModel.checkShowQualityMonitor(gFFI.sessionId);
                                updateInfo(next ? "Quality Monitor: Live FPS, ping & bitrate active" : "Quality Monitor overlay disabled");
                              },
                            )),
                            _buildDisplayTool(
                              icon: Icons.add_to_queue_rounded,
                              label: "Virtual",
                              isWhitePorcelain: true,
                              iconColor: const Color(0xFF38BDF8),
                              onTap: () async {
                                final vMenu = getVirtualDisplayMenu(gFFI, id);
                                if (vMenu != null) {
                                  await dismiss();
                                  vMenu.onPressed?.call();
                                } else {
                                  updateInfo("Virtual display driver not available");
                                }
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),

                  // GROUP 4: MOUSE & CURSOR
                  CascadingStagger(
                    controller: anim,
                    start: 0.62,
                    end: 0.98,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildDisplayGroupHeader("MOUSE & CURSOR", Icons.mouse_rounded),
                        Row(
                          children: [
                            Obx(() => _buildDisplayTool(
                              icon: cursorEnabled.value ? Icons.mouse_rounded : Icons.near_me_disabled_rounded,
                              label: "Cursor",
                              isActive: cursorEnabled.value,
                              activeColor: const Color(0xFFFF8C42),
                              iconColor: cursorEnabled.value ? const Color(0xFFFF8C42) : Colors.white54,
                              onTap: () {
                                if (cursorToggles.isNotEmpty && cursorToggles[0].onChanged != null) {
                                  final next = !cursorEnabled.value;
                                  cursorToggles[0].onChanged?.call(next);
                                  cursorEnabled.value = next;
                                  updateInfo(next ? "Remote cursor visible" : "Remote cursor hidden");
                                }
                              },
                            )),
                            const SizedBox(width: 14),
                            Obx(() => _buildDisplayTool(
                              icon: Icons.track_changes_rounded,
                              label: "Follow",
                              isActive: isFollowCursor.value,
                              activeColor: const Color(0xFF00F0FF),
                              iconColor: isFollowCursor.value ? const Color(0xFF00F0FF) : Colors.white54,
                              onTap: () {
                                if (cursorToggles.length > 1 && cursorToggles[1].onChanged != null) {
                                  final next = !isFollowCursor.value;
                                  cursorToggles[1].onChanged?.call(next);
                                  isFollowCursor.value = next;
                                  updateInfo(next ? "Auto-follow cursor: Camera tracks mouse" : "Auto-follow cursor disabled");
                                } else {
                                  updateInfo("Mouse tracking not applicable");
                                }
                              },
                            )),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  ).then((value) {
    infoTimer?.cancel();
    _disableAndroidSoftKeyboard();
  });
}

Widget _buildDisplayGroupHeader(String title, IconData icon, {Color iconColor = const Color(0xFFFF8C42)}) {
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

Widget _buildDisplayTool({
  required IconData icon,
  required String label,
  required VoidCallback onTap,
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
            width: 46,
            height: 46,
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
                  size: 21,
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 4),
      SizedBox(
        width: 62,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            style: const TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    ],
  );
}

TTextMenu? getVirtualDisplayMenu(FFI ffi, String id) {
  if (!showVirtualDisplayMenu(ffi)) {
    return null;
  }
  return TTextMenu(
    child: Text(translate("Virtual display")),
    onPressed: () {
      ffi.dialogManager.show((setState, close, context) {
        final children = getVirtualDisplayMenuChildren(ffi, id, close);
        return CustomAlertDialog(
          title: Text(translate('Virtual display')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        );
      }, clickMaskDismiss: true, backDismiss: true).then((value) {
        if (isMobile) {
        bind.sessionSetViewStyle(sessionId: gFFI.sessionId, value: kRemoteViewStyleAdaptive)
            .then((_) => gFFI.canvasModel.resetToMinScale());
        gFFI.ffiModel.virtualMouseMode.setShowVirtualMouse(true);
      }
      _disableAndroidSoftKeyboard();
      });
    },
  );
}

TTextMenu? getResolutionMenu(FFI ffi, String id) {
  final ffiModel = ffi.ffiModel;
  final pi = ffiModel.pi;
  final resolutions = pi.resolutions;
  final display = pi.tryGetDisplayIfNotAllDisplay(display: pi.currentDisplay);

  final visible =
      ffiModel.keyboard && (resolutions.length > 1) && display != null;
  if (!visible) return null;

  return TTextMenu(
    child: Text(translate("Resolution")),
    onPressed: () {
      ffi.dialogManager.show((setState, close, context) {
        final children = resolutions
            .map((e) => getRadio<String>(
                  Text('${e.width}x${e.height}'),
                  '${e.width}x${e.height}',
                  '${display.width}x${display.height}',
                  (value) {
                    close();
                    bind.sessionChangeResolution(
                      sessionId: ffi.sessionId,
                      display: pi.currentDisplay,
                      width: e.width,
                      height: e.height,
                    );
                  },
                ))
            .toList();
        return CustomAlertDialog(
          title: Text(translate('Resolution')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: children,
          ),
        );
      }, clickMaskDismiss: true, backDismiss: true).then((value) {
        if (isMobile) {
        bind.sessionSetViewStyle(sessionId: gFFI.sessionId, value: kRemoteViewStyleAdaptive)
            .then((_) => gFFI.canvasModel.resetToMinScale());
        gFFI.ffiModel.virtualMouseMode.setShowVirtualMouse(true);
      }
      _disableAndroidSoftKeyboard();
      });
    },
  );
}

void sendPrompt(bool isMac, String key) {
  final old = isMac ? gFFI.inputModel.command : gFFI.inputModel.ctrl;
  if (isMac) {
    gFFI.inputModel.command = true;
  } else {
    gFFI.inputModel.ctrl = true;
  }
  gFFI.inputModel.inputKey(key);
  if (isMac) {
    gFFI.inputModel.command = old;
  } else {
    gFFI.inputModel.ctrl = old;
  }
}

class FABLocation extends FloatingActionButtonLocation {
  FloatingActionButtonLocation location;
  double offsetX;
  double offsetY;
  FABLocation(this.location, this.offsetX, this.offsetY);

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    final offset = location.getOffset(scaffoldGeometry);
    return Offset(offset.dx + offsetX, offset.dy + offsetY);
  }
}








