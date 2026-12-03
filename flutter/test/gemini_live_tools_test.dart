import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_hbb/gemini/models/subagent_provider_config.dart';
import 'package:flutter_hbb/gemini/security/pc_security_guard.dart';
import 'package:flutter_hbb/gemini/services/gemini_pc_tools.dart';
import 'package:flutter_hbb/gemini/services/mcp_client.dart';
import 'package:flutter_hbb/gemini/services/pc_subagent_runner.dart';

void main() {
  test('GeminiPcTools sets BLOCKING and NON_BLOCKING behavior explicitly', () {
    final tools = GeminiPcTools();

    final blockingDecls = tools.buildDeclarations(nonBlocking: false);
    final blockingFns =
        (blockingDecls.first['functionDeclarations'] as List).cast<Map>();
    expect(blockingFns, isNotEmpty);
    for (final fn in blockingFns) {
      expect(fn['behavior'], 'BLOCKING', reason: '${fn['name']} must be BLOCKING');
    }

    final nonBlockingDecls = tools.buildDeclarations(nonBlocking: true);
    final nonBlockingFns =
        (nonBlockingDecls.first['functionDeclarations'] as List).cast<Map>();
    for (final fn in nonBlockingFns) {
      expect(fn['behavior'], 'NON_BLOCKING',
          reason: '${fn['name']} must be NON_BLOCKING');
    }
    expect(blockingFns.any((f) => f['name'] == 'ask_user'), isTrue);
  });

  test('ask_user returns direct clarification prompt without launching apps',
      () async {
    final tools = GeminiPcTools();
    final res = await tools.execute('ask_user', {'question': 'কোন গান শুনবেন?'});
    expect(res, contains('CLARIFICATION_REQUIRED'));
    expect(res, contains('কোন গান শুনবেন?'));
  });

  test('PcSecurityGuard allows harmless window shell commands without confirmation',
      () {
    expect(
      PcSecurityGuard.checkConfirmationRequired(
        toolName: 'run_shell_command',
        args: {
          'command': '(New-Object -ComObject Shell.Application).MinimizeAll()'
        },
      ),
      isNull,
    );
    expect(
      PcSecurityGuard.checkConfirmationRequired(
        toolName: 'run_shell_command',
        args: {'command': 'Remove-Item C:\\temp\\foo.txt'},
      ),
      contains('CONFIRMATION_REQUIRED'),
    );
  });

  test('McpClient keeps all default Cua tools unfiltered', () {
    final client = McpClient();
    final raw = File('assets/cua_tools.json').readAsStringSync();
    final allTools =
        ((jsonDecode(raw) as Map<String, dynamic>)['tools'] as List)
            .cast<Map<String, dynamic>>();

    final keptNames = allTools
        .map((t) => t['name']?.toString() ?? '')
        .where((name) => name.isNotEmpty && !client.ignoredTools.contains(name))
        .toSet();

    expect(client.ignoredTools, isEmpty);
    expect(keptNames.length, equals(allTools.length));

    // Core desktop & browser tools must remain available
    for (final requiredTool in [
      'get_guide',
      'list_windows',
      'get_window_state',
      'launch_app',
      'run_steps',
      'click',
      'move_cursor',
      'set_agent_cursor_theme',
      'set_agent_cursor_badge',
      'type_text',
      'hotkey',
      'get_browser_state',
      'browser_navigate',
      'browser_click',
      'browser_type',
      'browser_dialog',
      'browser_set_input_files',
      'browser_download',
    ]) {
      expect(keptNames, contains(requiredTool));
    }

    // Default unfiltered Cua tools must also remain available
    for (final defaultTool in [
      'start_recording',
      'install_ffmpeg',
      'get_accessibility_tree',
    ]) {
      expect(keptNames, contains(defaultTool));
    }
  });

  test('SubagentProviderConfig & PcSubagentRunner.toOpenAiTools', () {
    const emptyCfg = SubagentProviderConfig();
    expect(emptyCfg.isConfigured, isFalse);

    final validCfg = emptyCfg.copyWith(
      enabled: true,
      baseUrl: 'https://openrouter.ai/api/v1/',
      apiKey: 'sk-test-123',
      model: 'qwen/qwen2.5-vl-72b-instruct:free',
    );
    expect(validCfg.isConfigured, isTrue);
    expect(validCfg.normalizedBaseUrl, 'https://openrouter.ai/api/v1');

    final decls = (GeminiPcTools().buildDeclarations(nonBlocking: false).first[
            'functionDeclarations'] as List)
        .cast<Map<String, dynamic>>();
    final openAiTools = PcSubagentRunner.toOpenAiTools(decls);
    expect(openAiTools, isNotEmpty);
    expect(
      openAiTools.any((t) =>
          (t['function'] as Map)['name'] == 'delegate_complex_pc_task'),
      isFalse,
    );
  });
}
