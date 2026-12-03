import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import '../../models/platform_model.dart';
import '../models/gemini_models.dart';
import '../models/subagent_provider_config.dart';
import '../services/gemini_live_service.dart';
import '../services/subagent_provider_service.dart';
import 'gemini_desktop_page.dart';
import 'gemini_mesh_avatar.dart';
import 'subagent_provider_panel.dart';

class GeminiLiveLaunchButton extends StatelessWidget {
  final bool compactOrb;
  const GeminiLiveLaunchButton({Key? key, this.compactOrb = false})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    void openStudio() {
      final isDesktopOs =
          Platform.isWindows || Platform.isMacOS || Platform.isLinux;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => isDesktopOs
              ? const GeminiDesktopStudioPage()
              : const GeminiLiveStudioPage(),
        ),
      );
    }

    if (compactOrb) {
      // Single-color 3D shaded glass orb button for mobile RemotePage
      return GestureDetector(
        onTap: openStudio,
        child: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const RadialGradient(
              center: Alignment(-0.35, -0.38),
              radius: 0.85,
              colors: [
                Color(0xFFFFFFFF),
                Color(0xFFD4D4D8),
                Color(0xFF52525B),
                Color(0xFF18181B),
              ],
              stops: [0.0, 0.25, 0.72, 1.0],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.35),
              width: 1.0,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
              BoxShadow(
                color: Colors.white.withValues(alpha: 0.18),
                blurRadius: 10,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                top: 6,
                left: 9,
                child: Container(
                  width: 12,
                  height: 6,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    color: Colors.white.withValues(alpha: 0.55),
                  ),
                ),
              ),
              Icon(
                Icons.auto_awesome_rounded,
                size: 16,
                color: Colors.white.withValues(alpha: 0.92),
              ),
            ],
          ),
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: openStudio,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF18181B) : const Color(0xFFF4F4F5),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? const Color(0x2EFFFFFF) : const Color(0xFFD4D4D8),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_rounded,
                size: 14,
                color: isDark ? Colors.white : const Color(0xFF18181B)),
            const SizedBox(width: 5),
            Text(
              'Gemini Live',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: isDark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class GeminiLiveStudioPage extends StatefulWidget {
  const GeminiLiveStudioPage({Key? key}) : super(key: key);

  @override
  State<GeminiLiveStudioPage> createState() => _GeminiLiveStudioPageState();
}

class _GeminiLiveStudioPageState extends State<GeminiLiveStudioPage> {
  final _svc = GeminiLiveService.instance;
  final _inputCtrl = TextEditingController();
  final _inputFocus = FocusNode();
  final _inputFieldKey = GlobalKey();
  final _scrollCtrl = ScrollController();

  bool _mobileSidebarOpen = false;
  bool _desktopSidebarCollapsed = false;
  bool _avatarFullscreen = false;
  bool _userCardExpanded = false;
  bool _settingsOpen = false;
  String _settingsSubPage = 'root';
  bool _composerExpanded = false;
  bool _hasInputText = false;

  @override
  void initState() {
    super.initState();
    _svc.init();
    _inputCtrl.addListener(() {
      final raw = _inputCtrl.text;
      final hasText = raw.trim().isNotEmpty;
      final wantsExpand = raw.contains('\n') || raw.length > 36;
      if (mounted && (_hasInputText != hasText || _composerExpanded != wantsExpand)) {
        setState(() {
          _hasInputText = hasText;
          _composerExpanded = wantsExpand;
        });
      }
    });
    if (Platform.isAndroid) {
      platformFFI.invokeMethod('enable_soft_keyboard', true);
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid && _svc.activeRemoteSessionId != null) {
      platformFFI.invokeMethod('enable_soft_keyboard', false);
    }
    _inputFocus.dispose();
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _sendPrompt() {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    _inputCtrl.clear();
    _svc.sendMessage(text);
    Future.delayed(const Duration(milliseconds: 120), () {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showModelDropdown(BuildContext context, bool isDark) {
    final panelBg = isDark ? const Color(0xFF09090B) : Colors.white;
    final border = isDark ? const Color(0x1AFFFFFF) : const Color(0xFFE4E4E7);
    final textPrimary =
        isDark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B);
    final textMuted =
        isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

    showDialog(
      context: context,
      barrierColor: Colors.black45,
      builder: (ctx) => Align(
        alignment: Alignment.topCenter,
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 340,
            margin: const EdgeInsets.only(top: 58, left: 16, right: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: panelBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.62 : 0.16),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF18181B)
                            : const Color(0xFFF4F4F5),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Icon(Icons.auto_awesome_rounded,
                          size: 14, color: textPrimary),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Gemini Live Models',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: textPrimary,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF18181B)
                            : const Color(0xFFF4F4F5),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'Google Gemini',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'âš¡ REALTIME LIVE (VOICE & MULTIMODAL)',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: textMuted,
                  ),
                ),
                const SizedBox(height: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.pop(ctx),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF18181B)
                          : const Color(0xFFFAFAFA),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? const Color(0x2EFFFFFF)
                            : const Color(0xFFD4D4D8),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF18181B),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(Icons.mic_rounded,
                              size: 18,
                              color: isDark
                                  ? const Color(0xFF09090B)
                                  : Colors.white),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    'Gemini 3.8 Live',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: textPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? Colors.white
                                          : const Color(0xFF18181B),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      'OFFICIAL 3.8',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w700,
                                        color: isDark
                                            ? const Color(0xFF09090B)
                                            : Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Sub-second speech-to-speech, real-time live voice & PC tools',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10.5,
                                  color: textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.check_rounded, size: 16, color: textPrimary),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showApiKeyDialog(BuildContext context, bool isDark) {
    final ctrl = TextEditingController(text: _svc.apiKey.value);
    final textPrimary =
        isDark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? const Color(0xFF09090B) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: isDark ? const Color(0x1AFFFFFF) : const Color(0xFFE4E4E7),
          ),
        ),
        title: Text(
          'Gemini API Key',
          style: GoogleFonts.plusJakartaSans(
            fontWeight: FontWeight.w700,
            color: textPrimary,
          ),
        ),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          style: GoogleFonts.jetBrainsMono(fontSize: 13, color: textPrimary),
          decoration: InputDecoration(
            hintText: 'AIzaSy...',
            hintStyle: TextStyle(
              color: isDark ? Colors.white38 : Colors.black38,
            ),
            filled: true,
            fillColor:
                isDark ? const Color(0xFF18181B) : const Color(0xFFFAFAFA),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(
                color:
                    isDark ? const Color(0x1AFFFFFF) : const Color(0xFFE4E4E7),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Cancel',
                style: TextStyle(
                    color: isDark
                        ? const Color(0xFFA1A1AA)
                        : const Color(0xFF52525B))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: isDark ? Colors.white : const Color(0xFF18181B),
              foregroundColor: isDark ? const Color(0xFF09090B) : Colors.white,
            ),
            onPressed: () async {
              await _svc.saveApiKey(ctrl.text);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Save Key'),
          ),
        ],
      ),
    );
  }

  void _showPersonaPicker(BuildContext context, bool isDark) {
    final textPrimary =
        isDark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B);
    final textMuted =
        isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF09090B) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          border: Border.all(
            color: isDark ? const Color(0x1AFFFFFF) : const Color(0xFFE4E4E7),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.black12,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, size: 18, color: textPrimary),
                const SizedBox(width: 8),
                Text(
                  'AI Persona Picker',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: textPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  '6 Personas',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 10.5,
                    color: textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: kGeminiPersonas.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final persona = kGeminiPersonas[i];
                final active = _svc.selectedPersonaId.value == persona.id;
                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    await _svc.setPersona(persona.id);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: active
                          ? (isDark ? Colors.white : const Color(0xFF18181B))
                          : (isDark
                              ? const Color(0xFF18181B)
                              : const Color(0xFFFAFAFA)),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: active
                            ? (isDark ? Colors.white : const Color(0xFF18181B))
                            : (isDark
                                ? const Color(0x1AFFFFFF)
                                : const Color(0xFFE4E4E7)),
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(persona.emoji,
                            style: const TextStyle(fontSize: 20)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    persona.name,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: active
                                          ? (isDark
                                              ? const Color(0xFF09090B)
                                              : Colors.white)
                                          : textPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Â· ${persona.defaultVoice}',
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 10,
                                      color: active
                                          ? (isDark
                                              ? const Color(0xFF52525B)
                                              : const Color(0xFFD4D4D8))
                                          : textMuted,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                persona.tag,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  color: active
                                      ? (isDark
                                          ? const Color(0xFF52525B)
                                          : const Color(0xFFD4D4D8))
                                      : textMuted,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        if (active)
                          Icon(Icons.check_circle_rounded,
                              size: 16,
                              color: isDark
                                  ? const Color(0xFF09090B)
                                  : Colors.white),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final isWideDesktop = width >= 860;

    return Obx(() {
      final isDark = _svc.isDarkTheme.value;
      final bg = isDark ? const Color(0xFF000000) : const Color(0xFFFAFAFA);
      final border =
          isDark ? const Color(0x1AFFFFFF) : const Color(0xFFE4E4E7);
      final textPrimary =
          isDark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B);
      final textMuted =
          isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);

      final mainViewport = Stack(
        children: [
          Column(
            children: [
              // Floating Top Bar (Top-Left Sidebar, Top-Right Settings Tune)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: Row(
                  children: [
                    _circleBarBtn(
                      isDark: isDark,
                      customChild: SizedBox(
                        width: 17,
                        height: 11,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 17,
                              height: 2.2,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF18181B),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            Container(
                              width: 10.5,
                              height: 2.2,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF18181B),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ],
                        ),
                      ),
                      tooltip: 'Sidebar',
                      onTap: () {
                        if (isWideDesktop) {
                          setState(() => _desktopSidebarCollapsed =
                              !_desktopSidebarCollapsed);
                        } else {
                          setState(() =>
                              _mobileSidebarOpen = !_mobileSidebarOpen);
                        }
                      },
                    ),
                    const Spacer(),
                    _circleBarBtn(
                      isDark: isDark,
                      icon: Icons.tune_rounded,
                      tooltip: 'Settings',
                      onTap: () => setState(() {
                        _settingsSubPage = 'root';
                        _settingsOpen = true;
                      }),
                    ),
                  ],
                ),
              ),
              // Middle Area: Full-Screen Centered Big Avatar OR Composer / Transcript + Compact Avatar
              if (_avatarFullscreen)
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, box) {
                      final bigSide = math.min(
                        box.maxWidth * 0.96,
                        box.maxHeight * 0.94,
                      );
                      return Stack(
                        alignment: Alignment.center,
                        children: [
                          Center(
                            child: SizedBox(
                              width: bigSide,
                              height: bigSide,
                              child: GeminiMeshAvatar(
                                onTap: () =>
                                    setState(() => _avatarFullscreen = false),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 8,
                            right: 16,
                            child: GestureDetector(
                              onTap: () =>
                                  setState(() => _avatarFullscreen = false),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color:
                                          Colors.white.withValues(alpha: 0.16)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.close_fullscreen_rounded,
                                        size: 14, color: Colors.white70),
                                    SizedBox(width: 5),
                                    Text(
                                      'Minimize',
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                )
              else if (_composerExpanded)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () {
                      FocusScope.of(context).unfocus();
                      setState(() => _composerExpanded = false);
                    },
                    child: Center(
                      child: SizedBox(
                        width: 220,
                        height: 220,
                        child: GeminiMeshAvatar(
                          onTap: () => setState(() {
                            _composerExpanded = false;
                            _avatarFullscreen = true;
                          }),
                        ),
                      ),
                    ),
                  ),
                )
              else ...[
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => FocusScope.of(context).unfocus(),
                    child: _buildMinimalTranscript(
                      isDark,
                      textPrimary,
                      textMuted,
                    ),
                  ),
                ),
                // Bottom-Center Live Mesh Avatar (bigger & slightly elevated above footer)
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 22),
                  child: SizedBox(
                    width: math.min(
                        MediaQuery.of(context).size.width * 0.90, 350.0),
                    height: math.min(
                        MediaQuery.of(context).size.width * 0.90, 350.0),
                    child: GeminiMeshAvatar(
                      onTap: () => setState(() => _avatarFullscreen = true),
                    ),
                  ),
                ),
              ],
              // Bottom Studio Footer Bar (+ Ask Gemini, Mic, Close X)
              _buildReferenceFooter(context, isDark, textPrimary, textMuted),
            ],
          ),
          if (_settingsOpen)
            _buildSettingsOverlay(context, isDark, textPrimary, textMuted),
        ],
      );

      return Scaffold(
        backgroundColor: bg,
        body: SafeArea(
          child: isWideDesktop
              ? Row(
                  children: [
                    _buildSidebarDrawer(
                      context,
                      isDark,
                      border,
                      textPrimary,
                      textMuted,
                      isDesktop: true,
                    ),
                    Expanded(child: mainViewport),
                  ],
                )
              : Stack(
                  children: [
                    mainViewport,
                    if (_mobileSidebarOpen)
                      Positioned.fill(
                        child: GestureDetector(
                          onTap: () =>
                              setState(() => _mobileSidebarOpen = false),
                          child: Container(
                            color: Colors.black.withValues(alpha: 0.6),
                          ),
                        ),
                      ),
                    AnimatedPositioned(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      top: 0,
                      bottom: 0,
                      left: _mobileSidebarOpen ? 0 : -280,
                      width: 272,
                      child: _buildSidebarDrawer(
                        context,
                        isDark,
                        border,
                        textPrimary,
                        textMuted,
                        isDesktop: false,
                      ),
                    ),
                  ],
                ),
        ),
      );
    });
  }

  LiquidGlassSettings _glassSettings(bool isDark, {Color? tint}) {
    final base = isDark
        ? LiquidGlassSettings.ios27Dark
        : LiquidGlassSettings.ios27Light;
    return base.copyWith(
      glassColor:
          tint ?? (isDark ? const Color(0x32D4D4D8) : const Color(0x55FFFFFF)),
      thickness: 34,
      blur: 26,
      frost: 18,
      frostOpacity: 0.90,
      refractiveIndex: 1.26,
    );
  }

  Widget _circleBarBtn({
    required bool isDark,
    IconData? icon,
    Widget? customChild,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: AdaptiveGlass(
            shape: const LiquidOval(),
            quality: GlassQuality.standard,
            useOwnLayer: true,
            settings: _glassSettings(isDark),
            child: Center(
              child: customChild ??
                  Icon(
                    icon,
                    size: 20,
                    color: isDark ? Colors.white : const Color(0xFF18181B),
                  ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMinimalTranscript(
      bool isDark, Color textPrimary, Color textMuted) {
    final turns = _svc.turns;
    if (turns.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _svc.isConnecting.value
                    ? 'Connecting ${_svc.activeModelName}...'
                    : (_svc.isConnected.value
                        ? 'Listening · ${_svc.selectedVoice.value}'
                        : 'Tap the Avatar to talk'),
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: textMuted,
                ),
              ),
              if (_svc.apiKey.value.isEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Set your Gemini API Key in Sidebar → User',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: const Color(0xFFF59E0B),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      controller: _scrollCtrl,
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
      itemCount: turns.length,
      itemBuilder: (_, i) {
        final t = turns[i];
        final isUser = t.role == 'user';
        if (isUser) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 320),
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF11225A)
                      : const Color(0xFF1D4ED8),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: SelectableText(
                  t.text,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 15,
                    height: 1.4,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: SelectableText(
            t.text,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 15.5,
              height: 1.5,
              color: textPrimary,
            ),
          ),
        );
      },
    );
  }

  Widget _buildInputTextField(Color textPrimary, Color textMuted) {
    return TextField(
      key: _inputFieldKey,
      controller: _inputCtrl,
      focusNode: _inputFocus,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      minLines: _composerExpanded ? 2 : 1,
      maxLines: 5,
      onTap: () {
        if (Platform.isAndroid) {
          platformFFI.invokeMethod('enable_soft_keyboard', true);
        }
      },
      style: GoogleFonts.plusJakartaSans(
        fontSize: _composerExpanded ? 15.5 : 15,
        color: textPrimary,
      ),
      decoration: InputDecoration(
        hintText: 'Ask Gemini',
        hintStyle: GoogleFonts.plusJakartaSans(
          fontSize: _composerExpanded ? 15.5 : 15,
          color: textMuted,
        ),
        filled: false,
        fillColor: Colors.transparent,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        isDense: true,
      ),
    );
  }

  Widget _buildReferenceFooter(
      BuildContext context, bool isDark, Color textPrimary, Color textMuted) {
    final micOn = _svc.isMicActive.value;
    final boxBg = isDark ? const Color(0xFF1E1E22) : const Color(0xFFEEEEEE);
    final boxBorder =
        isDark ? const Color(0x1FFFFFFF) : const Color(0xFFD4D4D8);

    if (_composerExpanded) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
          decoration: BoxDecoration(
            color: boxBg,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: boxBorder),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildInputTextField(textPrimary, textMuted),
              const SizedBox(height: 10),
              Row(
                children: [
                  IconButton(
                    constraints: const BoxConstraints(),
                    padding: const EdgeInsets.all(6),
                    onPressed: () => _showQuickActionsSheet(context, isDark),
                    icon: Icon(Icons.add_rounded, size: 24, color: textPrimary),
                    tooltip: 'Logs & Actions',
                  ),
                  const Spacer(),
                  InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: _sendPrompt,
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _hasInputText
                            ? const Color(0xFF2563EB)
                            : (isDark
                                ? Colors.white.withValues(alpha: 0.16)
                                : Colors.black.withValues(alpha: 0.12)),
                      ),
                      child: Icon(
                        Icons.arrow_upward_rounded,
                        size: 20,
                        color: _hasInputText ? Colors.white : textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: 50,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: boxBg,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: boxBorder),
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => _showQuickActionsSheet(context, isDark),
                    icon: Icon(Icons.add_rounded, size: 22, color: textPrimary),
                    tooltip: 'Logs & Actions',
                  ),
                  Expanded(
                    child: _buildInputTextField(textPrimary, textMuted),
                  ),
                  IconButton(
                    onPressed: _sendPrompt,
                    icon: Icon(
                      Icons.arrow_upward_rounded,
                      size: 19,
                      color:
                          _hasInputText ? const Color(0xFF3B82F6) : textMuted,
                    ),
                    tooltip: 'Send',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(25),
            onTap: _svc.toggleMic,
            child: micOn
                ? Container(
                    width: 50,
                    height: 50,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xFFEF4444),
                    ),
                    child: const Icon(
                      Icons.mic_rounded,
                      size: 21,
                      color: Colors.white,
                    ),
                  )
                : SizedBox(
                    width: 50,
                    height: 50,
                    child: AdaptiveGlass(
                      shape: const LiquidOval(),
                      quality: GlassQuality.standard,
                      useOwnLayer: true,
                      settings: _glassSettings(isDark),
                      child: Center(
                        child: Icon(
                          Icons.mic_off_rounded,
                          size: 21,
                          color: textPrimary,
                        ),
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(25),
            onTap: () => Navigator.of(context).pop(),
            child: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isDark ? Colors.white : const Color(0xFF18181B),
              ),
              child: Icon(
                Icons.close_rounded,
                size: 22,
                color: isDark ? Colors.black : Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsOverlay(
      BuildContext context, bool isDark, Color textPrimary, Color textMuted) {
    final sheetBg = isDark ? const Color(0xFF28282B) : Colors.white;
    final cardBg = isDark ? const Color(0xFF28282B) : const Color(0xFFFAFAFA);
    final borderColor =
        isDark ? const Color(0x38FFFFFF) : const Color(0xFFD4D4D8);
    final divColor =
        isDark ? const Color(0x2EFFFFFF) : const Color(0xFFE4E4E7);

    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => _settingsOpen = false),
        child: Container(
          color: Colors.black.withValues(alpha: 0.90),
          child: Column(
            children: [
              const Spacer(),
              // Background Live Mesh Avatar
              Opacity(
                opacity: 0.72,
                child: SizedBox(
                  width: _settingsSubPage == 'root' ? 215 : 155,
                  height: _settingsSubPage == 'root' ? 215 : 155,
                  child: GeminiMeshAvatar(
                    onTap: () => setState(() => _settingsOpen = false),
                  ),
                ),
              ),
              const Spacer(),
              // Bottom Settings Sheet (matching Image 1 & 2)
              GestureDetector(
                onTap: () {},
                child: Container(
                  width: double.infinity,
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.68,
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 22),
                  decoration: BoxDecoration(
                    color: sheetBg,
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(32)),
                  ),
                  child: _settingsSubPage == 'voice'
                      ? _buildVoiceSubSheet(cardBg, borderColor, divColor,
                          textPrimary, textMuted, isDark)
                      : _settingsSubPage == 'emotion'
                          ? _buildEmotionSubSheet(cardBg, borderColor, divColor,
                              textPrimary, textMuted, isDark)
                          : _settingsSubPage == 'language'
                              ? _buildLanguageSubSheet(cardBg, borderColor,
                                  divColor, textPrimary, textMuted, isDark)
                              : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 40,
                              height: 4,
                              margin: const EdgeInsets.only(bottom: 16),
                              decoration: BoxDecoration(
                                color: isDark ? Colors.white30 : Colors.black12,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            Text(
                              'Settings',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: textPrimary,
                              ),
                            ),
                            const SizedBox(height: 18),
                            Container(
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(24),
                                border:
                                    Border.all(color: borderColor, width: 1.0),
                              ),
                              child: Column(
                                children: [
                                  _settingsRow(
                                    icon: Icons.graphic_eq_rounded,
                                    label: 'Voice',
                                    value: _svc.selectedVoice.value,
                                    chevronRight: true,
                                    textPrimary: textPrimary,
                                    textMuted: textMuted,
                                    onTap: () => setState(
                                        () => _settingsSubPage = 'voice'),
                                  ),
                                  Container(height: 1, color: divColor),
                                  _settingsRow(
                                    icon: Icons.auto_awesome_rounded,
                                    label: 'Model',
                                    value: _svc.activeModelName,
                                    textPrimary: textPrimary,
                                    textMuted: textMuted,
                                    onTap: () =>
                                        _showModelDropdown(context, isDark),
                                  ),
                                  Container(height: 1, color: divColor),
                                  _settingsRow(
                                    icon: Icons.mood_rounded,
                                    label: 'Emotion',
                                    value: _svc.activeEmotion.shortTag,
                                    chevronRight: true,
                                    textPrimary: textPrimary,
                                    textMuted: textMuted,
                                    onTap: () => setState(
                                        () => _settingsSubPage = 'emotion'),
                                  ),
                                  Container(height: 1, color: divColor),
                                  _settingsRow(
                                    icon: Icons.translate_rounded,
                                    label: 'Language',
                                    value: _svc.activeLanguage.shortLabel,
                                    chevronRight: true,
                                    textPrimary: textPrimary,
                                    textMuted: textMuted,
                                    onTap: () => setState(
                                        () => _settingsSubPage = 'language'),
                                  ),
                                  Container(height: 1, color: divColor),
                                  _settingsRow(
                                    icon: Icons.bolt_rounded,
                                    label: 'Thinking',
                                    value: _svc.deepThinking.value
                                        ? 'Extended'
                                        : 'Standard',
                                    textPrimary: textPrimary,
                                    textMuted: textMuted,
                                    onTap: _svc.toggleDeepThinking,
                                  ),
                                  Container(height: 1, color: divColor),
                                  _settingsRow(
                                    icon: Icons.visibility_rounded,
                                    label: 'Live Vision',
                                    value: _svc.liveScreenStream.value
                                        ? '1 FPS On'
                                        : 'Off',
                                    textPrimary: textPrimary,
                                    textMuted: textMuted,
                                    onTap: _svc.toggleLiveScreenStream,
                                  ),
                                  Container(height: 1, color: divColor),
                                  _settingsRow(
                                    icon: isDark
                                        ? Icons.dark_mode_rounded
                                        : Icons.light_mode_rounded,
                                    label: 'Theme',
                                    value: isDark ? 'Dark' : 'Light',
                                    textPrimary: textPrimary,
                                    textMuted: textMuted,
                                    onTap: _svc.toggleTheme,
                                  ),
                                ],
                              ),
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

  Widget _buildVoiceSubSheet(
    Color cardBg,
    Color borderColor,
    Color divColor,
    Color textPrimary,
    Color textMuted,
    bool isDark,
  ) {
    final categories = <String>[];
    for (final v in kGeminiLiveVoices) {
      if (!categories.contains(v.category)) categories.add(v.category);
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 40,
          height: 4,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: isDark ? Colors.white30 : Colors.black12,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Row(
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => setState(() => _settingsSubPage = 'root'),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: borderColor, width: 1.0),
                ),
                child: Icon(Icons.arrow_back_rounded,
                    size: 20, color: textPrimary),
              ),
            ),
            Expanded(
              child: Text(
                'Choose a voice',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 17.5,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 40),
          ],
        ),
        const SizedBox(height: 14),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: categories.length,
            itemBuilder: (_, idx) {
              final cat = categories[idx];
              final voices =
                  kGeminiLiveVoices.where((v) => v.category == cat).toList();
              final label = voices.isNotEmpty && voices.first.isNew
                  ? cat
                  : 'Old · $cat';
              return Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 14, bottom: 8),
                      child: Text(
                        label,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: textMuted,
                        ),
                      ),
                    ),
                    Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: cardBg,
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: borderColor, width: 1.0),
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < voices.length; i++) ...[
                            if (i > 0) Container(height: 1, color: divColor),
                            InkWell(
                              onTap: () => _svc.setVoice(voices[i].id),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 18, vertical: 16),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        voices[i].name,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w500,
                                          color: textPrimary,
                                        ),
                                      ),
                                    ),
                                    if (_svc.selectedVoice.value ==
                                        voices[i].id)
                                      Icon(Icons.check_rounded,
                                          size: 20, color: textPrimary),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildEmotionSubSheet(
    Color cardBg,
    Color borderColor,
    Color divColor,
    Color textPrimary,
    Color textMuted,
    bool isDark,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 40,
          height: 4,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: isDark ? Colors.white30 : Colors.black12,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Row(
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => setState(() => _settingsSubPage = 'root'),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: borderColor, width: 1.0),
                ),
                child: Icon(Icons.arrow_back_rounded,
                    size: 20, color: textPrimary),
              ),
            ),
            Expanded(
              child: Text(
                'Choose an emotion',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 17.5,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 40),
          ],
        ),
        const SizedBox(height: 14),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 14, bottom: 8),
                  child: Text(
                    'Vocal Acting · Switches Live Mid-Call',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: textMuted,
                    ),
                  ),
                ),
                Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: borderColor, width: 1.0),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < kGeminiEmotionModes.length; i++) ...[
                        if (i > 0) Container(height: 1, color: divColor),
                        InkWell(
                          onTap: () =>
                              _svc.setEmotion(kGeminiEmotionModes[i].id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 15),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        kGeminiEmotionModes[i].shortTag,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w500,
                                          color: textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        kGeminiEmotionModes[i].label,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
                                          color: textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (_svc.selectedEmotionId.value ==
                                    kGeminiEmotionModes[i].id)
                                  Icon(Icons.check_rounded,
                                      size: 20, color: textPrimary),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLanguageSubSheet(
    Color cardBg,
    Color borderColor,
    Color divColor,
    Color textPrimary,
    Color textMuted,
    bool isDark,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 40,
          height: 4,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: isDark ? Colors.white30 : Colors.black12,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Row(
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => setState(() => _settingsSubPage = 'root'),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: borderColor, width: 1.0),
                ),
                child: Icon(Icons.arrow_back_rounded,
                    size: 20, color: textPrimary),
              ),
            ),
            Expanded(
              child: Text(
                'Choose a language',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 17.5,
                  fontWeight: FontWeight.w700,
                  color: textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 40),
          ],
        ),
        const SizedBox(height: 14),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 14, bottom: 8),
                  child: Text(
                    'Spoken Language · Locks AI Replies',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: textMuted,
                    ),
                  ),
                ),
                Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: borderColor, width: 1.0),
                  ),
                  child: Column(
                    children: [
                      for (var i = 0; i < kGeminiLanguages.length; i++) ...[
                        if (i > 0) Container(height: 1, color: divColor),
                        InkWell(
                          onTap: () =>
                              _svc.setLanguage(kGeminiLanguages[i].id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 18, vertical: 15),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        kGeminiLanguages[i].label,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w500,
                                          color: textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        kGeminiLanguages[i].nativeName,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
                                          color: textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (_svc.selectedLanguageId.value ==
                                    kGeminiLanguages[i].id)
                                  Icon(Icons.check_rounded,
                                      size: 20, color: textPrimary),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _settingsRow({
    required IconData icon,
    required String label,
    required String value,
    required Color textPrimary,
    required Color textMuted,
    required VoidCallback onTap,
    bool chevronRight = false,
  }) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
        child: Row(
          children: [
            Icon(icon, size: 20, color: textPrimary),
            const SizedBox(width: 14),
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 15.5,
                fontWeight: FontWeight.w500,
                color: textPrimary,
              ),
            ),
            const Spacer(),
            Text(
              value,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14.5,
                color: textMuted,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              chevronRight
                  ? Icons.chevron_right_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 19,
              color: textMuted,
            ),
          ],
        ),
      ),
    );
  }

  void _showQuickActionsSheet(BuildContext context, bool isDark) {
    final textPrimary =
        isDark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B);
    final textMuted =
        isDark ? const Color(0xFFA1A1AA) : const Color(0xFF52525B);
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? const Color(0xFF18181B) : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Icons.delete_sweep_rounded, color: textPrimary),
              title: Text('Clear Transcript',
                  style: TextStyle(color: textPrimary)),
              onTap: () {
                _svc.clearTranscript();
                Navigator.pop(ctx);
              },
            ),
            ListTile(
              leading: Icon(Icons.copy_rounded, color: textPrimary),
              title:
                  Text('Copy Live Logs (${_svc.logs.length})', style: TextStyle(color: textPrimary)),
              subtitle: Text(
                _svc.logs.isEmpty ? 'No logs yet' : _svc.logs.last.message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: textMuted, fontSize: 12),
              ),
              onTap: () {
                final text = _svc.logs
                    .map((l) => '[${l.tag}] ${l.message}')
                    .join('\n');
                Clipboard.setData(ClipboardData(text: text));
                Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSidebarDrawer(
    BuildContext context,
    bool isDark,
    Color border,
    Color textPrimary,
    Color textMuted, {
    required bool isDesktop,
  }) {
    final collapsed = isDesktop && _desktopSidebarCollapsed;
    final drawerBg = isDark ? const Color(0xFF09090B) : Colors.white;
    final cardGroupBg =
        isDark ? const Color(0x8C18181B) : const Color(0xFFFAFAFA);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: collapsed ? 68 : 272,
      decoration: BoxDecoration(
        color: drawerBg,
        border: Border(right: BorderSide(color: border)),
      ),
      child: Column(
        children: [
          // Top HUD Card: Cyber Vortex Insignia + Kyura Pill + Close/Collapse
          Container(
            margin: const EdgeInsets.fromLTRB(10, 10, 10, 8),
            padding: EdgeInsets.symmetric(
                horizontal: collapsed ? 8 : 12, vertical: 10),
            decoration: BoxDecoration(
              color: cardGroupBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: border),
            ),
            child: collapsed
                ? Center(
                    child: InkWell(
                      onTap: () =>
                          setState(() => _desktopSidebarCollapsed = false),
                      child: Icon(Icons.cyclone_rounded,
                          size: 24, color: textPrimary),
                    ),
                  )
                : Row(
                    children: [
                      Icon(Icons.cyclone_rounded, size: 24, color: textPrimary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF18181B)
                                : const Color(0xFFF4F4F5),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: border),
                          ),
                          child: Text(
                            'Kyura',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          if (isDesktop) {
                            setState(() => _desktopSidebarCollapsed = true);
                          } else {
                            setState(() => _mobileSidebarOpen = false);
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            isDesktop
                                ? Icons.view_sidebar_outlined
                                : Icons.close_rounded,
                            size: 18,
                            color: textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),

          // Controls Section -> PC Monitor Row Card
          if (!collapsed)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Controls',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: textMuted,
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => Navigator.of(context).pop(),
              child: Container(
                padding: EdgeInsets.symmetric(
                    horizontal: collapsed ? 0 : 12, vertical: 10),
                decoration: BoxDecoration(
                  color: cardGroupBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border),
                ),
                child: collapsed
                    ? Center(
                        child: Icon(Icons.desktop_windows_rounded,
                            size: 20, color: textPrimary),
                      )
                    : Row(
                        children: [
                          Icon(Icons.desktop_windows_rounded,
                              size: 18, color: textPrimary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'PC Monitor',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: textPrimary,
                              ),
                            ),
                          ),
                          Icon(Icons.keyboard_double_arrow_right_rounded,
                              size: 16, color: textMuted),
                        ],
                      ),
              ),
            ),
          ),

          const Spacer(),

          // Bottom User Accordion Card (Expands Upwards -> Quick Settings & Tools)
          if (!collapsed)
            Container(
              margin: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: cardGroupBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_userCardExpanded)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: Color(0xFF34D399),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Quick Settings & Tools',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: textPrimary,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF18181B)
                                      : const Color(0xFFE4E4E7),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  'Kyura',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                    color: textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          _drawerActionRow(
                            icon: Icons.key_rounded,
                            iconBg: const Color(0xFFF59E0B),
                            title: 'Gemini API Key',
                            subtitle: 'API Key & connection settings',
                            textPrimary: textPrimary,
                            textMuted: textMuted,
                            onTap: () {
                              setState(() => _userCardExpanded = false);
                              _showApiKeyDialog(context, isDark);
                            },
                          ),
                          const SizedBox(height: 4),
                          Obx(() {
                            final subCfg =
                                SubagentProviderService.instance.config.value;
                            return _drawerActionRow(
                              icon: Icons.hub_rounded,
                              iconBg: subCfg.isConfigured
                                  ? const Color(0xFF10B981)
                                  : const Color(0xFF6366F1),
                              title: 'Add Sub-Agent',
                              subtitle: subCfg.isConfigured
                                  ? '${SubagentProviderPreset.byId(subCfg.presetId).label} · ${subCfg.model}'
                                  : 'Third-party provider (OpenRouter / Groq)',
                              textPrimary: textPrimary,
                              textMuted: textMuted,
                              onTap: () {
                                setState(() => _userCardExpanded = false);
                                showSubagentProviderPanel(context, isDark);
                              },
                            );
                          }),
                          const SizedBox(height: 4),
                          _drawerActionRow(
                            icon: Icons.auto_awesome_rounded,
                            iconBg: const Color(0xFFA855F7),
                            title: 'AI Persona',
                            subtitle:
                                '${_svc.activePersona.emoji} ${_svc.activePersona.name}',
                            textPrimary: textPrimary,
                            textMuted: textMuted,
                            onTap: () {
                              setState(() => _userCardExpanded = false);
                              _showPersonaPicker(context, isDark);
                            },
                          ),
                          Divider(height: 12, color: border),
                          _drawerActionRow(
                            icon: Icons.delete_outline_rounded,
                            iconBg: const Color(0xFFF43F5E),
                            title: 'Clear Chat',
                            subtitle: 'Reset active message history',
                            textPrimary: const Color(0xFFF87171),
                            textMuted: textMuted,
                            onTap: () {
                              _svc.clearTranscript();
                              setState(() => _userCardExpanded = false);
                            },
                          ),
                          Divider(height: 10, color: border),
                        ],
                      ),
                    ),
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () =>
                        setState(() => _userCardExpanded = !_userCardExpanded),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 10),
                      child: Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF18181B),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              'PC',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: isDark
                                    ? const Color(0xFF09090B)
                                    : Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'User',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: textPrimary,
                                  ),
                                ),
                                Text(
                                  'Free',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10.5,
                                    color: textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            _userCardExpanded
                                ? Icons.keyboard_arrow_down_rounded
                                : Icons.keyboard_arrow_up_rounded,
                            size: 18,
                            color: textMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: InkWell(
                onTap: () => setState(() {
                  _desktopSidebarCollapsed = false;
                  _userCardExpanded = true;
                }),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white : const Color(0xFF18181B),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'PC',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: isDark ? const Color(0xFF09090B) : Colors.white,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _drawerActionRow({
    required IconData icon,
    required Color iconBg,
    required String title,
    required String subtitle,
    required Color textPrimary,
    required Color textMuted,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: iconBg.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 15, color: iconBg),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 10,
                      color: textMuted,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 16, color: textMuted),
          ],
        ),
      ),
    );
  }
}
