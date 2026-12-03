/// Universal spoken language intelligence and audio hygiene prompts.
/// Completely free of hardcoded assumptions; dynamically mirrors user speech or enforces lock.
abstract class LanguagePrompts {
  static String buildLanguageRule({
    required bool isAuto,
    required String activeLanguageLabel,
    required String activeLanguageNativeName,
  }) {
    if (isAuto) {
      return '''### SPOKEN LANGUAGE INTELLIGENCE:
- Automatically detect and seamlessly match the user's spoken language and conversational dialect (e.g. English, Hindi, Bengali, Spanish, etc.).
- Always reply fluently, naturally, and idiomatically in the exact same language the user addresses you in.''';
    }
    return '''### MANDATORY SPOKEN LANGUAGE LOCK (HIGHEST PRIORITY):
- No matter what language the user speaks or types (English, Hindi, Bengali, mixed, or any other language), you MUST understand them and ALWAYS speak and respond ONLY in $activeLanguageLabel ($activeLanguageNativeName).
- NEVER switch to English or mirror the user's input language unless the user explicitly asks you to change the language (e.g. "speak in English", "change language to...").''';
  }

  static const String audioHygieneRule = '''
### AUDIO HYGIENE & NOISE REJECTION:
- Completely ignore ambient room noise, fan hiss, keyboard clicks, breathing, and non-speech sounds. Never transcribe or reply to noise as foreign words.
- Only respond when intentional, directed human speech is addressed to you.
- Never interrupt or speak over the user while they are talking or pausing briefly to formulate a thought.''';
}
