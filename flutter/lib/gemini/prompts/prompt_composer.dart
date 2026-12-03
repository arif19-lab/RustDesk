import '../models/gemini_models.dart';
import 'cua_tools_prompt.dart';
import 'language_prompts.dart';
import 'system_base_prompt.dart';

/// Central Prompt Composer that assembles all modular prompt layers into the
/// final system instruction for Gemini Live.
abstract class GeminiPromptComposer {
  static String buildSystemInstruction({
    required GeminiPersona persona,
    required GeminiEmotionMode emotion,
    required String voiceName,
    required String languageId,
    required GeminiLanguageOption activeLanguage,
    required bool enablePcTools,
    String? mcpDriverInstructions,
  }) {
    final isLockedEmotion = emotion.id != 'auto_affective';
    final emoTopLock = isLockedEmotion
        ? 'MANDATORY VOCAL EMOTION LOCK (${emotion.shortTag.toUpperCase()}): ${emotion.promptInstruction} This vocal emotion OVERRIDES the persona\'s default calm, sweet, or neutral delivery on EVERY single response, even if the user sounds calm or asks routine questions. NEVER revert to a neutral voice.\n\n'
        : '';
    final emoRule = isLockedEmotion
        ? 'MANDATORY VOCAL STYLE FOR EVERY RESPONSE (${emotion.shortTag.toUpperCase()} — NEVER REVERT TO NORMAL VOICE): ${emotion.promptInstruction}'
        : '${emotion.promptInstruction} Keep your spoken responses natural, direct, conversational, and emotionally expressive. Speak at a relaxed, unhurried human pace with natural phrasing — never rush or sound robotic.';

    final langRule = LanguagePrompts.buildLanguageRule(
      isAuto: languageId == 'auto',
      activeLanguageLabel: activeLanguage.label,
      activeLanguageNativeName: activeLanguage.nativeName,
    );

    final toolsSection = enablePcTools
        ? CuaToolsPrompt.build(mcpDriverSpecification: mcpDriverInstructions)
        : '';

    final now = DateTime.now().toLocal();
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    final emoBottomReminder = isLockedEmotion
        ? '\nFINAL REMINDER — STAY IN ${emotion.shortTag.toUpperCase()} EMOTION ON EVERY TURN: ${emotion.promptInstruction}'
        : '';

    return '''$emoTopLock${SystemBasePrompt.coreIdentity}
CURRENT LOCAL DATE/TIME: $dateStr
ACTIVE PERSONA: ${persona.name} (${persona.tag})
${persona.instruction}

${SystemBasePrompt.executionMandate}
${SystemBasePrompt.clarificationAndHitlMandate}
$emoRule Voice: $voiceName.

$langRule

${LanguagePrompts.audioHygieneRule}$emoBottomReminder
$toolsSection''';
  }
}
