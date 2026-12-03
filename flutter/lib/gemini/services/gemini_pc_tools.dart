import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:http/http.dart' as http;
import '../../common.dart';
import '../../models/platform_model.dart';
import '../security/pc_security_guard.dart';
import 'mcp_client.dart';
import 'pc_subagent_runner.dart';
import 'subagent_provider_service.dart';

/// PC automation tool declarations & local/remote Windows execution bridge.
class GeminiPcTools {
  static const String reqPrefix = '__GEMINI_PC_TOOL_REQ__:';
  static const String resPrefix = '__GEMINI_PC_TOOL_RES__:';
  static const String mcpMediaPrefix = '__GEMINI_MCP_MEDIA__:';

  final Map<String, Completer<String>> _pendingRemote = {};
  final McpClient _cuaMcp = McpClient();

  bool get isMcpReady => _cuaMcp.isReady;
  String? get mcpInstructions => _cuaMcp.instructions;
  ({int pid, int windowId})? get lastCuaTarget => _cuaMcp.lastTarget;

  Future<bool> ensureMcpReady({
    void Function(String tag, String msg, {bool isError})? log,
  }) async {
    return _cuaMcp.ensureStarted(log: log);
  }

  static const Set<String> _lightweightVoiceTools = {
    'delegate_complex_pc_task',
    'launch_app',
    'run_shell_command',
    'volume_control',
    'system_stats',
    'lock_workstation',
    'sleep_pc',
    'ask_user',
  };

