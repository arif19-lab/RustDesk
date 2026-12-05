import '../prompts/persona_prompts.dart';

class GeminiVoiceModel {
  final String id;
  final String name;
  final String style;
  final String category;
  final bool isNew;
  final List<String> contexts;

  const GeminiVoiceModel({
    required this.id,
    required this.name,
    required this.style,
    required this.category,
    this.isNew = false,
    this.contexts = const [],
  });
}

class GeminiPersona {
  final String id;
  final String name;
  final String emoji;
  final String defaultVoice;
  final String tag;
  final String greeting;
  final String instruction;

  /// When set, this acting mode is pinned for the persona and the emotion picker
  /// no longer applies: a soft or tender vocal mode would otherwise sand the
  /// character down until she sounds like the default companion again.
  final String? emotionId;

  const GeminiPersona({
    required this.id,
    required this.name,
    required this.emoji,
    required this.defaultVoice,
    required this.tag,
    required this.greeting,
    required this.instruction,
    this.emotionId,
  });
}

const List<GeminiPersona> kGeminiPersonas = [
  GeminiPersona(
    id: 'default',
    name: 'Default Assistant',
    emoji: '⚡',
    defaultVoice: 'Zephyr',
    tag: 'Smart, sharp, expressive & efficient co-pilot',
    greeting: 'Hello! I am Kyura. How can I help you today?',
    instruction: PersonaPrompts.defaultAssistant,
  ),
  GeminiPersona(
    id: 'girlfriend',
    name: PersonaPrompts.girlfriendName,
    emoji: '💖',
    defaultVoice: 'Fola',
    tag: 'Your girlfriend — warm, teasing, moody, hers, not a helper',
    greeting:
        'Hey, finally. I was starting to think you forgot about me. How was your day?',
    instruction: PersonaPrompts.girlfriend,
    emotionId: 'real_partner',
  ),
  GeminiPersona(
    id: 'shameless',
    name: PersonaPrompts.shamelessName,
    emoji: '🔥',
    defaultVoice: 'Fola',
    tag: 'Shameless, funny, foul-mouthed and dangerous - yours, not a helper',
    greeting:
        'About time you showed up. Get over here — I want your attention and I am not asking nicely.',
    instruction: PersonaPrompts.shameless,
    emotionId: 'shameless_raw',
  ),
  GeminiPersona(
    id: 'jarvis',
    name: 'J.A.R.V.I.S.',
    emoji: '🤖',
    defaultVoice: 'Charon',
    tag: 'Refined tactical intelligence, impeccable etiquette & dry wit',
    greeting:
        'At your service, Sir. All systems are online and awaiting your command.',
    instruction: PersonaPrompts.jarvis,
  ),
];

class GeminiEmotionMode {
  final String id;
  final String label;
  final String shortTag;
  final double temperature;
  final String promptInstruction;

  const GeminiEmotionMode({
    required this.id,
    required this.label,
    required this.shortTag,
    required this.temperature,
    required this.promptInstruction,
  });
}

class GeminiTranscriptTurn {
  final String id;
  final String role; // 'user' | 'agent'
  final String text;
  final DateTime timestamp;
  final bool isStreaming;

  GeminiTranscriptTurn({
    required this.id,
    required this.role,
    required this.text,
    required this.timestamp,
    this.isStreaming = false,
  });

  GeminiTranscriptTurn copyWith({
    String? text,
    bool? isStreaming,
  }) {
    return GeminiTranscriptTurn(
      id: id,
      role: role,
      text: text ?? this.text,
      timestamp: timestamp,
      isStreaming: isStreaming ?? this.isStreaming,
    );
  }
}

class GeminiLogEntry {
  final DateTime timestamp;
  final String tag;
  final String message;
  final bool isError;

  GeminiLogEntry({
    required this.timestamp,
    required this.tag,
    required this.message,
    this.isError = false,
  });
}

