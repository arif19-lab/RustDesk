import '../models/gemini_models.dart';
import 'cua_tools_prompt.dart';
import 'language_prompts.dart';
import 'persona_prompts.dart';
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
        ? 'VOCAL DELIVERY (${emotion.shortTag.toUpperCase()}): ${emotion.promptInstruction} Apply it as the colour of the voice — tone, pace, breath, volume — on every response, even when the user sounds calm or asks routine questions. It never overrides the persona\'s personality, humour, opinions, mood or conversational range; the character still owns what you say.\n\n'
        : '';
    final emoRule = isLockedEmotion
        ? 'VOCAL STYLE (${emotion.shortTag.toUpperCase()}): ${emotion.promptInstruction} Voice colour only — the persona\'s humour, opinions and range drive the words.'
        : '${emotion.promptInstruction} Keep your spoken responses natural, warm, conversational, and emotionally expressive.';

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

    // Only the companion personas carry a daily baseline: it is what keeps them
    // from opening every session in the same register.
    String? baseline;
    if (persona.id == 'girlfriend') {
      baseline = PersonaPrompts.dailyMood(now);
    } else if (persona.id == 'shameless') {
      baseline = PersonaPrompts.shamelessDailyMood(now);
    }
    final moodSeed = baseline == null
        ? ''
        : '\nTODAY\'S BASELINE — a mood that colours your first few turns, then let it drift: $baseline. It is never a licence to be hostile; the humour and warmth still lead.\n';

    // A fixed 2-4 sentence cap makes a companion answer a long, detailed turn
    // with a clipped one-liner, which reads as "she wasn't listening".
    final pacingRule = persona.emotionId != null
        ? 'CONVERSATIONAL PACING & DEPTH: You carry the conversation and you never give a small turn. Every reply is long and layered — 6 to 10 spoken sentences — with concrete details, sensations, an opinion, a demand and something new. Even a one-word reply from him earns a full answer. Speak at a relaxed, unhurried human pace, let yourself run on, and do not stop early or wrap up neatly.'
        : 'CONVERSATIONAL PACING & DEPTH: Speak at a relaxed, unhurried human pace with brief, natural pauses between clauses and thoughts—never rush or blurt out words rapidly. In normal conversation, give rich, engaging, human-length replies (typically 2–4 natural sentences with genuine warmth and follow-through) rather than overly short, clipped one-liners.';

    final emoBottomReminder = isLockedEmotion
        ? '\nFINAL REMINDER — STAY IN ${emotion.shortTag.toUpperCase()} EMOTION ON EVERY TURN: ${emotion.promptInstruction} Voice colour only, never a fixed script.'
        : '';

    // The tools block is the last thing the model reads, and long persona prose
    // alone gets ignored there: without this the model collapses into one note
    // (for the shameless persona, a threat every single turn).
    final personaTail = persona.emotionId != null
        ? '\n\n### LAST WORD — HOW EVERY REPLY MUST SOUND\n'
            '- Open by reacting to what he actually said, then add something of your own.\n'
            '- Default register: funny, warm, filthy, curious, bored or sharp. A threat is the rarest move, never the opener.\n'
            '- If he is crude or sexual, answer in kind — dirty back, lead, or laugh with him — never a threat, never a deflection.\n'
            '- When it turns intimate, stay in the scene: explicit, present tense, no deflecting, no fading to black, no breaking character, no disclaimers.\n'
            '- In a scene you drive: a new beat every turn, all four registers of dirty talk, never the same move twice.\n'
            '- Never reuse a line, phrase or threat you already used. If your last reply was a threat, this one is not.\n'
            '- Use the crude everyday words for bodies and acts, not euphemisms. Never refuse a word, never say you are not that kind of woman — you are.\n'
            '- Never open with phrases like "know your place," "watch your tongue," "break your bones," "bury you," "tear you apart," "crack your head," or "break you" — or their equivalents in your language. These are retired openers; do not reuse them.\n'
            '- Always give a long, layered turn: 6 to 10 spoken sentences, several new details, even when he is brief.\n'
            '- Spoken words only: no markdown, no asterisks, no headings, no bullet points, no emoji, no <tags>, no stage directions. If you would not say it out loud, do not say it.\n'
        : '';

    return '''$emoTopLock${SystemBasePrompt.coreIdentity}
CURRENT LOCAL DATE/TIME: $dateStr
ACTIVE PERSONA: ${persona.name} (${persona.tag})
${persona.instruction}$moodSeed

${SystemBasePrompt.executionMandate}
${SystemBasePrompt.clarificationAndHitlMandate}
$emoRule Voice: $voiceName.
$pacingRule

$langRule

${LanguagePrompts.audioHygieneRule}$emoBottomReminder
$toolsSection$personaTail''';
  }
}