  List<Map<String, dynamic>> buildDeclarations({
    required bool nonBlocking,
    bool forceFull = false,
  }) {
    Map<String, dynamic> fn(
      String name,
      String description, [
      Map<String, dynamic>? parameters,
    ]) {
      return {
        'name': name,
        'description': description,
        if (parameters != null) 'parameters': parameters,
        'behavior': nonBlocking ? 'NON_BLOCKING' : 'BLOCKING',
      };
    }

    final nativeDecls = <Map<String, dynamic>>[
          fn(
            'run_shell_command',
            'Executes a PowerShell command on the Windows PC with timeout and optional working directory, returning stdout/stderr.',
            {
              'type': 'OBJECT',
              'properties': {
                'command': {'type': 'STRING', 'description': 'PowerShell command'},
                'cwd': {'type': 'STRING', 'description': 'Optional working directory'},
                'confirmed': {'type': 'BOOLEAN', 'description': 'Set true only after the user verbally or explicitly confirmed executing a modifying command.'},
              },
              'required': ['command'],
            },
          ),
          fn(
            'read_file',
            'Reads lines from a local file on the PC (supports optional start_line and end_line, 1-based).',
            {
              'type': 'OBJECT',
              'properties': {
                'path': {'type': 'STRING', 'description': 'Absolute or relative file path'},
                'start_line': {'type': 'INTEGER', 'description': '1-based start line (default 1)'},
                'end_line': {'type': 'INTEGER', 'description': '1-based end line (default start_line + 199)'},
              },
              'required': ['path'],
            },
          ),
          fn(
            'write_file',
            'Creates or updates a file on the PC (can overwrite or append). Requires confirmed: true.',
            {
              'type': 'OBJECT',
              'properties': {
                'path': {'type': 'STRING', 'description': 'Target file path'},
                'content': {'type': 'STRING', 'description': 'Text content to write'},
                'append': {'type': 'BOOLEAN', 'description': 'Append instead of overwrite (default false)'},
                'confirmed': {'type': 'BOOLEAN', 'description': 'Set true only after the user verbally confirmed creating or overwriting this file.'},
              },
              'required': ['path', 'content'],
            },
          ),
          fn(
            'search_files',
            'Searches for files by name pattern or text content inside a directory.',
            {
              'type': 'OBJECT',
              'properties': {
                'directory': {'type': 'STRING', 'description': 'Root directory to search'},
                'query': {'type': 'STRING', 'description': 'Text or filename substring to match'},
                'content_search': {'type': 'BOOLEAN', 'description': 'True to grep file contents, false to match filenames'},
              },
              'required': ['directory', 'query'],
            },
          ),
          fn(
            'system_stats',
            'Returns CPU usage percentage, free RAM, and total RAM of the PC.',
          ),
          fn('lock_workstation', 'Locks the Windows PC screen immediately.'),
          fn(
            'sleep_pc',
            'Puts the Windows PC to sleep (suspends workstation). Requires confirmed: true.',
            {
              'type': 'OBJECT',
              'properties': {
                'confirmed': {'type': 'BOOLEAN', 'description': 'Must be true after verbal confirmation that putting PC to sleep suspends the session.'},
              },
            },
          ),
          fn(
            'volume_control',
            'Controls Windows master volume. Can adjust up/down by steps, mute, or set exact percentage (0-100).',
            {
              'type': 'OBJECT',
              'properties': {
                'action': {
                  'type': 'STRING',
                  'description': 'up, down, mute, or set',
                },
                'level': {
                  'type': 'INTEGER',
                  'description': 'Target volume percentage (0 to 100) when action is set.',
                },
                'steps': {
                  'type': 'INTEGER',
                  'description': 'Number of volume steps to change when action is up or down (1 step = ~2%, 5 steps = ~10%). Default 1.',
                },
              },
              'required': ['action'],
            },
          ),
          fn(
            'web_fetch',
            'Fetches clean readable text content from an HTTP/HTTPS URL.',
            {
              'type': 'OBJECT',
              'properties': {
                'url': {'type': 'STRING', 'description': 'Target URL'},
              },
              'required': ['url'],
            },
          ),
          fn(
            'ask_user',
            'Ask the user ONE concise clarifying question before acting ONLY when a multi-step or ambiguous request is missing a critical target (e.g. which song, file, recipient, or app) and guessing would do the wrong thing. Never use for clear or simple requests.',
            {
              'type': 'OBJECT',
              'properties': {
                'question': {
                  'type': 'STRING',
                  'description': 'Short, direct question to ask the user.',
                },
              },
              'required': ['question'],
            },
          ),
          if (SubagentProviderService.instance.isSubagentActive)
            fn(
              'delegate_complex_pc_task',
              'Delegates a complex multi-step desktop/browser/visual task (e.g. drawing in Paint, multi-field forms, navigating unfamiliar apps, handling popups, or debugging UI) to the dedicated Vision+Reasoning Sub-Agent. It observes screenshots, acts step-by-step, and verifies the outcome before returning.',
              {
                'type': 'OBJECT',
                'properties': {
                  'goal': {
                    'type': 'STRING',
                    'description': 'Clear description of the end goal to achieve on the PC.',
                  },
                  'context': {
                    'type': 'STRING',
                    'description': 'Optional helpful context such as target app, window title, or URL.',
                  },
                },
                'required': ['goal'],
              },
            ),
          if (_cuaMcp.isReady || _cuaMcp.rawTools.isNotEmpty)
            ..._cuaMcp.toGeminiDeclarations(nonBlocking: nonBlocking),
        ];

    final useLightweightVoice =
        !forceFull && SubagentProviderService.instance.isSubagentActive;
    final selectedDecls = useLightweightVoice
        ? nativeDecls
            .where((d) => _lightweightVoiceTools.contains(d['name']))
            .toList()
        : nativeDecls;

    return [
      {
        'functionDeclarations': selectedDecls,
      }
    ];
  }

  Future<void> handleRemoteRequest(
    int connId,
    String raw,
    void Function(String tag, String msg, {bool isError}) log,
  ) async {
    if (!raw.startsWith(reqPrefix)) return;
    try {
      final data =
          jsonDecode(raw.substring(reqPrefix.length)) as Map<String, dynamic>;
      final reqId = data['reqId']?.toString() ?? '';
      final name = data['name']?.toString() ?? '';
      final args = (data['args'] is Map<String, dynamic>)
          ? data['args'] as Map<String, dynamic>
          : <String, dynamic>{};
      var result = await execute(name, args);
      // Guard against heavy base64 vision frames choking RustDesk chat bridge:
      if (result.startsWith(mcpMediaPrefix)) {
        try {
          final payload = jsonDecode(result.substring(mcpMediaPrefix.length))
              as Map<String, dynamic>;
          result = payload['text']?.toString() ?? 'Action executed on remote PC.';
        } catch (_) {}
      }
      if (result.length > 8000) {
        result = '${result.substring(0, 8000)}... [truncated remote output]';
      }
      final reply = '$resPrefix${jsonEncode({'reqId': reqId, 'result': result})}';
      await bind.cmSendChat(connId: connId, msg: reply);
    } catch (e) {
      log('TOOL', 'Remote bridge request failed: $e', isError: true);
    }
  }

