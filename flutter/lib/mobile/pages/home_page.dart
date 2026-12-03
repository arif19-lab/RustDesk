import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/mobile/pages/server_page.dart';
import 'package:flutter_hbb/mobile/pages/settings_page.dart';
import 'package:flutter_hbb/web/settings_page.dart';
import 'package:get/get.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../common.dart';
import '../../common/widgets/chat_page.dart';
import '../../models/platform_model.dart';
import '../../models/state_model.dart';
import 'connection_page.dart';

abstract class PageShape extends Widget {
  final String title = "";
  final Widget icon = Icon(null);
  final List<Widget> appBarActions = [];
}

class HomePage extends StatefulWidget {
  static final homeKey = GlobalKey<HomePageState>();

  HomePage() : super(key: homeKey);

  @override
  HomePageState createState() => HomePageState();
}

class HomePageState extends State<HomePage> with TickerProviderStateMixin {
  var _selectedIndex = 0;
  int get selectedIndex => _selectedIndex;
  final List<PageShape> _pages = [];
  int _chatPageTabIndex = -1;
  bool get isChatPageCurrentTab => isAndroid
      ? _selectedIndex == _chatPageTabIndex
      : false; // change this when ios have chat page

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

  void refreshPages() {
    setState(() {
      initPages();
    });
  }

  @override
  void initState() {
    super.initState();
    initPages();
  }

  @override
  void dispose() {
    _extraBtnReactionController?.dispose();
    super.dispose();
  }

  void initPages() {
    _pages.clear();
    if (!bind.isIncomingOnly()) {
      _pages.add(ConnectionPage(appBarActions: const []));
    }
    if (isAndroid && !bind.isOutgoingOnly()) {
      _chatPageTabIndex = _pages.length;
      _pages.addAll([ChatPage(type: ChatPageType.mobileMain), ServerPage()]);
    }
    _pages.add(SettingsPage());
  }

  void _onSelectTab(int index) {
    if (index < 0 || index >= _pages.length) return;
    HapticFeedback.selectionClick();
    if (_selectedIndex != index) {
      setState(() {
        _selectedIndex = index;
        if (isChatPageCurrentTab) {
          gFFI.chatModel.hideChatIconOverlay();
          gFFI.chatModel.hideChatWindowOverlay();
          gFFI.chatModel.mobileClearClientUnread(
              gFFI.chatModel.currentKey.connId);
        }
      });
    }
  }

  void setSelectedIndex(int index) => _onSelectTab(index);

  Widget _buildFloatingTabBox({
    required IconData icon,
    required bool active,
    bool hasBadge = false,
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
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Icon(
                icon,
                size: 26,
                color: active ? const Color(0xFFFF8C42) : const Color(0xFFF1F5F9),
              ),
              if (hasBadge)
                Positioned(
                  top: 0,
                  right: -2,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF8C42),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFFF8C42).withValues(alpha: 0.6),
                          blurRadius: 4,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCyberBottomDock() {
    final mediaQuery = MediaQuery.of(context);
    final isKeyboardOpen = mediaQuery.viewInsets.bottom > 80.0;
    if (isKeyboardOpen) return const SizedBox.shrink();

    final bool isSettingsSelected = _selectedIndex == 3;
    final int capsuleSelectedIndex = _selectedIndex.clamp(0, 2);
    final bool showIndicator = !isSettingsSelected;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6.0, top: 2.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: GlassTabBar.bottom(
                quality: GlassQuality.standard,
                barHeight: 68,
                selectedIndex: capsuleSelectedIndex,
                showIndicator: showIndicator,
                onTabSelected: (index) {
                  _onSelectTab(index);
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
                      icon: Icons.connected_tv_rounded,
                      active: _selectedIndex == 0,
                    ),
                    activeIcon: _buildFloatingTabBox(
                      icon: Icons.connected_tv_rounded,
                      active: _selectedIndex == 0,
                    ),
                  ),
                  GlassTab(
                    icon: Obx(() => _buildFloatingTabBox(
                      icon: Icons.chat_bubble_outline_rounded,
                      active: _selectedIndex == 1,
                      hasBadge: gFFI.chatModel.mobileUnreadSum.value > 0,
                    )),
                    activeIcon: Obx(() => _buildFloatingTabBox(
                      icon: Icons.chat_bubble_rounded,
                      active: _selectedIndex == 1,
                      hasBadge: gFFI.chatModel.mobileUnreadSum.value > 0,
                    )),
                  ),
                  GlassTab(
                    icon: _buildFloatingTabBox(
                      icon: Icons.mobile_screen_share_rounded,
                      active: _selectedIndex == 2,
                    ),
                    activeIcon: _buildFloatingTabBox(
                      icon: Icons.mobile_screen_share_rounded,
                      active: _selectedIndex == 2,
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
                            glassColor: isSettingsSelected
                                ? const Color(0x55FF8C42)
                                : const Color(0x381E222A),
                            thickness: isSettingsSelected ? 38 : 34,
                            blur: 26,
                            frost: 18,
                            frostOpacity: 0.90,
                            refractiveIndex: 1.26,
                            chromaticAberration: 0.05,
                            rimLight: isSettingsSelected ? 2.2 : 1.50,
                            rimShade: 0.95,
                            rimShadeEnds: 0.5,
                            edgeAbsorption: 0.035,
                            shadow: [
                              BoxShadow(
                                color: isSettingsSelected
                                    ? const Color(0x60FF8C42)
                                    : Colors.black.withValues(alpha: 0.45),
                                blurRadius: isSettingsSelected ? 12 : 8,
                                spreadRadius: isSettingsSelected ? 1.5 : 0.5,
                                offset: const Offset(0, 3),
                              ),
                              BoxShadow(
                                color: isSettingsSelected
                                    ? const Color(0x60FFFFFF)
                                    : const Color(0x30FFFFFF),
                                blurRadius: 1.5,
                                offset: const Offset(0, -1),
                              ),
                            ],
                          ),
                          child: Center(
                            child: AnimatedRotation(
                              turns: isSettingsSelected ? 0.25 : 0.0,
                              duration: const Duration(milliseconds: 300),
                              curve: Curves.easeOutCubic,
                              child: Icon(
                                Icons.settings_rounded,
                                size: 26,
                                color: isSettingsSelected
                                    ? const Color(0xFFFF8C42)
                                    : const Color(0xFFF1F5F9),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  label: 'Settings',
                  placement: GlassExtraButtonPlacement.right,
                  onTap: () {
                    _extraBtnCtrl.forward(from: 0.0);
                    _onSelectTab(3);
                  },
                ),
              ),
            ),
            Offstage(
              offstage: true,
              child: BottomNavigationBar(
                key: navigationBarKey,
                items: _pages
                    .map((page) =>
                        BottomNavigationBarItem(icon: page.icon, label: page.title))
                    .toList(),
                currentIndex: _selectedIndex.clamp(0, math.max(0, _pages.length - 1)),
                type: BottomNavigationBarType.fixed,
                onTap: (index) => _onSelectTab(index),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_pages.isEmpty) {
      initPages();
    }
    return WillPopScope(
      onWillPop: () async {
        if (_selectedIndex != 0) {
          _onSelectTab(0);
          return false;
        }
        return true;
      },
      child: Scaffold(
        appBar: AppBar(
          centerTitle: true,
          title: appTitle(),
          actions: _pages.isNotEmpty && _selectedIndex < _pages.length
              ? _pages.elementAt(_selectedIndex).appBarActions
              : [],
        ),
        bottomNavigationBar: _buildCyberBottomDock(),
        body: _pages.isNotEmpty && _selectedIndex < _pages.length
            ? _pages.elementAt(_selectedIndex)
            : const SizedBox.shrink(),
      ),
    );
  }

  Widget appTitle() {
    final currentUser = gFFI.chatModel.currentUser;
    final currentKey = gFFI.chatModel.currentKey;
    if (isChatPageCurrentTab &&
        currentUser != null &&
        currentKey.peerId.isNotEmpty) {
      final connected =
          gFFI.serverModel.clients.any((e) => e.id == currentKey.connId);
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Tooltip(
            message: currentKey.isOut
                ? translate('Outgoing connection')
                : translate('Incoming connection'),
            child: Icon(
              currentKey.isOut
                  ? Icons.call_made_rounded
                  : Icons.call_received_rounded,
            ),
          ),
          Expanded(
            child: Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    "${currentUser.firstName}   ${currentUser.id}",
                  ),
                  if (connected)
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color.fromARGB(255, 133, 246, 199)),
                    ).marginSymmetric(horizontal: 2),
                ],
              ),
            ),
          ),
        ],
      );
    }
    return Text(bind.mainGetAppNameSync());
  }
}

