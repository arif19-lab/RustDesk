import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/subagent_provider_config.dart';
import '../services/gemini_live_service.dart';
import '../services/subagent_provider_service.dart';

/// Opens a professional two-pane Sub-Agent Third-Party Provider configuration
/// window (inspired by Claude Desktop / Cursor provider settings).
Future<void> showSubagentProviderPanel(
    BuildContext context, bool isDark) async {
  final svc = SubagentProviderService.instance;
  svc.init();
  final initial = svc.config.value;

  var activeId = initial.id;
  var enabled = initial.enabled;
  var presetId = initial.presetId;
  final nameCtrl = TextEditingController(
      text: initial.name.isNotEmpty ? initial.name : initial.displayName);
  final baseUrlCtrl = TextEditingController(text: initial.baseUrl);
  final apiKeyCtrl = TextEditingController(text: initial.apiKey);
  final modelCtrl = TextEditingController(text: initial.model);
  final modelSearchCtrl = TextEditingController();

  var obscureKey = true;
  var onlyFree = true;
  var testing = false;
  var fetchingModels = false;
  List<String> fetchedModels = const [];
  String? statusMsg;
  bool? statusOk;

  const quickTemplates = <({
    String id,
    String label,
    String baseUrl,
    String model,
  })>[
    (
      id: 'gemini',
      label: 'Google Gemini',
      baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
      model: 'gemini-2.5-flash',
    ),
    (
      id: 'groq',
      label: 'Groq',
      baseUrl: 'https://api.groq.com/openai/v1',
      model: 'llama-3.3-70b-versatile',
    ),
    (
      id: 'openrouter',
      label: 'OpenRouter',
      baseUrl: 'https://openrouter.ai/api/v1',
      model: 'qwen/qwen2.5-vl-72b-instruct:free',
    ),
    (
      id: 'custom',
      label: 'NVIDIA NIM',
      baseUrl: 'https://integrate.api.nvidia.com/v1',
      model: 'meta/llama-3.3-70b-instruct',
    ),
    (
      id: 'custom',
      label: 'Mistral',
      baseUrl: 'https://api.mistral.ai/v1',
      model: 'mistral-small-latest',
    ),
    (
      id: 'opencode',
      label: 'OpenCode',
      baseUrl: 'https://opencode.ai/zen/v1',
      model: 'deepseek-v4.1-flash-free',
    ),
    (
      id: 'custom',
      label: 'Custom',
      baseUrl: '',
      model: '',
    ),
  ];

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final bg = isDark ? const Color(0xFF09090B) : Colors.white;
        final sidebarBg =
            isDark ? const Color(0xFF111114) : const Color(0xFFF8FAFC);
        final cardBg =
            isDark ? const Color(0xFF18181B) : const Color(0xFFF4F4F5);
        final borderColor =
            isDark ? const Color(0xFF27272A) : const Color(0xFFE4E4E7);
        final textPrimary =
            isDark ? const Color(0xFFF4F4F5) : const Color(0xFF18181B);
        final textMuted =
            isDark ? const Color(0xFFA1A1AA) : const Color(0xFF71717A);
        const accent = Color(0xFF6366F1);
        const successColor = Color(0xFF10B981);
        const errorColor = Color(0xFFEF4444);
        const warnColor = Color(0xFFF59E0B);

        InputDecoration inputDeco(String label, String hint, {Widget? suffix}) {
          return InputDecoration(
            labelText: label,
            hintText: hint,
            isDense: true,
            labelStyle: GoogleFonts.plusJakartaSans(
                fontSize: 11.5, color: textMuted, fontWeight: FontWeight.w600),
            hintStyle: GoogleFonts.plusJakartaSans(
                fontSize: 11.5, color: textMuted.withValues(alpha: 0.5)),
            filled: true,
            fillColor: cardBg,
            suffixIcon: suffix,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: BorderSide(color: borderColor),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: BorderSide(color: borderColor),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: const BorderSide(color: accent, width: 1.4),
            ),
          );
        }

        SubagentProviderConfig currentDraft() => SubagentProviderConfig(
              id: activeId,
              name: nameCtrl.text.trim(),
              enabled: enabled,
              presetId: presetId,
              baseUrl: baseUrlCtrl.text.trim(),
              apiKey: apiKeyCtrl.text.trim(),
              model: modelCtrl.text.trim(),
            );

        void loadIntoForm(SubagentProviderConfig p) {
          activeId = p.id;
          enabled = p.enabled;
          presetId = p.presetId;
          nameCtrl.text = p.displayName;
          baseUrlCtrl.text = p.baseUrl;
          apiKeyCtrl.text = p.apiKey;
          modelCtrl.text = p.model;
          modelSearchCtrl.clear();
          fetchedModels = const [];
          statusMsg = null;
          statusOk = null;
        }

        void applyTemplate(
            ({String id, String label, String baseUrl, String model}) t) {
          activeId = '';
          enabled = true;
          presetId = t.id;
          nameCtrl.text = t.label == 'Custom' ? '' : t.label;
          baseUrlCtrl.text = t.baseUrl;
          if (t.id == 'gemini' && svc.fallbackGeminiApiKey.trim().isNotEmpty) {
            apiKeyCtrl.text = svc.fallbackGeminiApiKey.trim();
          } else {
            apiKeyCtrl.clear();
          }
          modelCtrl.text = t.model;
          modelSearchCtrl.clear();
          fetchedModels = const [];
          statusMsg = null;
          statusOk = null;
        }

        final freeOnlyCandidates = fetchedModels.where((m) {
          final l = m.toLowerCase();
          return l.contains(':free') ||
              l.contains('-free') ||
              l.endsWith('/free');
        }).toList();
        final baseList = (onlyFree && freeOnlyCandidates.isNotEmpty)
            ? freeOnlyCandidates
            : fetchedModels;
        final query = modelSearchCtrl.text.trim().toLowerCase();
        final visibleModels = query.isEmpty
            ? baseList
            : baseList.where((m) => m.toLowerCase().contains(query)).toList();

        final urlText = baseUrlCtrl.text.trim();
        final urlValid = urlText.isEmpty ||
            urlText.startsWith('https://') ||
            urlText.startsWith('http://');

        return Dialog(
          backgroundColor: bg,
          insetPadding: const EdgeInsets.all(20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: borderColor),
          ),
          child: SizedBox(
            width: 680,
            height: 490,
            child: Row(
              children: [
                // Left Sidebar: Saved Providers + Quick Presets
                Container(
                  width: 204,
                  decoration: BoxDecoration(
                    color: sidebarBg,
                    borderRadius: const BorderRadius.horizontal(
                        left: Radius.circular(16)),
                    border: Border(right: BorderSide(color: borderColor)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 14, 10, 10),
                        child: Row(
                          children: [
                            const Icon(Icons.hub_rounded,
                                size: 16, color: accent),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                'PROVIDERS',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                  color: textMuted,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'New Provider',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                  minWidth: 26, minHeight: 26),
                              icon: Icon(Icons.add_rounded,
                                  size: 18, color: textPrimary),
                              onPressed: () => setState(() {
                                applyTemplate(quickTemplates.last);
                              }),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: borderColor),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.all(8),
                          children: [
                            if (svc.profiles.isNotEmpty) ...[
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(6, 2, 6, 6),
                                child: Text(
                                  'Saved',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: textMuted,
                                  ),
                                ),
                              ),
                              ...svc.profiles.map((p) {
                                final isSel =
                                    activeId == p.id && activeId.isNotEmpty;
                                final isLiveActive =
                                    svc.config.value.id == p.id &&
                                        p.isConfigured;
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 4),
                                  decoration: BoxDecoration(
                                    color: isSel
                                        ? accent.withValues(alpha: 0.13)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(
                                      color: isSel
                                          ? accent.withValues(alpha: 0.45)
                                          : Colors.transparent,
                                    ),
                                  ),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(9),
                                    onTap: () =>
                                        setState(() => loadIntoForm(p)),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 7),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 7,
                                            height: 7,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: isLiveActive
                                                  ? successColor
                                                  : textMuted.withValues(
                                                      alpha: 0.35),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  p.displayName,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: GoogleFonts
                                                      .plusJakartaSans(
                                                    fontSize: 11.5,
                                                    fontWeight: isSel
                                                        ? FontWeight.w700
                                                        : FontWeight.w600,
                                                    color: textPrimary,
                                                  ),
                                                ),
                                                if (p.model.isNotEmpty)
                                                  Text(
                                                    p.model,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: GoogleFonts
                                                        .jetBrainsMono(
                                                      fontSize: 9.5,
                                                      color: textMuted,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          InkWell(
                                            borderRadius:
                                                BorderRadius.circular(4),
                                            onTap: () async {
                                              await svc.deleteProfile(p.id);
                                              if (!ctx.mounted) return;
                                              setState(() {
                                                if (activeId == p.id) {
                                                  loadIntoForm(
                                                      svc.config.value);
                                                }
                                              });
                                            },
                                            child: Padding(
                                              padding: const EdgeInsets.all(2),
                                              child: Icon(Icons.close_rounded,
                                                  size: 13, color: textMuted),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }),
                              const SizedBox(height: 8),
                            ],
                            Padding(
                              padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
                              child: Text(
                                'Quick Add',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: textMuted,
                                ),
                              ),
                            ),
                            ...quickTemplates.map((t) {
                              return InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => setState(() => applyTemplate(t)),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 6),
                                  child: Row(
                                    children: [
                                      Icon(Icons.bolt_rounded,
                                          size: 13,
                                          color:
                                              textMuted.withValues(alpha: 0.8)),
                                      const SizedBox(width: 7),
                                      Text(
                                        t.label,
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w500,
                                          color: textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Right Main Pane: Configuration + Models + Actions
                Expanded(
                  child: Column(
                    children: [
                      // Header
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 12, 14, 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Sub-Agent Inference',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: textPrimary,
                                    ),
                                  ),
                                  Text(
                                    'OpenAI-compatible endpoint for multi-step PC & UI tasks',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      color: textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: (enabled ? successColor : textMuted)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                enabled ? 'Enabled' : 'Disabled',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: enabled ? successColor : textMuted,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Transform.scale(
                              scale: 0.82,
                              child: Switch(
                                value: enabled,
                                activeThumbColor: accent,
                                onChanged: (v) => setState(() => enabled = v),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: borderColor),

                      // Body
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    flex: 4,
                                    child: TextField(
                                      controller: nameCtrl,
                                      style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12, color: textPrimary),
                                      decoration: inputDeco(
                                          'Provider Name', 'e.g. Groq / NIM'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    flex: 6,
                                    child: TextField(
                                      controller: baseUrlCtrl,
                                      onChanged: (_) => setState(() {}),
                                      style: GoogleFonts.jetBrainsMono(
                                          fontSize: 11.5, color: textPrimary),
                                      decoration: inputDeco(
                                        'Base URL',
                                        'https://api.groq.com/openai/v1',
                                        suffix: urlValid
                                            ? null
                                            : const Icon(
                                                Icons.error_outline_rounded,
                                                size: 15,
                                                color: warnColor),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (!urlValid) ...[
                                const SizedBox(height: 4),
                                Text(
                                  'Base URL should start with https:// or http://',
                                  style: GoogleFonts.plusJakartaSans(
                                      fontSize: 10.5, color: warnColor),
                                ),
                              ],
                              const SizedBox(height: 10),
                              TextField(
                                controller: apiKeyCtrl,
                                obscureText: obscureKey,
                                onChanged: (_) => setState(() {}),
                                style: GoogleFonts.jetBrainsMono(
                                    fontSize: 11.5, color: textPrimary),
                                decoration: inputDeco(
                                  'API Key',
                                  'gsk_... / sk-or-... / nvapi-...',
                                  suffix: IconButton(
                                    icon: Icon(
                                      obscureKey
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                      size: 16,
                                      color: textMuted,
                                    ),
                                    onPressed: () => setState(
                                        () => obscureKey = !obscureKey),
                                  ),
                                ),
                              ),
                              if (apiKeyCtrl.text.trim().startsWith('gsk_') &&
                                  !baseUrlCtrl.text
                                      .toLowerCase()
                                      .contains('groq.com')) ...[
                                const SizedBox(height: 5),
                                Row(
                                  children: [
                                    const Icon(Icons.warning_amber_rounded,
                                        size: 13, color: warnColor),
                                    const SizedBox(width: 5),
                                    Expanded(
                                      child: Text(
                                        'Groq key detected — Base URL is not Groq.',
                                        style: GoogleFonts.plusJakartaSans(
                                            fontSize: 10.5, color: warnColor),
                                      ),
                                    ),
                                    TextButton(
                                      style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6),
                                          minimumSize: const Size(0, 24)),
                                      onPressed: () => setState(() =>
                                          baseUrlCtrl.text =
                                              'https://api.groq.com/openai/v1'),
                                      child: const Text('Fix URL',
                                          style: TextStyle(fontSize: 11)),
                                    ),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 10),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: modelCtrl,
                                      style: GoogleFonts.jetBrainsMono(
                                          fontSize: 11.5, color: textPrimary),
                                      decoration: inputDeco(
                                        'Model ID',
                                        'llama-3.3-70b-versatile',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () =>
                                        setState(() => onlyFree = !onlyFree),
                                    child: Container(
                                      height: 36,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8),
                                      decoration: BoxDecoration(
                                        color: onlyFree
                                            ? accent.withValues(alpha: 0.12)
                                            : cardBg,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: onlyFree
                                              ? accent.withValues(alpha: 0.45)
                                              : borderColor,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            onlyFree
                                                ? Icons.check_box_rounded
                                                : Icons
                                                    .check_box_outline_blank_rounded,
                                            size: 15,
                                            color:
                                                onlyFree ? accent : textMuted,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            'Free',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: onlyFree
                                                  ? accent
                                                  : textPrimary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  SizedBox(
                                    height: 36,
                                    child: OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10),
                                        side: BorderSide(color: borderColor),
                                        shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(8)),
                                      ),
                                      onPressed: fetchingModels
                                          ? null
                                          : () async {
                                              setState(() {
                                                fetchingModels = true;
                                                statusMsg = null;
                                              });
                                              final res = await svc
                                                  .fetchAvailableModels(
                                                      currentDraft());
                                              if (!ctx.mounted) return;
                                              setState(() {
                                                fetchingModels = false;
                                                if (res.ok) {
                                                  fetchedModels = res.models;
                                                  statusOk = true;
                                                  statusMsg =
                                                      'Loaded ${res.models.length} models';
                                                } else {
                                                  statusOk = false;
                                                  statusMsg = res.error;
                                                }
                                              });
                                            },
                                      icon: fetchingModels
                                          ? const SizedBox(
                                              width: 12,
                                              height: 12,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2),
                                            )
                                          : const Icon(Icons.refresh_rounded,
                                              size: 14),
                                      label: Text('Fetch',
                                          style: GoogleFonts.plusJakartaSans(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600)),
                                    ),
                                  ),
                                ],
                              ),
                              if (fetchedModels.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                Container(
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: borderColor),
                                  ),
                                  child: Column(
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(
                                            10, 6, 10, 4),
                                        child: TextField(
                                          controller: modelSearchCtrl,
                                          onChanged: (_) => setState(() {}),
                                          style: GoogleFonts.plusJakartaSans(
                                              fontSize: 11.5,
                                              color: textPrimary),
                                          decoration: InputDecoration(
                                            isDense: true,
                                            border: InputBorder.none,
                                            hintText:
                                                'Search ${baseList.length} models...',
                                            hintStyle:
                                                GoogleFonts.plusJakartaSans(
                                                    fontSize: 11,
                                                    color: textMuted),
                                            prefixIcon: Icon(
                                                Icons.search_rounded,
                                                size: 15,
                                                color: textMuted),
                                            prefixIconConstraints:
                                                const BoxConstraints(
                                                    minWidth: 24,
                                                    minHeight: 20),
                                          ),
                                        ),
                                      ),
                                      Divider(height: 1, color: borderColor),
                                      SizedBox(
                                        height: 120,
                                        child: visibleModels.isEmpty
                                            ? Center(
                                                child: Text(
                                                  'No matching models',
                                                  style: GoogleFonts
                                                      .plusJakartaSans(
                                                          fontSize: 11,
                                                          color: textMuted),
                                                ),
                                              )
                                            : ListView.separated(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 3),
                                                itemCount: visibleModels.length,
                                                separatorBuilder: (_, __) =>
                                                    Divider(
                                                        height: 1,
                                                        color: borderColor),
                                                itemBuilder: (_, i) {
                                                  final m = visibleModels[i];
                                                  final isSel =
                                                      modelCtrl.text.trim() ==
                                                          m;
                                                  return InkWell(
                                                    onTap: () => setState(() =>
                                                        modelCtrl.text = m),
                                                    child: Container(
                                                      color: isSel
                                                          ? accent.withValues(
                                                              alpha: 0.14)
                                                          : Colors.transparent,
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 10,
                                                          vertical: 6),
                                                      child: Row(
                                                        children: [
                                                          Expanded(
                                                            child: Text(
                                                              m,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: GoogleFonts
                                                                  .jetBrainsMono(
                                                                fontSize: 11,
                                                                fontWeight: isSel
                                                                    ? FontWeight
                                                                        .w700
                                                                    : FontWeight
                                                                        .w400,
                                                                color: isSel
                                                                    ? accent
                                                                    : textPrimary,
                                                              ),
                                                            ),
                                                          ),
                                                          if (isSel)
                                                            const Icon(
                                                                Icons
                                                                    .check_rounded,
                                                                size: 14,
                                                                color: accent),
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
                              ],
                              if (statusMsg != null) ...[
                                const SizedBox(height: 10),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: (statusOk == true
                                            ? successColor
                                            : errorColor)
                                        .withValues(alpha: 0.11),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: (statusOk == true
                                              ? successColor
                                              : errorColor)
                                          .withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Icon(
                                        statusOk == true
                                            ? Icons.check_circle_outline_rounded
                                            : Icons.error_outline_rounded,
                                        size: 14,
                                        color: statusOk == true
                                            ? successColor
                                            : errorColor,
                                      ),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          statusMsg!,
                                          style: GoogleFonts.plusJakartaSans(
                                            fontSize: 11,
                                            color: statusOk == true
                                                ? successColor
                                                : errorColor,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),

                      // Footer
                      Divider(height: 1, color: borderColor),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                        child: Row(
                          children: [
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: borderColor),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(9)),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 9),
                              ),
                              onPressed: testing
                                  ? null
                                  : () async {
                                      setState(() {
                                        testing = true;
                                        statusMsg = null;
                                      });
                                      final res = await svc
                                          .testConnection(currentDraft());
                                      if (ctx.mounted) {
                                        setState(() {
                                          testing = false;
                                          statusOk = res.ok;
                                          statusMsg = res.message;
                                        });
                                      }
                                    },
                              icon: testing
                                  ? const SizedBox(
                                      width: 13,
                                      height: 13,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Icon(Icons.wifi_tethering_rounded,
                                      size: 14),
                              label: Text(
                                'Test Connection',
                                style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600),
                              ),
                            ),
                            const Spacer(),
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: Text('Cancel',
                                  style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12, color: textMuted)),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton(
                              onPressed: () async {
                                final draft = currentDraft();
                                final saved = await svc.saveProfile(draft);
                                final liveSvc = GeminiLiveService.instance;
                                liveSvc.addLog(
                                  'SUBAGENT',
                                  saved.isConfigured
                                      ? 'Configured ${saved.displayName} (${saved.model})'
                                      : 'Sub-Agent disabled (using 50 direct tools)',
                                );
                                if (liveSvc.isConnected.value) {
                                  unawaited(liveSvc.reconnectLive());
                                }
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: accent,
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(9)),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 10),
                              ),
                              child: Text(
                                'Save & Activate',
                                style: GoogleFonts.plusJakartaSans(
                                    fontSize: 12, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