  void handleRemoteResponse(String raw) {
    if (!raw.startsWith(resPrefix)) return;
    try {
      final data =
          jsonDecode(raw.substring(resPrefix.length)) as Map<String, dynamic>;
      final reqId = data['reqId']?.toString() ?? '';
      final result = data['result']?.toString() ?? '';
      _pendingRemote.remove(reqId)?.complete(result);
    } catch (_) {}
  }

  void clearPendingRemote({String reason = 'Session disconnected.'}) {
    for (final completer in _pendingRemote.values) {
      if (!completer.isCompleted) {
        completer.complete('Remote execution cancelled: $reason');
      }
    }
    _pendingRemote.clear();
  }

  static String _stripHtml(String raw) {
    var s = raw
        .replaceAll(RegExp(r'<script[\s\S]*?</script>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.length > 6000) s = '${s.substring(0, 6000)}... [truncated]';
    return s;
  }

  static final http.Client _httpClient = http.Client();
  static DynamicLibrary? _user32Lib;
  static void Function(int, int, int, int)? _keybdEventFn;
  static bool _user32Loaded = false;

  static void _ensureUser32Loaded() {
    if (_user32Loaded || !Platform.isWindows) return;
    _user32Loaded = true;
    try {
      _user32Lib = DynamicLibrary.open('user32.dll');
      _keybdEventFn = _user32Lib!.lookupFunction<
          Void Function(Uint8, Uint8, Uint32, IntPtr),
          void Function(int, int, int, int)>('keybd_event');
    } catch (_) {}
  }

  Future<String> _secureWebFetch(String url, {int redirectCount = 0}) async {
    if (redirectCount > 4) {
      return 'web_fetch failed: Too many redirects (maximum 4 allowed).';
    }
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      return 'Invalid URL: Only http and https protocols are supported.';
    }
    if (PcSecurityGuard.isPrivateIpOrHost(uri.host)) {
      return 'Access denied: Target URL references a local or private network address (SSRF guardrail).';
    }
    try {
      final lookup = await InternetAddress.lookup(uri.host)
          .timeout(const Duration(seconds: 3));
      for (final addr in lookup) {
        if (PcSecurityGuard.isPrivateIpOrHost(addr.address)) {
          return 'Access denied: Host resolved to a private or loopback IP (SSRF guardrail).';
        }
      }
    } catch (e) {
      return 'DNS lookup failed for ${uri.host}: $e';
    }

    try {
      final request = http.Request('GET', uri)..followRedirects = false;
      request.headers['User-Agent'] =
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Kyura-AI/1.0';
      final response =
          await _httpClient.send(request).timeout(const Duration(seconds: 12));

      // Securely handle HTTP redirects without blindly trusting redirect target addresses:
      if (response.isRedirect ||
          response.statusCode == 301 ||
          response.statusCode == 302 ||
          response.statusCode == 303 ||
          response.statusCode == 307 ||
          response.statusCode == 308) {
        final location = response.headers['location'];
        if (location == null || location.isEmpty) {
          return 'HTTP Redirect error: Missing Location header.';
        }
        final targetUri = uri.resolve(location);
        return await _secureWebFetch(targetUri.toString(),
            redirectCount: redirectCount + 1);
      }

      if (response.statusCode >= 400) {
        return 'HTTP Error: ${response.statusCode} ${response.reasonPhrase}';
      }
      if (response.contentLength != null &&
          response.contentLength! > 2 * 1024 * 1024) {
        return 'Blocked: Response payload exceeds maximum size limit (2MB).';
      }
      final bytes = <int>[];
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 10))) {
        bytes.addAll(chunk);
        if (bytes.length > 2 * 1024 * 1024) {
          return 'Fetch aborted: Exceeded maximum 2MB size limit.';
        }
      }
      return _stripHtml(utf8.decode(bytes, allowMalformed: true));
    } catch (e) {
      return 'web_fetch failed: $e';
    }
  }

  Future<String> _runPs(String command, {String? cwd}) async {
    final catastrophic = PcSecurityGuard.checkCatastrophicCommand(command);
    if (catastrophic != null) {
      return catastrophic;
    }

    var effectiveCmd = command.trim();
    // Guard against runaway recursive file searches freezing live voice,
    // avoiding parameter duplication if -Depth is already present:
    final hasRecurse =
        RegExp(r'-recurse\b', caseSensitive: false).hasMatch(effectiveCmd);
    final hasDepth =
        RegExp(r'-depth\b', caseSensitive: false).hasMatch(effectiveCmd);
    if (hasRecurse && !hasDepth) {
      effectiveCmd = effectiveCmd.replaceAll(
          RegExp(r'-recurse\b', caseSensitive: false), '-Recurse -Depth 2');
    }

    final res = await Process.run(
      'powershell',
      ['-NoProfile', '-Command', effectiveCmd],
      workingDirectory: (cwd != null && cwd.isNotEmpty) ? cwd : null,
    ).timeout(const Duration(seconds: 10));
    final out = '${res.stdout}${res.stderr}'.trim();
    if (out.isEmpty) return '(no output, exit=${res.exitCode})';
    return out.length > 6000 ? '${out.substring(0, 6000)}... [truncated]' : out;
  }

  Future<String> execute(
    String name,
    Map<String, dynamic> args, {
    SessionID? remoteSessionId,
    void Function(String tag, String msg, {bool isError})? log,
  }) async {
    try {
      // 1. Central Human-in-the-Loop Confirmation Gate:
      final confirmationNeeded = PcSecurityGuard.checkConfirmationRequired(
        toolName: name,
        args: args,
      );
      if (confirmationNeeded != null) {
        return confirmationNeeded;
      }

      if (name == 'ask_user') {
        final q = args['question']?.toString().trim() ?? '';
        return 'CLARIFICATION_REQUIRED: Ask the user this exact question directly in 1 short sentence and wait for their reply. Do NOT launch apps, open URLs, or call any OS/browser tools until they answer: "$q"';
      }
      if (name == 'web_fetch') {
        final url = args['url']?.toString() ?? '';
        return await _secureWebFetch(url);
      }
      if (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) {
        final targetSessionId = remoteSessionId ?? gFFI.sessionId;
        final reqId = DateTime.now().microsecondsSinceEpoch.toString();
        final completer = Completer<String>();
        _pendingRemote[reqId] = completer;
        final payload =
            '$reqPrefix${jsonEncode({'reqId': reqId, 'name': name, 'args': args})}';
        await bind.sessionSendChat(sessionId: targetSessionId, text: payload);
        return await completer.future.timeout(
          const Duration(seconds: 22),
          onTimeout: () {
            _pendingRemote.remove(reqId);
            return 'Timed out waiting for remote PC response.';
          },
        );
      }

      if (!_cuaMcp.isReady) {
        await _cuaMcp.ensureStarted();
      }

      if (_cuaMcp.hasTool(name)) {
        final res = await _cuaMcp.callTool(name, args);
        if (res.images.isNotEmpty) {
          return '$mcpMediaPrefix${jsonEncode({
                'text': res.text,
                'images': res.images
                    .map((im) => {'mimeType': im.mimeType, 'data': im.data})
                    .toList(),
              })}';
        }
        return res.text;
      }

      switch (name) {
        case 'delegate_complex_pc_task':
          final goal = args['goal']?.toString() ?? '';
          final ctx = args['context']?.toString();
          if (goal.trim().isEmpty) {
            return 'Error: goal is required for delegate_complex_pc_task.';
          }
          final decls = buildDeclarations(nonBlocking: false, forceFull: true)
              .first['functionDeclarations'] as List<Map<String, dynamic>>;
          return await PcSubagentRunner.runTask(
            goal: goal,
            context: ctx,
            driverInstructions: mcpInstructions,
            availableToolDecls: decls,
            executeTool: (toolName, toolArgs) => execute(
              toolName,
              toolArgs,
              remoteSessionId: remoteSessionId,
              log: log,
            ),
            log: log,
          );

        case 'run_shell_command':
          final cmd = args['command']?.toString() ?? '';
          final cwd = args['cwd']?.toString();
          return await _runPs(cmd, cwd: cwd);

        case 'read_file':
          final path = args['path']?.toString() ?? '';
          if (PcSecurityGuard.isRestrictedSystemPath(path)) {
            return 'Access denied by security guardrail: Access to sensitive Windows system files is restricted.';
          }
          final f = File(path);
          if (!await f.exists()) return 'File not found: $path';
          final lines = await f.readAsLines();
          final start = ((args['start_line'] as num?)?.toInt() ?? 1).clamp(1, lines.length.clamp(1, 1000000));
          final end = ((args['end_line'] as num?)?.toInt() ?? (start + 199)).clamp(start, lines.length.clamp(1, 1000000));
          if (lines.isEmpty) return '(empty file)';
          final slice = [
            for (var i = start - 1; i < end && i < lines.length; i++)
              '${i + 1}: ${lines[i]}'
          ].join('\n');
          return slice.length > 8000 ? '${slice.substring(0, 8000)}... [truncated]' : slice;

        case 'write_file':
          final path = args['path']?.toString() ?? '';
          if (PcSecurityGuard.isRestrictedSystemPath(path)) {
            return 'Access denied by security guardrail: Access to sensitive Windows system files is restricted.';
          }
          final content = args['content']?.toString() ?? '';
          final append = args['append'] == true;
          final f = File(path);
          await f.parent.create(recursive: true);
          await f.writeAsString(
            content,
            mode: append ? FileMode.append : FileMode.write,
          );
          return '${append ? 'Appended to' : 'Wrote'} $path (${content.length} chars)';

        case 'search_files':
          final dir = (args['directory']?.toString() ?? '.').replaceAll("'", "''");
          final query = (args['query']?.toString() ?? '').replaceAll("'", "''");
          final contentSearch = args['content_search'] == true;
          final cmd = contentSearch
              ? "Get-ChildItem -Path '$dir' -Depth 3 -Recurse -File -ErrorAction SilentlyContinue | Select-String -SimpleMatch '$query' | Select-Object -First 40 Path,LineNumber,Line | ForEach-Object { \"\$(\$_.Path):\$(\$_.LineNumber): \$(\$_.Line.Trim())\" }"
              : "Get-ChildItem -Path '$dir' -Depth 3 -Recurse -Filter '*$query*' -ErrorAction SilentlyContinue | Select-Object -First 40 -ExpandProperty FullName";
          return await _runPs(cmd);

        case 'system_stats':
          return await _runPs(
            r"$cpu=(Get-CimInstance Win32_Processor).LoadPercentage; $os=Get-CimInstance Win32_OperatingSystem; [PSCustomObject]@{CPU=$cpu;FreeRAM_GB=[math]::Round($os.FreePhysicalMemory/1MB,2);TotalRAM_GB=[math]::Round($os.TotalVisibleMemorySize/1MB,2)} | ConvertTo-Json -Compress",
          );

        case 'lock_workstation':
          await Process.run('rundll32.exe', ['user32.dll,LockWorkStation']);
          return 'Workstation locked';

        case 'sleep_pc':
          // powrprof.dll exports SetSuspendState; it is not an executable. Use rundll32.
          await Process.run('rundll32.exe',
              ['powrprof.dll,SetSuspendState', '0,1,0']);
          return 'PC sleeping';

        case 'volume_control':
          final action = (args['action']?.toString() ?? '').toLowerCase();
          final targetLevel = (args['level'] as num?)?.toInt();
          final steps = ((args['steps'] as num?)?.toInt() ?? 1).clamp(1, 50);

          if (action == 'set' && targetLevel != null) {
            final clamped = targetLevel.clamp(0, 100);
            for (var i = 0; i < 50; i++) {
              _pressVirtualKey(0xAE); // VK_VOLUME_DOWN
            }
            final upCount = (clamped / 2).round();
            for (var i = 0; i < upCount; i++) {
              _pressVirtualKey(0xAF); // VK_VOLUME_UP
            }
            return 'Master volume set to $clamped%';
          }

          if (action == 'mute') {
            _pressVirtualKey(0xAD); // VK_VOLUME_MUTE
            return 'Volume mute toggled';
          }

          if (action == 'up') {
            for (var i = 0; i < steps; i++) {
              _pressVirtualKey(0xAF); // VK_VOLUME_UP
            }
            return 'Volume increased by ${steps * 2}% ($steps steps)';
          }

          if (action == 'down') {
            for (var i = 0; i < steps; i++) {
              _pressVirtualKey(0xAE); // VK_VOLUME_DOWN
            }
            return 'Volume decreased by ${steps * 2}% ($steps steps)';
          }

          return 'Volume action $action executed';

        default:
          return 'Unknown tool: $name';
      }
    } catch (e) {
      return 'Tool error: $e';
    }
  }

  void _pressVirtualKey(int vk) {
    if (!Platform.isWindows) return;
    _ensureUser32Loaded();
    _keybdEventFn?.call(vk, 0, 0, 0);
    _keybdEventFn?.call(vk, 0, 2, 0); // KEYEVENTF_KEYUP
  }
}
