import 'dart:convert';
import 'package:get/get.dart';
import 'package:http/http.dart' as http;
import '../../models/platform_model.dart';
import '../models/subagent_provider_config.dart';

/// Persists third-party OpenAI-compatible Sub-Agent provider settings and
/// handles HTTP chat/vision/tool completion calls.
class SubagentProviderService {
  SubagentProviderService._();
  static final SubagentProviderService instance = SubagentProviderService._();

  static const String _optKey = 'gemini-subagent-provider';
  static const String _profilesOptKey = 'gemini-subagent-profiles';
  static final http.Client _client = http.Client();

  final Rx<SubagentProviderConfig> config =
      const SubagentProviderConfig().obs;
  final RxList<SubagentProviderConfig> profiles =
      <SubagentProviderConfig>[].obs;
  bool _initialized = false;
  bool sessionBypassed = false;
  DateTime? bypassedUntil;
  String fallbackGeminiApiKey = '';

  /// Returns the user's configured Sub-Agent profile, or falls back to
  /// built-in Gemini 2.5 Flash using the existing Gemini API key when no
  /// third-party profile has been saved.
  SubagentProviderConfig get activeConfig {
    final cfg = config.value;
    if (cfg.isConfigured) return cfg;
    if (cfg.apiKey.trim().isEmpty &&
        !cfg.enabled &&
        profiles.isEmpty &&
        fallbackGeminiApiKey.trim().isNotEmpty) {
      return SubagentProviderConfig(
        id: 'builtin_gemini',
        name: 'Gemini 2.5 Flash (Built-in)',
        enabled: true,
        presetId: SubagentProviderPreset.gemini.id,
        baseUrl: SubagentProviderPreset.gemini.defaultBaseUrl,
        apiKey: fallbackGeminiApiKey.trim(),
        model: SubagentProviderPreset.gemini.defaultModel,
      );
    }
    return cfg;
  }

  bool get isSubagentActive {
    if (!activeConfig.isConfigured || sessionBypassed) return false;
    if (bypassedUntil != null && DateTime.now().isBefore(bypassedUntil!)) {
      return false;
    }
    return true;
  }