class WebHomePage extends StatelessWidget {
  final connectionPage =
      ConnectionPage(appBarActions: <Widget>[const WebSettingsPage()]);

  @override
  Widget build(BuildContext context) {
    stateGlobal.isInMainPage = true;
    handleUnilink(context);
    return Scaffold(
      // backgroundColor: MyTheme.grayBg,
      appBar: AppBar(
        centerTitle: true,
        title: Text("${bind.mainGetAppNameSync()} (Preview)"),
        actions: connectionPage.appBarActions,
      ),
      body: connectionPage,
    );
  }

  handleUnilink(BuildContext context) {
    if (webInitialLink.isEmpty) {
      return;
    }
    final link = webInitialLink;
    webInitialLink = '';
    final splitter = ["/#/", "/#", "#/", "#"];
    var fakelink = '';
    for (var s in splitter) {
      if (link.contains(s)) {
        var list = link.split(s);
        if (list.length < 2 || list[1].isEmpty) {
          return;
        }
        list.removeAt(0);
        fakelink = "rustdesk://${list.join(s)}";
        break;
      }
    }
    if (fakelink.isEmpty) {
      return;
    }
    final uri = Uri.tryParse(fakelink);
    if (uri == null) {
      return;
    }
    final args = urlLinkToCmdArgs(uri);
    if (args == null || args.isEmpty) {
      return;
    }
    bool isFileTransfer = false;
    bool isViewCamera = false;
    bool isTerminal = false;
    String? id;
    String? password;
    var loginMethod = '';
    for (int i = 0; i < args.length; i++) {
      switch (args[i]) {
        case '--connect':
        case '--play':
          id = args[i + 1];
          i++;
          break;
        case '--file-transfer':
          isFileTransfer = true;
          id = args[i + 1];
          i++;
          break;
        case '--view-camera':
          isViewCamera = true;
          id = args[i + 1];
          i++;
          break;
        case '--terminal':
          isTerminal = true;
          id = args[i + 1];
          i++;
          break;
        case '--terminal-admin':
          setEnvTerminalAdmin();
          isTerminal = true;
          id = args[i + 1];
          i++;
          break;
        case '--password':
          password = args[i + 1];
          i++;
          break;
        case '--request-approval':
          loginMethod = 'request-approval';
          break;
        default:
          break;
      }
    }
    if (id != null) {
      connect(context, id, 
        isFileTransfer: isFileTransfer, 
        isViewCamera: isViewCamera, 
        isTerminal: isTerminal,
        loginMethod: loginMethod,
        password: password);
    }
  }
}