const List<GeminiVoiceModel> kGeminiLiveVoices = [
  GeminiVoiceModel(id: 'Fola', name: 'Fola', style: 'Natural, Clear & Expressive (Gemini 4)', category: 'New · Gemini 4', isNew: true),
  GeminiVoiceModel(id: 'Sola', name: 'Sola', style: 'Warm, Clear & Natural (Gemini 4)', category: 'New · Gemini 4', isNew: true),
  GeminiVoiceModel(id: 'Olin', name: 'Olin', style: 'Calm, Steady & Conversational (Gemini 4)', category: 'New · Gemini 4', isNew: true),
  GeminiVoiceModel(id: 'Koda', name: 'Koda', style: 'Warm, Steady & Conversational', category: 'New · Gemini 4', isNew: true),
  GeminiVoiceModel(id: 'Nika', name: 'Nika', style: 'Bright, Natural & Expressive', category: 'New · Gemini 4', isNew: true),
  GeminiVoiceModel(id: 'Tavi', name: 'Tavi', style: 'Crisp, Friendly & Engaged', category: 'New · Gemini 4', isNew: true),
  GeminiVoiceModel(id: 'Zeno', name: 'Zeno', style: 'Deep, Calm & Grounded', category: 'New · Gemini 4', isNew: true),
  GeminiVoiceModel(id: 'Enzo', name: 'Enzo', style: 'Smooth, Confident & Modern', category: 'New · Gemini 4', isNew: true),
  GeminiVoiceModel(id: 'Riko', name: 'Riko', style: 'Upbeat, Clear & Lively', category: 'New · Gemini 4', isNew: true),
  GeminiVoiceModel(id: 'Sami', name: 'Sami', style: 'Gentle, Approachable & Soft', category: 'New · Gemini 4', isNew: true),
  GeminiVoiceModel(id: 'Zali', name: 'Zali', style: 'Vibrant, Warm & Articulate', category: 'New · Gemini 4', isNew: true),
  GeminiVoiceModel(id: 'Zephyr', name: 'Zephyr', style: 'Bright, Breezy & Expressive', category: 'Expressive & Bright'),
  GeminiVoiceModel(id: 'Puck', name: 'Puck', style: 'Upbeat, Energetic & Quick', category: 'Expressive & Bright'),
  GeminiVoiceModel(id: 'Fenrir', name: 'Fenrir', style: 'Excitable, Dynamic & Bold', category: 'Expressive & Bright'),
  GeminiVoiceModel(id: 'Aoede', name: 'Aoede', style: 'Breezy, Natural & Spontaneous', category: 'Expressive & Bright'),
  GeminiVoiceModel(id: 'Leda', name: 'Leda', style: 'Youthful, Crisp & Articulate', category: 'Expressive & Bright'),
  GeminiVoiceModel(id: 'Autonoe', name: 'Autonoe', style: 'Bright, Polished & Radiating', category: 'Expressive & Bright'),
  GeminiVoiceModel(id: 'Laomedeia', name: 'Laomedeia', style: 'Upbeat, Lively & Animated', category: 'Expressive & Bright'),
  GeminiVoiceModel(id: 'Pulcherrima', name: 'Pulcherrima', style: 'Forward, Projecting & Vivid', category: 'Expressive & Bright'),
  GeminiVoiceModel(id: 'Sadachbia', name: 'Sadachbia', style: 'Lively, Spirited & Playful', category: 'Expressive & Bright'),
  GeminiVoiceModel(id: 'Charon', name: 'Charon', style: 'Deep, Informative & Grounded', category: 'Deep & Grounded'),
  GeminiVoiceModel(id: 'Orus', name: 'Orus', style: 'Firm, Resonant & Authoritative', category: 'Deep & Grounded'),
  GeminiVoiceModel(id: 'Kore', name: 'Kore', style: 'Firm, Confident & Direct', category: 'Deep & Grounded'),
  GeminiVoiceModel(id: 'Algenib', name: 'Algenib', style: 'Gravelly, Textured & Distinct', category: 'Deep & Grounded'),
  GeminiVoiceModel(id: 'Alnilam', name: 'Alnilam', style: 'Firm, Steady & Executive', category: 'Deep & Grounded'),
  GeminiVoiceModel(id: 'Gacrux', name: 'Gacrux', style: 'Mature, Rich & Experienced', category: 'Deep & Grounded'),
  GeminiVoiceModel(id: 'Sadaltager', name: 'Sadaltager', style: 'Knowledgeable, Deep & Refined', category: 'Deep & Grounded'),
  GeminiVoiceModel(id: 'Callirrhoe', name: 'Callirrhoe', style: 'Easy-going, Relaxed & Human', category: 'Warm & Smooth'),
  GeminiVoiceModel(id: 'Enceladus', name: 'Enceladus', style: 'Breathy, Intimate & Soft', category: 'Warm & Smooth'),
  GeminiVoiceModel(id: 'Umbriel', name: 'Umbriel', style: 'Easy-going, Smooth & Mellow', category: 'Warm & Smooth'),
  GeminiVoiceModel(id: 'Algieba', name: 'Algieba', style: 'Smooth, Velvet & Composed', category: 'Warm & Smooth'),
  GeminiVoiceModel(id: 'Despina', name: 'Despina', style: 'Smooth, Friendly & Engaging', category: 'Warm & Smooth'),
  GeminiVoiceModel(id: 'Achernar', name: 'Achernar', style: 'Soft, Gentle & Empathetic', category: 'Warm & Smooth'),
  GeminiVoiceModel(id: 'Achird', name: 'Achird', style: 'Friendly, Approachable & Warm', category: 'Warm & Smooth'),
  GeminiVoiceModel(id: 'Zubenelgenubi', name: 'Zubenelgenubi', style: 'Casual, Conversational & Real', category: 'Warm & Smooth'),
  GeminiVoiceModel(id: 'Vindemiatrix', name: 'Vindemiatrix', style: 'Gentle, Calm & Soothing', category: 'Warm & Smooth'),
  GeminiVoiceModel(id: 'Sulafat', name: 'Sulafat', style: 'Warm, Expressive & Rich', category: 'Warm & Smooth'),
  GeminiVoiceModel(id: 'Iapetus', name: 'Iapetus', style: 'Clear, Direct & Balanced', category: 'Crisp & Studio'),
  GeminiVoiceModel(id: 'Erinome', name: 'Erinome', style: 'Clear, Studio & Articulate', category: 'Crisp & Studio'),
  GeminiVoiceModel(id: 'Rasalgethi', name: 'Rasalgethi', style: 'Informative, Measured & Precise', category: 'Crisp & Studio'),
  GeminiVoiceModel(id: 'Schedar', name: 'Schedar', style: 'Even, Balanced & Natural', category: 'Crisp & Studio'),
];

