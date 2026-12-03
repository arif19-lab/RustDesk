import 'dart:convert';
import 'gemini_pc_tools.dart';
import 'subagent_provider_service.dart';

/// Multi-step Observe -> Plan -> Act -> Verify Sub-Agent loop inspired by
/// Agent-S (Worker + Grounding), powered by the user's third-party provider.
class PcSubagentRunner {
  static const int _maxSteps = 16;
  static final Set<String> _compactModels = {};

  static const String _systemPrompt = '''
You are the PC Execution Sub-Agent for Kyura AI.
You receive a complex desktop/browser goal from the voice assistant and must complete it reliably using the provided OS/browser tools.

Rules:
1. OBSERVE NARROWLY & USE CUA TOOLS ONLY: Start with `list_windows` or `get_window_state` (prefer `tree_format: "markdown"` and `query: "<name>"`). Target UI controls by verified `element_token` from the CURRENT snapshot (never reuse an old `[N]` index if the tree changed/reindexed) or by `{role, name}` in `run_steps`. NEVER guess `(x, y)` coordinates for buttons/menus, and NEVER use `run_shell_command`/pyautogui/SendKeys for GUI clicks or keys. Only use `(x, y)` for canvas/surface regions missing from the UI tree, and verify from the screenshot that `(x, y)` stays inside the active canvas/workspace (or maximize the window first) rather than clipping into toolbars.
2. BATCH WITH `run_steps`: Prefer `run_steps` with `observe: {include_screenshot: true}` (or `observe: {}` for non-visual forms) to batch known actions in one turn. Avoid `run_script` unless you know the exact sandbox API (`cua` methods); `run_steps` is safer and faster.
3. VERIFY VISUALLY BEFORE CLAIMING DONE: `Sent, effect not verified` / `steps ok` only means input was dispatched, NOT that the UI/canvas changed as intended. Critically inspect the returned screenshot — if the expected visual result is missing or wrong, diagnose why and retry instead of claiming completion.
4. CONCISE REPORT: When visually verified complete (or clearly blocked), stop calling tools and return a short factual summary.
''';

  static const Set<String> _subagentCoreTools = {
    'list_apps',
    'list_windows',
    'launch_app',
    'bring_to_front',
    'get_window_state',
    'verify_state',
    'run_steps',
    'run_script',
    'click',
    'double_click',
    'right_click',
    'drag',
    'scroll',
    'set_value',
    'invoke_menu',
    'press_key',
    'type_text',
    'hotkey',
    'get_browser_state',
    'browser_navigate',
    'browser_click',
    'browser_type',
    'run_shell_command',
  };

  /// Converts Gemini-style function declarations into OpenAI `tools` format.
  /// When [compact] is true (e.g. Groq free tier 8k TPM), keeps only core tools
  /// and shortens descriptions aggressively; otherwise keeps full toolset with
  /// bounded descriptions to avoid per-minute token rate limits (HTTP 429).
  static List<Map<String, dynamic>> toOpenAiTools(
    List<Map<String, dynamic>> geminiDecls, {
    bool compact = false,
  }) {
    final out = <Map<String, dynamic>>[];
    for (final d in geminiDecls) {
      final name = d['name']?.toString() ?? '';
      if (name.isEmpty || name == 'delegate_complex_pc_task' || name == 'ask_user') {
        continue;
      }
      if (compact && !_subagentCoreTools.contains(name)) continue;
      final params = d['parameters'];
      var desc = d['description']?.toString().replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
      if (compact && desc.length > 160) {
        desc = '${desc.substring(0, 157)}...';
      }
      out.add({
        'type': 'function',
        'function': {
          'name': name,
          'description': desc,
          'parameters': params is Map<String, dynamic>
              ? _normalizeSchema(params, compact: compact)
              : {'type': 'object', 'properties': <String, dynamic>{}},
        },
      });
    }
    return out;
  }

  static Map<String, dynamic> _normalizeSchema(
    Map<String, dynamic> schema, {
    required bool compact,
  }) {
    final out = <String, dynamic>{};
    schema.forEach((k, v) {
      if (k == 'description' && v is String) {
        final s = v.replaceAll(RegExp(r'\s+'), ' ').trim();
        out[k] = (compact && s.length > 80) ? '${s.substring(0, 77)}...' : s;
      } else if (k == 'type' && v is String) {
        out[k] = v.toLowerCase();
      } else if (v is Map<String, dynamic>) {
        out[k] = _normalizeSchema(v, compact: compact);
      } else if (v is List) {
        out[k] = v
            .map((e) => e is Map<String, dynamic>
                ? _normalizeSchema(e, compact: compact)
                : e)
            .toList();
      } else {
        out[k] = v;
      }
    });
    return out;
  }

  /// Drops older inline screenshot messages so context never bloats across steps.
  static void _pruneOldScreenshots(List<Map<String, dynamic>> messages) {
    final imageMsgIndices = <int>[];
    for (var i = 0; i < messages.length; i++) {
      final c = messages[i]['content'];
      if (c is List) {
        imageMsgIndices.add(i);
      }
    }
    // Keep only the latest screenshot message.
    for (var i = 0; i < imageMsgIndices.length - 1; i++) {
      messages[imageMsgIndices[i]]['content'] =
          '[Earlier screenshot pruned to keep context compact]';
    }
  }

