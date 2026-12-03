/// Configuration model for third-party OpenAI-compatible Sub-Agent providers
/// (e.g. OpenRouter, Groq, or any custom endpoint).
class SubagentProviderPreset {
  final String id;
  final String label;
  final String defaultBaseUrl;
  final String defaultModel;
  final String hint;

  const SubagentProviderPreset({
    required this.id,
    required this.label,
    required this.defaultBaseUrl,
    required this.defaultModel,
    required this.hint,
  });

  static const openRouter = SubagentProviderPreset(
    id: 'openrouter',
    label: 'OpenRouter',
    defaultBaseUrl: 'https://openrouter.ai/api/v1',
    defaultModel: 'qwen/qwen2.5-vl-72b-instruct:free',
    hint: 'Free :free vision+tool models or paid routing',
  );

  static const groq = SubagentProviderPreset(
    id: 'groq',
    label: 'Groq',
    defaultBaseUrl: 'https://api.groq.com/openai/v1',
    defaultModel: 'meta-llama/llama-4-scout-17b-16e-instruct',
    hint: 'Ultra-fast free tier LPU inference',
  );

  static const custom = SubagentProviderPreset(
    id: 'custom',
    label: 'Custom',
    defaultBaseUrl: '',
    defaultModel: '',
    hint: 'Any OpenAI-compatible /v1 endpoint',
  );

  static const openCode = SubagentProviderPreset(
    id: 'opencode',
    label: 'OpenCode',
    defaultBaseUrl: 'https://opencode.ai/zen/v1',
    defaultModel: 'qwen3.6-plus-free',
    hint: 'OpenCode Zen free & paid models',
  );

  static const gemini = SubagentProviderPreset(
    id: 'gemini',
    label: 'Gemini (Built-in)',
    defaultBaseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    defaultModel: 'gemini-2.5-flash',
    hint: 'Uses your Gemini API key with native vision + tool calling',
  );

  static const List<SubagentProviderPreset> all = [
    gemini,
    openRouter,
    groq,
    openCode,
    custom,
  ];

  static SubagentProviderPreset byId(String id) {
    for (final p in all) {
      if (p.id == id) return p;
    }
    return custom;
  }
}

class SubagentProviderConfig {
  final String id;
  final String name;
  final bool enabled;
  final String presetId;
  final String baseUrl;
  final String apiKey;
  final String model;

  const SubagentProviderConfig({
    this.id = '',
    this.name = '',
    this.enabled = false,
    this.presetId = 'openrouter',
    this.baseUrl = 'https://openrouter.ai/api/v1',
    this.apiKey = '',
    this.model = 'qwen/qwen2.5-vl-72b-instruct:free',
  });

  String get displayName {
    if (name.trim().isNotEmpty) return name.trim();
    final host = Uri.tryParse(baseUrl.trim())?.host ?? '';
    if (presetId == 'custom' && host.isNotEmpty) return host;
    return SubagentProviderPreset.byId(presetId).label;
  }

  bool get isConfigured =>
      enabled &&
      baseUrl.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty &&
      model.trim().isNotEmpty;

  String get normalizedBaseUrl {
    var u = baseUrl.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    return u;
  }

  SubagentProviderConfig copyWith({
    String? id,
    String? name,
    bool? enabled,
    String? presetId,
    String? baseUrl,
    String? apiKey,
    String? model,
  }) {
    return SubagentProviderConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      enabled: enabled ?? this.enabled,
      presetId: presetId ?? this.presetId,
      baseUrl: baseUrl ?? this.baseUrl,
      apiKey: apiKey ?? this.apiKey,
      model: model ?? this.model,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'enabled': enabled,
        'presetId': presetId,
        'baseUrl': baseUrl,
        'apiKey': apiKey,
        'model': model,
      };

  factory SubagentProviderConfig.fromJson(Map<String, dynamic> json) {
    final preset = json['presetId']?.toString() ?? 'openrouter';
    return SubagentProviderConfig(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      enabled: json['enabled'] == true,
      presetId: preset,
      baseUrl: json['baseUrl']?.toString() ?? 'https://openrouter.ai/api/v1',
      apiKey: json['apiKey']?.toString() ?? '',
      model: json['model']?.toString() ?? '',
    );
  }
}