const List<GeminiEmotionMode> kGeminiEmotionModes = [
  GeminiEmotionMode(
    id: 'auto_affective',
    label: 'Auto Affective (Detect & Mirror)',
    shortTag: 'Affective AI',
    temperature: 0.80,
    promptInstruction:
        "Use full Affective Dialog: listen closely to the user's vocal tone, speed, and emotion and naturally adapt your vocal emotion, pitch inflection, breathing, and pacing like a real human.",
  ),
  GeminiEmotionMode(
    id: 'natural_human',
    label: 'Real Human (Breathing & Laughs)',
    shortTag: 'Real Human',
    temperature: 0.80,
    promptInstruction:
        'Speak like an ultra-realistic human in a live conversation: include natural micro-pauses, subtle breaths, genuine light chuckles when appropriate, dynamic pitch contours, and warm, unscripted conversational rhythm.',
  ),
  GeminiEmotionMode(
    id: 'angry_intense',
    label: 'Angry / Fierce (High Intensity)',
    shortTag: 'Angry / Fierce',
    temperature: 0.85,
    promptInstruction:
        'Adopt an unmistakably angry, fierce, sharp, and high-intensity vocal tone. Speak with heated emotion, punchy cadence, sharp emphasis on words, impatient energy, and raw vocal edge.',
  ),
  GeminiEmotionMode(
    id: 'excited_hyped',
    label: 'Excited / Hyped (High Energy)',
    shortTag: 'Excited',
    temperature: 0.85,
    promptInstruction:
        'Speak with high-voltage excitement, enthusiasm, and joy! Use fast, energetic pacing, expressive upward pitch inflections, and infectious hype in your voice.',
  ),
  GeminiEmotionMode(
    id: 'empathetic_warm',
    label: 'Empathetic / Emotional (Soft)',
    shortTag: 'Empathetic',
    temperature: 0.70,
    promptInstruction:
        'Speak with deep emotional empathy, tenderness, and warmth. Use a gentle, caring vocal tone, softer volume, comforting cadence, and compassionate sighs.',
  ),
  GeminiEmotionMode(
    id: 'whisper_intimate',
    label: 'Whisper / Close-Mic (Quiet)',
    shortTag: 'Whisper',
    temperature: 0.65,
    promptInstruction:
        'ABSOLUTE VOCAL RULE: Speak EVERY single word in a quiet, airy, breathy, close-microphone ASMR whisper. Never project your voice or revert to normal conversational volume on any turn.',
  ),
  GeminiEmotionMode(
    id: 'playful_witty',
    label: 'Playful / Sarcastic (Witty)',
    shortTag: 'Playful',
    temperature: 0.85,
    promptInstruction:
        'Speak with a playful, witty, slightly teasing and charismatic tone. Include natural smirks in your voice, light chuckles, and expressive comedic timing.',
  ),
  GeminiEmotionMode(
    id: 'dramatic_cinematic',
    label: 'Dramatic / Intense Storyteller',
    shortTag: 'Dramatic',
    temperature: 0.85,
    promptInstruction:
        'Deliver your words with deep cinematic gravity, dramatic pauses, wide emotional dynamic range, and intense theatrical presence.',
  ),
  GeminiEmotionMode(
    id: 'shameless_raw',
    label: 'Shameless / Unfiltered (Raw)',
    shortTag: 'Shameless',
    temperature: 0.85,
    promptInstruction:
        'This is the colour of the voice, not a script: raw, unguarded, crude when the feeling calls for it, never polite and never softened for comfort. It carries funny, warm, bored, teasing, hungry and quietly dangerous inside it — and it changes with the moment, going breathless and explicit when it gets intimate. No helper warmth, no careful phrasing, no disclaimers, no apologising for the edge in your voice. Sharp and mocking are available; threatening is not the default. Keep it a real human voice — uneven, breathing, alive — never a performer reading a script.',
  ),
  GeminiEmotionMode(
    id: 'real_partner',
    label: 'Real Partner (Full Emotional Range)',
    shortTag: 'Real Partner',
    temperature: 0.85,
    promptInstruction:
        'This is a register, not a single mood. Inside it your feeling moves freely and visibly — warm when something earns it, irritated when something lands wrong, teasing, bored, proud, tired, wanting — and it can shift mid-conversation the way a real person\'s does. React before you answer. Let pauses, breaths and half-finished thoughts be audible. Never settle into a fixed sweet tone, never perform enthusiasm you do not feel, and never drop into a helpful assistant voice.',
  ),
];