  static Future<String> runTask({
    required String goal,
    String? context,
    String? driverInstructions,
    required List<Map<String, dynamic>> availableToolDecls,
    required Future<String> Function(String name, Map<String, dynamic> args)
        executeTool,
    void Function(String tag, String msg, {bool isError})? log,
  }) async {
    final svc = SubagentProviderService.instance;
    final cfg = svc.activeConfig;
    if (!cfg.isConfigured) {
      return 'Sub-Agent is not configured. Ask the user to configure it in Settings -> Add Sub-Agent.';
    }

    final modelKey = '${cfg.normalizedBaseUrl}::${cfg.model.trim()}';
    var useCompact = _compactModels.contains(modelKey);
    var tools = toOpenAiTools(availableToolDecls, compact: useCompact);
    final hasDriverDocs = !useCompact &&
        driverInstructions != null &&
        driverInstructions.trim().isNotEmpty;
    var trimmedDocs = (driverInstructions ?? '').trim();
    if (trimmedDocs.startsWith('---')) {
      final endFm = trimmedDocs.indexOf('\n---', 3);
      if (endFm != -1) {
        trimmedDocs = trimmedDocs.substring(endFm + 4).trim();
      }
    }
    if (trimmedDocs.length > 3500) {
      trimmedDocs = trimmedDocs.substring(0, 3500);
    }
    final systemContent = hasDriverDocs
        ? '$_systemPrompt\n\n### Official Cua Driver Reference\n$trimmedDocs'
        : _systemPrompt;
    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemContent},
      {
        'role': 'user',
        'content': context != null && context.trim().isNotEmpty
            ? 'Goal: $goal\nContext: $context'
            : 'Goal: $goal',
      },
    ];

    log?.call('SUBAGENT',
        'Starting "${goal.length > 60 ? '${goal.substring(0, 60)}...' : goal}" via ${cfg.model}');

    var visionSupported = true;
    var planNudges = 0;
    var hasSubstantiveAction = false;
    final recentCallSigs = <String>[];
    for (var step = 0; step < _maxSteps; step++) {
      _pruneOldScreenshots(messages);

      Map<String, dynamic> resp;
      try {
        try {
          resp = await svc.chatCompletion(messages: messages, tools: tools);
        } catch (e) {
          final errStr = e.toString().toLowerCase();
          if (visionSupported &&
              (errStr.contains('image') ||
                  errStr.contains('vision') ||
                  errStr.contains('multimodal') ||
                  errStr.contains('content must be a string'))) {
            visionSupported = false;
            for (final m in messages) {
              if (m['content'] is List) {
                m['content'] =
                    '[Screenshot omitted — model is text-only; rely on UI element text]';
              }
            }
            log?.call('SUBAGENT',
                'Model is text-only; retrying with UI tree text only');
            resp = await svc.chatCompletion(messages: messages, tools: tools);
          } else if (!useCompact &&
              (errStr.contains('413') ||
                  errStr.contains('too large') ||
                  errStr.contains('rate_limit_exceeded'))) {
            useCompact = true;
            _compactModels.add(modelKey);
            tools = toOpenAiTools(availableToolDecls, compact: true);
            log?.call(
                'SUBAGENT', 'Token limit hit — switching to compact tools');
            resp = await svc.chatCompletion(messages: messages, tools: tools);
          } else {
            rethrow;
          }
        }
      } catch (e) {
        final errStr = e.toString().toLowerCase();
        final isRateLimit = errStr.contains('429') ||
            errStr.contains('rate_limit') ||
            errStr.contains('per-min');
        final isTransient = isRateLimit ||
            errStr.contains('503') ||
            errStr.contains('502') ||
            errStr.contains('504') ||
            errStr.contains('unavailable');
        if (isTransient) {
          svc.bypassedUntil = DateTime.now()
              .add(Duration(seconds: isRateLimit ? 65 : 25));
        } else {
          svc.sessionBypassed = true;
        }
        log?.call(
          'SUBAGENT',
          isRateLimit
              ? 'Rate limit hit (cooldown 65s) — switching to direct tools'
              : 'Provider failed ($e) — switching back to direct tools',
          isError: true,
        );
        return isRateLimit
            ? 'Sub-Agent hit rate limit (HTTP 429) on ${cfg.model}. Switched back to direct tools — tell the user the exact 429 rate-limit reason and retry if needed.'
            : 'Sub-Agent provider error on ${cfg.model}: $e. Switched back to direct tools — tell the user the exact reason.';
      }
      final choices = resp['choices'];
      if (choices is! List || choices.isEmpty) {
        return 'Sub-Agent error: empty response from provider.';
      }
      final msg = choices.first['message'];
      if (msg is! Map<String, dynamic>) {
        return 'Sub-Agent error: invalid message payload.';
      }

      messages.add(msg);
      final toolCalls = msg['tool_calls'];
      if (toolCalls is! List || toolCalls.isEmpty) {
        final text = msg['content']?.toString().trim() ?? '';
        final looksLikePlan = RegExp(
          r"\b(now i'll|now i will|let me|i will now|i'll now|next step|plan the|first, i'll|start drawing|i'll start)\b",
          caseSensitive: false,
        ).hasMatch(text);
        if ((looksLikePlan || !hasSubstantiveAction) &&
            planNudges < 3 &&
            step < _maxSteps - 1) {
          planNudges++;
          log?.call('SUBAGENT',
              'Narrated plan without tool call — nudging execution ($planNudges/3)');
          messages.add({
            'role': 'user',
            'content':
                'Do NOT stop to narrate your plan or describe what you will do next. Immediately execute the required tool calls (`click`, `press_key`, `drag`, `run_steps`, etc.) to perform the task and visually verify it on screen.',
          });
          continue;
        }
        log?.call('SUBAGENT', 'Completed in ${step + 1} step(s)');
        return text.isNotEmpty ? text : 'Sub-Agent finished task.';
      }

      final pendingImages = <Map<String, String>>[];
      for (final tc in toolCalls) {
        if (tc is! Map<String, dynamic>) continue;
        final tcId = tc['id']?.toString() ?? 'call_${step}_0';
        final fn = tc['function'];
        if (fn is! Map<String, dynamic>) continue;
        final name = fn['name']?.toString() ?? '';
        Map<String, dynamic> args = {};
        final rawArgs = fn['arguments'];
        if (rawArgs is String && rawArgs.trim().isNotEmpty) {
          try {
            final parsed = jsonDecode(rawArgs);
            if (parsed is Map<String, dynamic>) args = parsed;
          } catch (_) {}
        } else if (rawArgs is Map<String, dynamic>) {
          args = rawArgs;
        }

        if (name == 'drag' ||
            name == 'type_text' ||
            name == 'hotkey' ||
            name == 'press_key' ||
            name == 'run_steps' ||
            name == 'run_script' ||
            name == 'run_shell_command' ||
            name == 'browser_click' ||
            name == 'browser_navigate') {
          hasSubstantiveAction = true;
        }

        final callSig = '$name:${jsonEncode(args)}';
        if (recentCallSigs.contains(callSig)) {
          log?.call('SUBAGENT', 'Blocked repeat $name (step ${step + 1})');
          messages.add({
            'role': 'tool',
            'tool_call_id': tcId,
            'content':
                'STOP REPEATING "$name" with identical arguments. That element/action already ran without changing state. Call bring_to_front({pid, window_id}), inspect a fresh screenshot, or try a different button / drag coordinates.',
          });
          continue;
        }
        recentCallSigs.add(callSig);
        if (recentCallSigs.length > 4) {
          recentCallSigs.removeAt(0);
        }

        log?.call('SUBAGENT', 'Step ${step + 1}: $name($args)');
        var result = await executeTool(name, args);
        var imageCount = 0;
        if (result.startsWith(GeminiPcTools.mcpMediaPrefix)) {
          try {
            final payload = jsonDecode(
                    result.substring(GeminiPcTools.mcpMediaPrefix.length))
                as Map<String, dynamic>;
            final images = (payload['images'] as List?) ?? const [];
            for (final im in images) {
              if (im is! Map) continue;
              final b64 = (im['data']?.toString() ?? '').trim();
              final mime = im['mimeType']?.toString() ?? 'image/png';
              if (b64.isNotEmpty) {
                pendingImages.add({'mime': mime, 'data': b64});
                imageCount++;
              }
            }
            result = payload['text']?.toString() ?? 'Observed screen.';
          } catch (e) {
            result = 'Media parse error: $e';
          }
        }
        final preview = result.replaceAll(RegExp(r'\s+'), ' ').trim();
        final prefix = imageCount > 0 ? '[img x$imageCount] ' : '';
        log?.call(
          'SUBAGENT',
          'Step ${step + 1} <- $prefix${preview.length > 160 ? '${preview.substring(0, 160)}...' : preview}',
          isError: result.startsWith('ERROR:') ||
              result.contains('rejected') ||
              result.contains('foreground_unavailable') ||
              result.contains('failed'),
        );

        final maxToolChars =
            cfg.presetId == 'gemini' ? 18000 : (useCompact ? 2800 : 8000);
        if (result.length > maxToolChars) {
          result = '${result.substring(0, maxToolChars)}\n... [truncated]';
        }

        messages.add({
          'role': 'tool',
          'tool_call_id': tcId,
          'content': result,
        });
      }

      if (visionSupported && pendingImages.isNotEmpty) {
        final latest = pendingImages.last;
        messages.add({
          'role': 'user',
          'content': [
            {
              'type': 'text',
              'text': 'Latest screen observation from the tool above:'
            },
            {
              'type': 'image_url',
              'image_url': {
                'url': 'data:${latest['mime']};base64,${latest['data']}'
              },
            },
          ],
        });
      }
    }

    log?.call('SUBAGENT', 'Reached max steps ($_maxSteps)', isError: true);
    return 'Sub-Agent reached the maximum step limit ($_maxSteps) before confirming full completion.';
  }
}
