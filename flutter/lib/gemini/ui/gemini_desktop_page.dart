import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/gemini_models.dart';
import '../services/gemini_live_service.dart';
import 'gemini_mesh_avatar.dart';
import 'subagent_provider_panel.dart';

/// Futuristic J.A.R.V.I.S. / Stark HUD Desktop Studio interface for Gemini Live.
class GeminiDesktopStudioPage extends StatefulWidget {
  const GeminiDesktopStudioPage({Key? key}) : super(key: key);

  @override
  State<GeminiDesktopStudioPage> createState() =>
      _GeminiDesktopStudioPageState();
}

class _GeminiDesktopStudioPageState extends State<GeminiDesktopStudioPage>
    with SingleTickerProviderStateMixin {
  static const _bgDeep = Color(0xFF030910);
  static const _panelBg = Color(0xFF06121C);
  static const _panelInner = Color(0xFF091B28);
  static const _cyan = Color(0xFF22D3EE);
  static const _cyanBright = Color(0xFF67E8F9);
  static const _cyanBorder = Color(0xFF134459);
  static const _textPrimary = Color(0xFFE0F7FA);
  static const _textMuted = Color(0xFF5E8EA3);
  static const _emerald = Color(0xFF10B981);
  static const _amber = Color(0xFFF59E0B);
  static const _red = Color(0xFFEF4444);

  final _svc = GeminiLiveService.instance;
  final _inputCtrl = TextEditingController();
  final _transcriptCtrl = ScrollController();
  final _logCtrl = ScrollController();

  late final AnimationController _hudAnim;
  Timer? _clockTimer;
  String _localTime = _formatNow();

  static String _formatNow() {
    final now = DateTime.now();
    String p2(int n) => n.toString().padLeft(2, '0');
    return '${p2(now.hour)}:${p2(now.minute)}:${p2(now.second)}';
  }

  @override
  void initState() {
    super.initState();
    _svc.init();
    _hudAnim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _localTime = _formatNow());
      }
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _hudAnim.dispose();
    _inputCtrl.dispose();
    _transcriptCtrl.dispose();
    _logCtrl.dispose();
    super.dispose();
  }

  void _sendPrompt() {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty) return;
    _inputCtrl.clear();
    _svc.sendMessage(text);
    Future.delayed(const Duration(milliseconds: 120), () {
      if (_transcriptCtrl.hasClients) {
        _transcriptCtrl.animateTo(
          _transcriptCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showApiKeyDialog(BuildContext context) {
    final ctrl = TextEditingController(text: _svc.apiKey.value);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _panelBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: _cyanBorder),
        ),
        title: Text(
          'GEMINI API KEY',
          style: GoogleFonts.jetBrainsMono(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: _cyanBright,
            letterSpacing: 1.2,
          ),
        ),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          style: GoogleFonts.jetBrainsMono(
            fontSize: 13,
            color: _textPrimary,
          ),
          decoration: InputDecoration(
            hintText: 'AIzaSy...',
            hintStyle: GoogleFonts.jetBrainsMono(color: _textMuted),
            filled: true,
            fillColor: _panelInner,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: _cyanBorder),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: _cyanBorder),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('CANCEL',
                style: GoogleFonts.jetBrainsMono(color: _textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _cyan,
              foregroundColor: _bgDeep,
            ),
            onPressed: () {
              _svc.saveApiKey(ctrl.text);
              Navigator.pop(ctx);
            },
            child: Text('SAVE',
                style: GoogleFonts.jetBrainsMono(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  void _showPickerDialog({
    required BuildContext context,
    required String title,
    required List<(String id, String title, String subtitle)> items,
    required String activeId,
    required ValueChanged<String> onSelect,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: _panelBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: _cyanBorder),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 12, 12),
                child: Row(
                  children: [
                    Text(
                      title.toUpperCase(),
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                        color: _cyanBright,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded,
                          size: 18, color: _textMuted),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: _cyanBorder),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final item = items[i];
                    final selected = item.$1 == activeId;
                    return InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        onSelect(item.$1);
                        Navigator.pop(ctx);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: selected
                              ? _cyan.withValues(alpha: 0.16)
                              : _panelInner,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: selected ? _cyan : _cyanBorder,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.$2,
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color:
                                          selected ? _cyanBright : _textPrimary,
                                    ),
                                  ),
                                  if (item.$3.isNotEmpty)
                                    Text(
                                      item.$3,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11.5,
                                        color: _textMuted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            if (selected)
                              const Icon(Icons.check_circle_rounded,
                                  size: 16, color: _cyanBright),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showVoicePickerDialog(BuildContext context) {
    final activeId = _svc.selectedVoice.value;
    var filter = 'all';
    var query = '';
    final searchCtrl = TextEditingController();

    Widget buildVoiceTile(BuildContext ctx, GeminiVoiceModel v) {
      final selected = v.id == activeId;
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          _svc.setVoice(v.id);
          Navigator.pop(ctx);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? _cyan.withValues(alpha: 0.16) : _panelInner,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: selected ? _cyan : _cyanBorder),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            v.name,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: selected ? _cyanBright : _textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                            color: (v.isNew ? _cyan : _textMuted)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: (v.isNew ? _cyan : _textMuted)
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            v.isNew ? 'NEW' : 'OLD',
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              color: v.isNew ? _cyanBright : _textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '${v.category} · ${v.style}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: _textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                const Icon(Icons.check_circle_rounded,
                    size: 16, color: _cyanBright),
            ],
          ),
        ),
      );
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Widget buildTab(String key, String label) {
            final active = filter == key;
            return InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => setDialogState(() => filter = key),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: active ? _cyan.withValues(alpha: 0.18) : _panelInner,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: active ? _cyan : _cyanBorder),
                ),
                child: Text(
                  label,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: active ? _cyanBright : _textMuted,
                  ),
                ),
              ),
            );
          }

          final newAll = kGeminiLiveVoices.where((v) => v.isNew).toList();
          final oldAll = kGeminiLiveVoices.where((v) => !v.isNew).toList();
          final q = query.trim().toLowerCase();
          bool matches(GeminiVoiceModel v) {
            if (filter == 'new' && !v.isNew) return false;
            if (filter == 'old' && v.isNew) return false;
            if (q.isNotEmpty) {
              final hay =
                  '${v.name} ${v.id} ${v.category} ${v.style}'.toLowerCase();
              if (!hay.contains(q)) return false;
            }
            return true;
          }

          final filteredNew = newAll.where(matches).toList();
          final filteredOld = oldAll.where(matches).toList();
          final rows = <Object>[];
          if (filteredNew.isNotEmpty) {
            rows.add(('NEW // GEMINI 4', filteredNew.length, _cyanBright));
            rows.addAll(filteredNew);
          }
          if (filteredOld.isNotEmpty) {
            rows.add(('OLD // CLASSIC', filteredOld.length, _textMuted));
            rows.addAll(filteredOld);
          }

          return Dialog(
            backgroundColor: _panelBg,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: _cyanBorder),
            ),
            child: SizedBox(
              width: 440,
              height: 560,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
                    child: Row(
                      children: [
                        Text(
                          'CHOOSE VOICE',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                            color: _cyanBright,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded,
                              size: 18, color: _textMuted),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                    child: TextField(
                      controller: searchCtrl,
                      onChanged: (v) => setDialogState(() => query = v),
                      style: GoogleFonts.plusJakartaSans(
                          fontSize: 12.5, color: _textPrimary),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: 'Search voice or style...',
                        hintStyle: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5, color: _textMuted),
                        prefixIcon: const Icon(Icons.search_rounded,
                            size: 16, color: _textMuted),
                        filled: true,
                        fillColor: _panelInner,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: _cyanBorder),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: _cyan),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                    child: Row(
                      children: [
                        buildTab('all', 'ALL (${kGeminiLiveVoices.length})'),
                        const SizedBox(width: 6),
                        buildTab('new', 'NEW (${newAll.length})'),
                        const SizedBox(width: 6),
                        buildTab('old', 'OLD (${oldAll.length})'),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: _cyanBorder),
                  Expanded(
                    child: rows.isEmpty
                        ? Center(
                            child: Text(
                              'No matching voices found',
                              style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12.5, color: _textMuted),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.all(12),
                            itemCount: rows.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 6),
                            itemBuilder: (_, i) {
                              final row = rows[i];
                              if (row is (String, int, Color)) {
                                return Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(2, 6, 2, 2),
                                  child: Row(
                                    children: [
                                      Text(
                                        row.$1,
                                        style: GoogleFonts.jetBrainsMono(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 1.1,
                                          color: row.$3,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        '(${row.$2})',
                                        style: GoogleFonts.jetBrainsMono(
                                          fontSize: 10,
                                          color: _textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              }
                              return buildVoiceTile(
                                  ctx, row as GeminiVoiceModel);
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(searchCtrl.dispose);
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      return Scaffold(
        backgroundColor: _bgDeep,
        body: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.center,
              radius: 1.15,
              colors: [Color(0xFF071A27), _bgDeep],
            ),
          ),
          child: Column(
            children: [
              _buildTopBar(context),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final sideWidth =
                          (constraints.maxWidth * 0.25).clamp(260.0, 340.0);
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: sideWidth,
                            child: _buildLeftColumn(context),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: _buildCenterStage(context),
                          ),
                          const SizedBox(width: 14),
                          SizedBox(
                            width: sideWidth,
                            child: _buildRightColumn(context),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildTopBar(BuildContext context) {
    final connected = _svc.isConnected.value;
    final speaking = _svc.isAgentSpeaking.value;
    final micOn = _svc.isMicActive.value;
    final statusLabel = speaking
        ? 'SPEAKING'
        : (micOn ? 'LISTENING' : (connected ? 'OPTIMAL' : 'STANDBY'));
    final statusColor = speaking
        ? _cyanBright
        : (micOn ? _emerald : (connected ? _cyan : _amber));
    final apiOk = _svc.apiKey.value.trim().isNotEmpty;

    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: const BoxDecoration(
        color: _panelBg,
        border: Border(bottom: BorderSide(color: _cyanBorder)),
      ),
      child: Row(
        children: [
          // Glowing Core Mark + Brand Title
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _cyan.withValues(alpha: 0.12),
              border: Border.all(color: _cyan.withValues(alpha: 0.65), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: _cyan.withValues(alpha: 0.35),
                  blurRadius: 12,
                ),
              ],
            ),
            child: const Icon(Icons.blur_circular_rounded,
                size: 18, color: _cyanBright),
          ),
          const SizedBox(width: 12),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _svc.activePersona.name.toUpperCase(),
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2.0,
                  color: _textPrimary,
                ),
              ),
              Text(
                'KYURA OS // ${_svc.activeModelName.toUpperCase()}',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 9.5,
                  letterSpacing: 1.1,
                  color: _textMuted,
                ),
              ),
            ],
          ),
          const Spacer(),
          // System Status & Local Time
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SYSTEM STATUS',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 9.5,
                  letterSpacing: 1.0,
                  color: _textMuted,
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: statusColor,
                      boxShadow: [
                        BoxShadow(
                            color: statusColor.withValues(alpha: 0.7), blurRadius: 6),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    statusLabel,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(width: 24),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'LOCAL TIME',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 9.5,
                  letterSpacing: 1.0,
                  color: _textMuted,
                ),
              ),
              Text(
                _localTime,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: _textPrimary,
                ),
              ),
            ],
          ),
          const Spacer(),
          // Action Controls
          IconButton(
            onPressed: _svc.clearTranscript,
            icon: const Icon(Icons.delete_sweep_rounded,
                size: 18, color: _textMuted),
            tooltip: 'Clear Transcript',
          ),
          IconButton(
            onPressed: () => showSubagentProviderPanel(context, true),
            icon: const Icon(Icons.hub_rounded, size: 18, color: _textMuted),
            tooltip: 'Sub-Agent Provider',
          ),
          IconButton(
            onPressed: () => _showApiKeyDialog(context),
            icon: Icon(Icons.settings_rounded,
                size: 18, color: apiOk ? _cyan : _amber),
            tooltip: 'Gemini API Key',
          ),
          const SizedBox(width: 6),
          InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _showApiKeyDialog(context),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _panelInner,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: apiOk ? _cyanBorder : _amber),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    apiOk ? 'API READY' : 'SET KEY',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: apiOk ? _cyanBright : _amber,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    apiOk ? Icons.verified_user_rounded : Icons.key_rounded,
                    size: 14,
                    color: apiOk ? _cyanBright : _amber,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close_rounded,
                size: 20, color: _textPrimary),
            tooltip: 'Close Studio',
          ),
        ],
      ),
    );
  }

  IconData _personaIcon(String id) {
    switch (id) {
      case 'girlfriend':
        return Icons.favorite_rounded;
      case 'jarvis':
        return Icons.memory_rounded;
      default:
        return Icons.auto_awesome_rounded;
    }
  }

  Widget _buildLeftColumn(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: _HudCard(
        title: 'SYSTEM // PERSONAS',
        trailing: '${kGeminiPersonas.length} MODES',
        child: LayoutBuilder(
          builder: (context, constraints) {
            final itemW = (constraints.maxWidth - 8) / 2;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in kGeminiPersonas)
                  Builder(
                    builder: (_) {
                      final selected = _svc.selectedPersonaId.value == p.id;
                      final shortName =
                          p.id == 'default' ? 'DEFAULT' : p.name.toUpperCase();
                      return InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => _svc.setPersona(p.id),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: itemW,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 10),
                          decoration: BoxDecoration(
                            color: selected
                                ? _cyan.withValues(alpha: 0.04)
                                : _panelInner.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: selected
                                  ? _cyan.withValues(alpha: 0.65)
                                  : _cyanBorder.withValues(alpha: 0.85),
                              width: 1.0,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _personaIcon(p.id),
                                size: 18,
                                color: selected ? _cyanBright : _textMuted,
                              ),
                              const SizedBox(height: 5),
                              Text(
                                shortName,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 10,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color:
                                      selected ? _cyanBright : _textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildCenterStage(BuildContext context) {
    final micOn = _svc.isMicActive.value;
    final speaking = _svc.isAgentSpeaking.value;

    return Column(
      children: [
        Expanded(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 380,
                      maxHeight: 390,
                    ),
                    child: AnimatedBuilder(
                      animation: _hudAnim,
                      builder: (context, child) {
                        return CustomPaint(
                          painter: _HoloStagePainter(
                            progress: _hudAnim.value,
                            isMicActive: micOn,
                            isSpeaking: speaking,
                          ),
                          child: child,
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(26, 8, 26, 28),
                        child: GeminiMeshAvatar(
                          onTap: _svc.toggleMic,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                // Animated Audio Spectrum Bars
                AnimatedBuilder(
                  animation: _hudAnim,
                  builder: (context, _) {
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(13, (i) {
                        final phase = (_hudAnim.value * 2 * math.pi * 3) + i * 0.65;
                        final amp = speaking
                            ? (0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase)))
                            : (micOn
                                ? (0.25 + 0.45 * (0.5 + 0.5 * math.sin(phase)))
                                : 0.18);
                        return Container(
                          width: 3.5,
                          height: 6 + 20 * amp,
                          margin: const EdgeInsets.symmetric(horizontal: 2.5),
                          decoration: BoxDecoration(
                            color: speaking
                                ? _cyanBright
                                : (micOn ? _emerald : _cyan.withValues(alpha: 0.55)),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        );
                      }),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        // Bottom Command Bar
        _HudCard(
          title: 'COMMAND // DIRECT INPUT',
          trailing: 'ENTER TO SEND',
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Row(
            children: [
              Text(
                '>_ ',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: _cyan,
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _inputCtrl,
                  onSubmitted: (_) => _sendPrompt(),
                  cursorColor: _cyan,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 13,
                    color: _textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Issue voice or text directive...',
                    hintStyle: GoogleFonts.jetBrainsMono(
                      fontSize: 12.5,
                      color: _textMuted,
                    ),
                    filled: true,
                    fillColor: _panelInner.withValues(alpha: 0.7),
                    hoverColor: Colors.transparent,
                    focusColor: Colors.transparent,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: _cyanBorder),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: _cyan),
                    ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 10),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _cyan.withValues(alpha: 0.18),
                  foregroundColor: _cyanBright,
                  elevation: 0,
                  side: const BorderSide(color: _cyan),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
                onPressed: _sendPrompt,
                icon: const Icon(Icons.send_rounded, size: 15),
                label: Text(
                  'EXEC',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRightColumn(BuildContext context) {
    final micOn = _svc.isMicActive.value;
    final visionOn = _svc.liveScreenStream.value;
    final thinkingOn = _svc.deepThinking.value;
    final turns = _svc.turns;
    final logs = _svc.logs;

    return Column(
      children: [
        // Card 1: Core & Defense Systems Style Quick Matrix
        _HudCard(
          title: 'SYSTEM // MODULES',
          trailing: _svc.activeLanguage.shortLabel.toUpperCase(),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _showVoicePickerDialog(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: _panelInner.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: _cyanBorder),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'VOICE',
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 9,
                                      color: _textMuted,
                                    ),
                                  ),
                                  Text(
                                    _svc.selectedVoice.value.toUpperCase(),
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: _cyanBright,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.unfold_more_rounded,
                                size: 14, color: _textMuted),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _showPickerDialog(
                        context: context,
                        title: 'Choose Emotion',
                        items: kGeminiEmotionModes
                            .map((e) => (e.id, e.shortTag, e.label))
                            .toList(),
                        activeId: _svc.selectedEmotionId.value,
                        onSelect: _svc.setEmotion,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: _panelInner.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: _cyanBorder),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'TONE',
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 9,
                                      color: _textMuted,
                                    ),
                                  ),
                                  Text(
                                    _svc.activeEmotion.shortTag.toUpperCase(),
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: _cyanBright,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.unfold_more_rounded,
                                size: 14, color: _textMuted),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _buildSystemTile(
                    icon: micOn ? Icons.mic_rounded : Icons.mic_off_rounded,
                    label: 'MIC',
                    active: micOn,
                    activeColor: _emerald,
                    onTap: _svc.toggleMic,
                  ),
                  const SizedBox(width: 8),
                  _buildSystemTile(
                    icon: Icons.visibility_rounded,
                    label: 'VISION',
                    active: visionOn,
                    activeColor: _cyan,
                    onTap: _svc.toggleLiveScreenStream,
                  ),
                  const SizedBox(width: 8),
                  _buildSystemTile(
                    icon: Icons.psychology_rounded,
                    label: 'THINK',
                    active: thinkingOn,
                    activeColor: _cyanBright,
                    onTap: _svc.toggleDeepThinking,
                  ),
                  const SizedBox(width: 8),
                  _buildSystemTile(
                    icon: Icons.translate_rounded,
                    label: _svc.activeLanguage.shortLabel.toUpperCase(),
                    active: true,
                    activeColor: _cyan,
                    onTap: () => _showPickerDialog(
                      context: context,
                      title: 'Choose Language',
                      items: kGeminiLanguages
                          .map((l) => (l.id, l.label, l.nativeName))
                          .toList(),
                      activeId: _svc.selectedLanguageId.value,
                      onSelect: _svc.setLanguage,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Card 2: Live Transcript
        Expanded(
          flex: 4,
          child: _HudCard(
            title: 'SYSTEM // TRANSCRIPT',
            trailing: '${turns.length} TURNS',
            child: turns.isEmpty
                ? Center(
                    child: Text(
                      'AWAITING VOICE OR TEXT INPUT...',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 10.5,
                        color: _textMuted,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _transcriptCtrl,
                    itemCount: turns.length,
                    itemBuilder: (_, i) {
                      final t = turns[i];
                      final isUser = t.role == 'user';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Align(
                          alignment: isUser
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 9),
                            decoration: BoxDecoration(
                              color: isUser
                                  ? _cyan.withValues(alpha: 0.14)
                                  : _panelInner.withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isUser
                                    ? _cyan.withValues(alpha: 0.55)
                                    : _cyanBorder,
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isUser
                                      ? 'YOU'
                                      : _svc.activePersona.name.toUpperCase(),
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                    color: isUser ? _cyanBright : _cyan,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                SelectableText(
                                  t.text,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12.5,
                                    height: 1.35,
                                    color: _textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ),
        const SizedBox(height: 12),
        // Card 3: Terminal RT-Log
        Expanded(
          flex: 3,
          child: _HudCard(
            title: 'SYSTEM // RT-LOG',
            trailingWidget: InkWell(
              onTap: () {
                final text =
                    logs.map((l) => '[${l.tag}] ${l.message}').join('\n');
                Clipboard.setData(ClipboardData(text: text));
              },
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.copy_rounded, size: 12, color: _cyan),
                  const SizedBox(width: 4),
                  Text(
                    'COPY (${logs.length})',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: _cyan,
                    ),
                  ),
                ],
              ),
            ),
            child: ListView.builder(
              controller: _logCtrl,
              itemCount: logs.length,
              itemBuilder: (_, i) {
                final l = logs[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: SelectableText(
                    '>_ [${l.tag}] ${l.message}',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 10.5,
                      height: 1.35,
                      color: l.isError ? _red : _textMuted,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSystemTile({
    required IconData icon,
    required String label,
    required bool active,
    required Color activeColor,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Semantics(
        button: true,
        toggled: active,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: active ? activeColor.withValues(alpha: 0.14) : _panelInner,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: active ? activeColor : _cyanBorder,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon,
                    size: 16, color: active ? activeColor : _textMuted),
                const SizedBox(height: 4),
                Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    color: active ? activeColor : _textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// HUD Panel with glowing cyan corner brackets.
class _HudCard extends StatelessWidget {
  final String title;
  final String? trailing;
  final Widget? trailingWidget;
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _HudCard({
    required this.title,
    required this.child,
    this.trailing,
    this.trailingWidget,
    this.padding = const EdgeInsets.fromLTRB(14, 10, 14, 12),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF0A1F30).withValues(alpha: 0.90),
            const Color(0xFF05111B).withValues(alpha: 0.92),
          ],
        ),
        border: Border.all(
          color: const Color(0xFF174F68).withValues(alpha: 0.85),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF22D3EE).withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 5,
                height: 5,
                margin: const EdgeInsets.only(right: 7),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF22D3EE),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF22D3EE).withValues(alpha: 0.7),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.1,
                    color: const Color(0xFF7BB0C7),
                  ),
                ),
              ),
              if (trailingWidget != null)
                trailingWidget!
              else if (trailing != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF22D3EE).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    trailing!,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF67E8F9),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 9),
          Flexible(child: child),
        ],
      ),
    );
  }
}

/// Sci-fi holographic projector stage: elliptical floor rings, upward light
/// cone, and open side targeting brackets around the floating avatar.
class _HoloStagePainter extends CustomPainter {
  final double progress;
  final bool isMicActive;
  final bool isSpeaking;

  _HoloStagePainter({
    required this.progress,
    required this.isMicActive,
    required this.isSpeaking,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final accent = isSpeaking
        ? const Color(0xFF67E8F9)
        : (isMicActive ? const Color(0xFF10B981) : const Color(0xFF22D3EE));
    final cx = size.width / 2;
    final baseY = size.height - 20.0;

    // 1. Subtle upward holographic projection beam
    final beamPath = Path()
      ..moveTo(cx - size.width * 0.22, baseY)
      ..lineTo(cx - size.width * 0.36, 18)
      ..lineTo(cx + size.width * 0.36, 18)
      ..lineTo(cx + size.width * 0.22, baseY)
      ..close();
    final beamPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          accent.withValues(alpha: isSpeaking ? 0.14 : 0.08),
          accent.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 18, size.width, baseY - 18));
    canvas.drawPath(beamPath, beamPaint);

    // 2. Elliptical 3D-perspective pedestal rings at the bottom
    final pulse = 0.5 + 0.5 * math.sin(progress * 2 * math.pi * 2);
    for (var i = 0; i < 3; i++) {
      final rx = size.width * (0.34 - i * 0.08);
      final ry = rx * 0.22;
      final ringPaint = Paint()
        ..color = accent.withValues(
            alpha: (0.55 - i * 0.14) * (0.8 + 0.2 * pulse))
        ..strokeWidth = i == 0 ? 1.6 : 1.1
        ..style = PaintingStyle.stroke;
      canvas.drawOval(
        Rect.fromCenter(
            center: Offset(cx, baseY + i * 3.0), width: rx * 2, height: ry * 2),
        ringPaint,
      );
    }

    // 3. Smooth curved holographic side arcs
    final arcPaint = Paint()
      ..color = accent.withValues(alpha: 0.24)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final arcRect = Rect.fromCenter(
      center: Offset(cx, size.height * 0.46),
      width: size.width * 0.88,
      height: size.height * 0.72,
    );
    canvas.drawArc(arcRect, math.pi * 0.82, math.pi * 0.36, false, arcPaint);
    canvas.drawArc(arcRect, -math.pi * 0.18, math.pi * 0.36, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant _HoloStagePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isMicActive != isMicActive ||
        oldDelegate.isSpeaking != isSpeaking;
  }
}