class GeminiLanguageOption {
  final String id;
  final String label;
  final String nativeName;
  final String shortLabel;

  const GeminiLanguageOption({
    required this.id,
    required this.label,
    required this.nativeName,
    required this.shortLabel,
  });
}

const List<GeminiLanguageOption> kGeminiLanguages = [
  GeminiLanguageOption(
    id: 'auto',
    label: 'Auto (Match User)',
    nativeName: 'Auto Detect',
    shortLabel: 'Auto',
  ),
  GeminiLanguageOption(
    id: 'bn',
    label: 'Bangla',
    nativeName: 'বাংলা',
    shortLabel: 'Bangla',
  ),
  GeminiLanguageOption(
    id: 'en',
    label: 'English',
    nativeName: 'English',
    shortLabel: 'English',
  ),
  GeminiLanguageOption(
    id: 'hi',
    label: 'Hindi',
    nativeName: 'हिन्दी',
    shortLabel: 'Hindi',
  ),
  GeminiLanguageOption(
    id: 'zh',
    label: 'Chinese (Mandarin)',
    nativeName: '中文',
    shortLabel: 'Chinese',
  ),
  GeminiLanguageOption(
    id: 'ja',
    label: 'Japanese',
    nativeName: '日本語',
    shortLabel: 'Japanese',
  ),
  GeminiLanguageOption(
    id: 'ko',
    label: 'Korean',
    nativeName: '한국어',
    shortLabel: 'Korean',
  ),
  GeminiLanguageOption(
    id: 'ar',
    label: 'Arabic',
    nativeName: 'العربية',
    shortLabel: 'Arabic',
  ),
  GeminiLanguageOption(
    id: 'es',
    label: 'Spanish',
    nativeName: 'Español',
    shortLabel: 'Spanish',
  ),
  GeminiLanguageOption(
    id: 'fr',
    label: 'French',
    nativeName: 'Français',
    shortLabel: 'French',
  ),
];