  void init() {
    if (_initialized) return;
    _initialized = true;
    try {
      final raw = bind.mainGetLocalOption(key: _optKey);
      if (raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          config.value = SubagentProviderConfig.fromJson(decoded);
        }
      }
    } catch (_) {}
    try {
      final rawList = bind.mainGetLocalOption(key: _profilesOptKey);
      if (rawList.trim().isNotEmpty) {
        final decodedList = jsonDecode(rawList);
        if (decodedList is List) {
          profiles.assignAll(decodedList
              .whereType<Map>()
              .map((m) =>
                  SubagentProviderConfig.fromJson(Map<String, dynamic>.from(m)))
              .toList());
        }
      }
      if (profiles.isEmpty && config.value.apiKey.trim().isNotEmpty) {
        final migrated = config.value.id.isEmpty
            ? config.value.copyWith(
                id: 'p_${DateTime.now().millisecondsSinceEpoch}',
                name: config.value.displayName,
              )
            : config.value;
        config.value = migrated;
        profiles.add(migrated);
      }
    } catch (_) {}
  }

  Future<void> _persistProfiles() async {
    await bind.mainSetLocalOption(
      key: _profilesOptKey,
      value: jsonEncode(profiles.map((p) => p.toJson()).toList()),
    );
  }

  Future<void> saveConfig(SubagentProviderConfig next) async {
    sessionBypassed = false;
    bypassedUntil = null;
    config.value = next;
    await bind.mainSetLocalOption(
      key: _optKey,
      value: jsonEncode(next.toJson()),
    );
  }

  Future<SubagentProviderConfig> saveProfile(
      SubagentProviderConfig draft) async {
    final ensuredId = draft.id.trim().isNotEmpty
        ? draft.id.trim()
        : 'p_${DateTime.now().microsecondsSinceEpoch}';
    final ensuredName =
        draft.name.trim().isNotEmpty ? draft.name.trim() : draft.displayName;
    final saved = draft.copyWith(id: ensuredId, name: ensuredName);

    final idx = profiles.indexWhere((p) => p.id == ensuredId);
    if (idx != -1) {
      profiles[idx] = saved;
    } else {
      profiles.add(saved);
    }
    profiles.refresh();
    await _persistProfiles();
    await saveConfig(saved);
    return saved;
  }

  Future<void> selectProfile(String id) async {
    final idx = profiles.indexWhere((p) => p.id == id);
    if (idx == -1) return;
    await saveConfig(profiles[idx].copyWith(enabled: true));
  }

  Future<void> deleteProfile(String id) async {
    profiles.removeWhere((p) => p.id == id);
    profiles.refresh();
    await _persistProfiles();
    if (config.value.id == id) {
      if (profiles.isNotEmpty) {
        await saveConfig(profiles.first);
      } else {
        await saveConfig(const SubagentProviderConfig());
      }
    }
  }

  Map<String, String> _buildHeaders(SubagentProviderConfig cfg) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Authorization': 'Bearer ${cfg.apiKey.trim()}',
    };
    if (cfg.normalizedBaseUrl.contains('openrouter.ai')) {
      headers['HTTP-Referer'] = 'https://rustdesk.com';
      headers['X-Title'] = 'Kyura AI Sub-Agent';
    }
    return headers;
  }

  /// Fetches available model IDs from `<baseUrl>/models` (OpenAI-compatible).
  Future<({bool ok, List<String> models, String? error})> fetchAvailableModels(
      SubagentProviderConfig cfg) async {
    if (cfg.normalizedBaseUrl.isEmpty || cfg.apiKey.trim().isEmpty) {
      return (
        ok: false,
        models: const <String>[],
        error: 'Enter Base URL and API Key first.'
      );
    }
    try {
      final uri = Uri.parse('${cfg.normalizedBaseUrl}/models');
      final res = await _client
          .get(uri, headers: _buildHeaders(cfg))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        final preview = res.body.length > 160
            ? '${res.body.substring(0, 160)}...'
            : res.body;
        return (
          ok: false,
          models: const <String>[],
          error: 'HTTP ${res.statusCode}: $preview'
        );
      }
      final decoded = jsonDecode(res.body);
      final data = decoded is Map<String, dynamic> ? decoded['data'] : null;
      if (data is! List) {
        return (
          ok: false,
          models: const <String>[],
          error: 'Unexpected /models response format.'
        );
      }
      const blockedSubstrings = [
        'whisper',
        'prompt-guard',
        'safeguard',
        'orpheus',
        '-tts',
        'embedding',
        'rerank',
        'moderation',
      ];
      final ids = data
          .whereType<Map>()
          .map((m) => m['id']?.toString().trim() ?? '')
          .where((id) {
            if (id.isEmpty) return false;
            final lower = id.toLowerCase();
            return !blockedSubstrings.any(lower.contains);
          })
          .toSet()
          .toList()
        ..sort();
      return (ok: true, models: ids, error: null);
    } catch (e) {
      return (
        ok: false,
        models: const <String>[],
        error: 'Fetch models error: $e'
      );
    }
  }

  /// Sends a lightweight ping to verify Base URL, API key, and Model ID.
  Future<({bool ok, String message})> testConnection(
      SubagentProviderConfig cfg) async {
    if (cfg.normalizedBaseUrl.isEmpty ||
        cfg.apiKey.trim().isEmpty ||
        cfg.model.trim().isEmpty) {
      return (ok: false, message: 'Base URL, API Key, and Model are required.');
    }
    try {
      final uri = Uri.parse('${cfg.normalizedBaseUrl}/chat/completions');
      final res = await _client
          .post(
            uri,
            headers: _buildHeaders(cfg),
            body: jsonEncode({
              'model': cfg.model.trim(),
              'messages': [
                {'role': 'user', 'content': 'Reply with OK'}
              ],
              'max_tokens': 8,
              'temperature': 0,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (res.statusCode >= 200 && res.statusCode < 300) {
        return (ok: true, message: 'Connected to ${cfg.model.trim()}');
      }
      final bodyPreview = res.body.length > 180
          ? '${res.body.substring(0, 180)}...'
          : res.body;
      return (ok: false, message: 'HTTP ${res.statusCode}: $bodyPreview');
    } catch (e) {
      return (ok: false, message: 'Connection error: $e');
    }
  }

  Future<Map<String, dynamic>> chatCompletion({
    required List<Map<String, dynamic>> messages,
    List<Map<String, dynamic>>? tools,
    double temperature = 0.2,
    int maxTokens = 1024,
  }) async {
    final cfg = activeConfig;
    if (!cfg.isConfigured) {
      throw StateError('Sub-Agent provider is not configured or disabled.');
    }

    final uri = Uri.parse('${cfg.normalizedBaseUrl}/chat/completions');
    final payload = <String, dynamic>{
      'model': cfg.model.trim(),
      'messages': messages,
      'temperature': temperature,
      'max_tokens': maxTokens,
      if (tools != null && tools.isNotEmpty) 'tools': tools,
      if (tools != null && tools.isNotEmpty) 'tool_choice': 'auto',
    };

    final res = await _client
        .post(
          uri,
          headers: _buildHeaders(cfg),
          body: jsonEncode(payload),
        )
        .timeout(const Duration(seconds: 45));

    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Sub-Agent HTTP ${res.statusCode}: ${res.body}');
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map<String, dynamic>) {
      throw Exception('Invalid Sub-Agent JSON response.');
    }
    return decoded;
  }
}
