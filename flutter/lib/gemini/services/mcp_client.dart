import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;

class McpToolResult {
  final String text;
  final List<({String mimeType, String data})> images;
  final bool isError;

  const McpToolResult({
    required this.text,
    this.images = const [],
    this.isError = false,
  });
}

/// Lightweight stdio JSON-RPC 2.0 MCP client for `cua-driver mcp`.
class McpClient {
  final String serverName;
  final Set<String> ignoredTools;

  Process? _proc;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;
  final Map<int, Completer<Map<String, dynamic>>> _pending = {};
  final List<Map<String, dynamic>> _rawTools = [];
  int? _lastPid;
  int? _lastWindowId;
  int _nextId = 1;

  ({int pid, int windowId})? get lastTarget =>
      (_lastPid != null && _lastWindowId != null)
          ? (pid: _lastPid!, windowId: _lastWindowId!)
          : null;
  bool _ready = false;
  String? _instructions;
  Future<bool>? _starting;
  static const String defaultSessionName = 'kyura-ai';

  McpClient({
    this.serverName = 'cua-driver',
    this.ignoredTools = const {},
  });

  bool get isReady =>
      _ready &&
      (_proc != null ||
          (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux));
  String? get instructions => _instructions;
  List<Map<String, dynamic>> get rawTools => List.unmodifiable(_rawTools);

  bool hasTool(String name) =>
      _ready && _rawTools.any((t) => t['name'] == name);

  static String? resolveCuaDriverExecutable() {
    if (Platform.isWindows) {
      // 1. User's active/updated official Cua Driver installation (always latest from `cua-driver update`)
      final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
      if (localAppData.isNotEmpty) {
        final candidate =
            '$localAppData\\Programs\\Cua\\cua-driver\\bin\\cua-driver.exe';
        if (File(candidate).existsSync()) return candidate;
      }
      final userProfile = Platform.environment['USERPROFILE'] ?? '';
      if (userProfile.isNotEmpty) {
        final candidate =
            '$userProfile\\.cua-driver\\packages\\current\\cua-driver.exe';
        if (File(candidate).existsSync()) return candidate;
      }

      // 2. Fallback to executable bundled next to current app
      try {
        final appDir = File(Platform.resolvedExecutable).parent.path;
        final nextToApp = '$appDir\\cua-driver.exe';
        if (File(nextToApp).existsSync()) return nextToApp;
      } catch (_) {}

      // 3. Scan C:\Users for installed Cua Driver (for Session 0 / SYSTEM service contexts)
      final usersDir = Directory('C:\\Users');
      if (usersDir.existsSync()) {
        try {
          for (final entity in usersDir.listSync()) {
            if (entity is Directory) {
              final c =
                  '${entity.path}\\AppData\\Local\\Programs\\Cua\\cua-driver\\bin\\cua-driver.exe';
              if (File(c).existsSync()) return c;
            }
          }
        } catch (_) {}
      }

      return 'cua-driver.exe';
    }
    final home = Platform.environment['HOME'] ?? '';
    if (home.isNotEmpty) {
      final localBin = '$home/.local/bin/cua-driver';
      if (File(localBin).existsSync()) return localBin;
    }
    return 'cua-driver';
  }

  Future<bool> ensureStarted({
    void Function(String tag, String msg, {bool isError})? log,
  }) {
    if (isReady) return Future.value(true);
    if (_starting != null) return _starting!;
    _starting = _startInternal(log: log).whenComplete(() => _starting = null);
    return _starting!;
  }

  Future<bool> _startInternal({
    void Function(String tag, String msg, {bool isError})? log,
  }) async {
    await dispose();

    // Pre-populate tool declarations from bundled asset schema immediately
    // so declarations are never empty while daemon process completes startup:
    if (_rawTools.isEmpty) {
      try {
        final raw = await rootBundle.loadString('assets/cua_tools.json');
        final data = jsonDecode(raw) as Map<String, dynamic>;
        _instructions = data['instructions']?.toString();
        final tools = (data['tools'] as List?) ?? [];
        for (final t in tools) {
          if (t is Map) {
            final m = Map<String, dynamic>.from(t);
            final name = m['name']?.toString() ?? '';
            if (name.isNotEmpty && !ignoredTools.contains(name)) {
              _rawTools.add(m);
            }
          }
        }
      } catch (_) {}

      // Ground-truth integration: Load official Canonical SKILL.md directly from project assets
      try {
        final skillRaw =
            await rootBundle.loadString('assets/cua_skills/SKILL.md');
        if (skillRaw.trim().isNotEmpty) {
          _instructions = skillRaw.trim();
        }
      } catch (_) {}

      // The agent handbook is intentionally NOT injected here: it duplicates the
      // CuaToolsPrompt + KYURA manual and bloats context. Detailed guidance is
      // fetched on demand via get_guide({topic}). Keeps the system instruction
      // focused and improves adherence.
    }

    if (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) {
      _ready = true;
      log?.call('MCP', 'Loaded ${_rawTools.length} Cua Driver tools from bundled asset for remote bridge.');
      return true;
    }

    final exe = resolveCuaDriverExecutable();
    if (exe == null) return false;
    try {
      _proc = await Process.start(
        exe,
        const ['mcp', '--grant', 'existing-profile'],
      );
    } catch (e) {
      log?.call('MCP', '$serverName not available ($e)');
      return false;
    }

    _stdoutSub = _proc!.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_onStdoutLine, onError: (e) {
      log?.call('MCP', '$serverName stdout error: $e', isError: true);
    });

    _stderrSub = _proc!.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (line.trim().isNotEmpty) {
        log?.call('MCP', '$serverName: ${line.trim()}');
      }
    });

    _proc!.exitCode.then((code) {
      _ready = false;
      for (final c in _pending.values) {
        if (!c.isCompleted) {
          c.completeError(StateError('$serverName exited (code=$code)'));
        }
      }
      _pending.clear();
    });

    try {
      final initRes = await _request('initialize', {
        'protocolVersion': '2025-06-18',
        'capabilities': {},
        'clientInfo': {'name': 'rustdesk-gemini', 'version': '1.0.0'},
      }).timeout(const Duration(seconds: 6));

      final serverInstructions = initRes['instructions']?.toString();
      if ((_instructions == null || _instructions!.isEmpty) &&
          serverInstructions != null &&
          serverInstructions.isNotEmpty) {
        _instructions = serverInstructions;
      }
      _notify('notifications/initialized', const {});

      final listRes = await _request('tools/list', const {})
          .timeout(const Duration(seconds: 6));
      final tools = (listRes['tools'] as List?) ?? const [];
      final serverToolNames = tools
          .whereType<Map>()
          .map((t) => t['name']?.toString() ?? '')
          .where((n) => n.isNotEmpty)
          .toSet();
      _rawTools
        ..clear()
        ..addAll(
          tools
              .whereType<Map>()
              .map((t) => Map<String, dynamic>.from(t))
              .where((t) => !ignoredTools.contains(t['name']?.toString())),
        );
      _ready = _rawTools.isNotEmpty;
      if (_ready && serverToolNames.contains('start_session')) {
        try {
          await _request('tools/call', {
            'name': 'start_session',
            'arguments': {'session': defaultSessionName},
          }).timeout(const Duration(seconds: 5));
        } catch (_) {}
      }
      if (_ready && serverToolNames.contains('set_agent_cursor_enabled')) {
        try {
          await _request('tools/call', {
            'name': 'set_agent_cursor_enabled',
            'arguments': {
              'session': defaultSessionName,
              'enabled': true,
            },
          }).timeout(const Duration(seconds: 3));
        } catch (_) {}
      }
      if (_ready && serverToolNames.contains('set_agent_cursor_motion')) {
        try {
          await _request('tools/call', {
            'name': 'set_agent_cursor_motion',
            'arguments': {
              'session': defaultSessionName,
              'style': 'adaptive',
              'timing': 'native',
              'idle_hide_ms': 15000,
            },
          }).timeout(const Duration(seconds: 3));
        } catch (_) {}
      }
      if (_ready && serverToolNames.contains('set_agent_cursor_badge')) {
        try {
          await _request('tools/call', {
            'name': 'set_agent_cursor_badge',
            'arguments': {
              'session': defaultSessionName,
              'show_session_label': true,
            },
          }).timeout(const Duration(seconds: 3));
        } catch (_) {}
      }
      log?.call(
          'MCP', '$serverName ready (${_rawTools.length} tools loaded)');
      // Background UIA health check (Windows): surface degraded perception.
      if (Platform.isWindows) {
        Future.microtask(() async {
          try {
            final e = resolveCuaDriverExecutable();
            if (e == null) return;
            final r = await Process.run(e, const ['doctor']);
            final out = '${r.stdout}${r.stderr}';
            if (out.contains('UI Automation') &&
                (out.contains('exceeded') || out.contains('WARN'))) {
              log?.call('MCP',
                  'WARNING: UIA provider slow or hung — perception may be degraded (Win32-only fallback). Run "cua-driver doctor".',
                  isError: true);
            }
          } catch (_) {}
        });
      }
      return _ready;
    } catch (e) {
      log?.call('MCP', '$serverName handshake failed: $e', isError: true);
      await dispose();
      return false;
    }
  }

  void _onStdoutLine(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    try {
      final msg = jsonDecode(trimmed);
      if (msg is! Map<String, dynamic>) return;
      final id = msg['id'];
      if (id is int && _pending.containsKey(id)) {
        final completer = _pending.remove(id)!;
        if (msg.containsKey('error')) {
          completer.completeError(msg['error'] ?? 'Unknown MCP error');
        } else {
          final res = msg['result'];
          completer.complete(
            res is Map<String, dynamic> ? res : <String, dynamic>{},
          );
        }
      }
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _request(
      String method, Map<String, dynamic> params) {
    final proc = _proc;
    if (proc == null) {
      return Future.error(StateError('$serverName process not running'));
    }
    final id = _nextId++;
    final completer = Completer<Map<String, dynamic>>();
    _pending[id] = completer;
    final line = jsonEncode({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': params,
    });
    proc.stdin.writeln(line);
    return completer.future;
  }

  void _notify(String method, Map<String, dynamic> params) {
    final proc = _proc;
    if (proc == null) return;
    proc.stdin.writeln(jsonEncode({
      'jsonrpc': '2.0',
      'method': method,
      'params': params,
    }));
  }

  Future<McpToolResult> callTool(
    String name,
    Map<String, dynamic> args, {
    void Function(String tag, String msg, {bool isError})? log,
  }) async {
    if (!isReady) {
      final ok = await ensureStarted(log: log);
      if (!ok) {
        return McpToolResult(
          text: '$serverName is not available on this machine.',
          isError: true,
        );
      }
    }
    try {
      final toolDef = _rawTools.firstWhere(
        (t) => t['name'] == name,
        orElse: () => const <String, dynamic>{},
      );
      final props = (toolDef['inputSchema'] is Map)
          ? (toolDef['inputSchema']['properties'] as Map?)
          : null;
      final effectiveArgs = Map<String, dynamic>.from(args);
      // Enforce the single unified desktop session ('kyura-ai').
      // Models frequently hallucinate random session names like 'main-browsing',
      // 'youtube_session', which isolates target bindings and causes
      // "not a live binding in this session" errors.
      if (props != null && props.containsKey('session')) {
        effectiveArgs['session'] = defaultSessionName;
      }
      // PcSecurityGuard already checked confirmation; only forward `confirmed`
      // if the MCP tool schema explicitly declares it (e.g. kill_app does not).
      if (props == null || !props.containsKey('confirmed')) {
        effectiveArgs.remove('confirmed');
      } else if (effectiveArgs['confirmed'] != true) {
        effectiveArgs.remove('confirmed');
      }

      final isRetriedFront = effectiveArgs.remove('_retriedFront') == true;
      final timeoutSecs = name == 'run_script' ? 60 : 25;
      var res = await _request('tools/call', {
        'name': name,
        'arguments': effectiveArgs,
      }).timeout(Duration(seconds: timeoutSecs));

      // BROWSER.md: auto-prepare existing_profile once if get_browser_state asks for consent
      if (name == 'get_browser_state' &&
          effectiveArgs['pid'] != null &&
          effectiveArgs['window_id'] != null &&
          jsonEncode(res).contains('browser_consent_required')) {
        await _request('tools/call', {
          'name': 'browser_prepare',
          'arguments': {
            'pid': effectiveArgs['pid'],
            'window_id': effectiveArgs['window_id'],
            'session': effectiveArgs['session'] ?? defaultSessionName,
            'strategy': {'kind': 'existing_profile'},
          },
        }).timeout(const Duration(seconds: 15));
        res = await _request('tools/call', {
          'name': name,
          'arguments': effectiveArgs,
        }).timeout(const Duration(seconds: 25));
      }

      var isError = res['isError'] == true;
      final content = (res['content'] as List?) ?? const [];
      final textParts = <String>[];
      final images = <({String mimeType, String data})>[];

      for (final item in content) {
        if (item is! Map) continue;
        final type = item['type']?.toString();
        if (type == 'text') {
          final t = item['text']?.toString() ?? '';
          if (t.isNotEmpty) textParts.add(t);
        } else if (type == 'image') {
          final data = item['data']?.toString() ?? '';
          final mime = item['mimeType']?.toString() ?? 'image/png';
          if (data.isNotEmpty) {
            images.add((mimeType: mime, data: data));
          }
        }
      }

      // Render structuredContent into high-signal, LLM-friendly text.
      // Cua Driver puts refs, actions, outline, tabs, and refusal details here.
      if (res['structuredContent'] is Map) {
        final sc = res['structuredContent'] as Map<String, dynamic>;
        if (sc['mode'] == 'snapshot' && sc['refs'] is List) {
          final refs = sc['refs'] as List;
          final page = sc['page'] as Map?;
          final outline = sc['outline'];
          final buf = StringBuffer();
          buf.writeln('Snapshot of "${page?['title'] ?? ''}" (${page?['url'] ?? ''}):');
          if (outline != null && outline.toString().trim().isNotEmpty) {
            buf.writeln('Outline: $outline');
          }
          buf.writeln('Interactive elements (${refs.length}):');
          for (final r in refs) {
            if (r is! Map) continue;
            final refId = r['ref']?.toString() ?? '';
            final role = r['role']?.toString() ?? '';
            final name = r['name']?.toString() ?? '';
            final actions = (r['actions'] as List?)?.join(',') ?? '';
            final val = r['value'] != null ? ' value="${r['value']}"' : '';
            buf.writeln('- $refId [$role] "$name"$val actions:[$actions]');
          }
          textParts.add(buf.toString().trim());
        } else if (sc['mode'] == 'bind' && sc['tabs'] is List) {
          final targetId = sc['target_id']?.toString() ?? '';
          final tabs = sc['tabs'] as List;
          final buf = StringBuffer();
          buf.writeln('Bound browser target: $targetId');
          buf.writeln('Tabs (${tabs.length}):');
          for (final t in tabs) {
            if (t is Map) {
              final active = t['active'] == true ? ' [ACTIVE]' : '';
              buf.writeln('- tab_id: ${t['tab_id']}, title: "${t['title']}", url: "${t['url']}"$active');
            }
          }
          textParts.add(buf.toString().trim());
        } else if (sc['status'] == 'refused' && sc['refusal'] is Map) {
          final refusal = sc['refusal'] as Map;
          textParts.add('REFUSAL: ${refusal['code']} - ${refusal['message']}. Detail: ${jsonEncode(refusal['detail'])}');
        } else {
          textParts.add(jsonEncode(sc));
        }
      }

      var text = textParts.join('\n').trim();

      if (text.contains('No screenshot frame for window')) {
        text += '\nHint: Inside run_script, after app.click(...) call `await app.getState({include_screenshot: true});` before pixel actions, and use `await cua.call("drag", {from_x, from_y, to_x, to_y, pid, window_id, delivery_mode: "foreground"})` (not `app.drag([...])`).';
      }

      // Clarify CDP tab list order vs visual left-to-right tab strip order:
      if (name == 'get_browser_state' &&
          text.contains('tab(s)') &&
          !text.contains('semantic snapshot')) {
        text += '\n[Note: CDP tab list above is in internal order, not visual left-to-right order. For exact visual tab bar order/names, call get_window_state({pid, window_id, query: "Tab"}).]';
      }

      if (isError && text.isNotEmpty && !text.startsWith('ERROR:')) {
        text = 'ERROR: $text';
      }
      if (text.length > 32000) {
        text = '${text.substring(0, 32000)}... [truncated]';
      }
      if (text.isEmpty && images.isNotEmpty) {
        text = 'Captured image frame (${images.length}) sent to vision stream.';
      }

      // Track active window target for follow-up auto-observation.
      if (effectiveArgs['pid'] is int && effectiveArgs['window_id'] is int) {
        _lastPid = effectiveArgs['pid'] as int;
        _lastWindowId = effectiveArgs['window_id'] as int;
      }
      if (name == 'launch_app' && !isError) {
        final pm = RegExp(r'\bpid\s+(\d+)').firstMatch(text);
        final wm = RegExp(r'window_id:\s*(\d+)').firstMatch(text);
        if (pm != null && wm != null) {
          _lastPid = int.tryParse(pm.group(1)!);
          _lastWindowId = int.tryParse(wm.group(1)!);
        }
      }
      // Auto-recover empty UWP/occluded window reads: bring window to front once and re-read.
      if (name == 'get_window_state' &&
          text.contains('elements=0') &&
          effectiveArgs['pid'] is int &&
          effectiveArgs['window_id'] is int &&
          !isRetriedFront) {
        await callTool('bring_to_front', {
          'pid': effectiveArgs['pid'],
          'window_id': effectiveArgs['window_id'],
        });
        return await callTool('get_window_state', {
          ...effectiveArgs,
          '_retriedFront': true,
        });
      }

      // Visual Presence: automatically bring newly launched apps to the foreground
      // so the user sees the window pop up and gain focus immediately on their screen.
      if (name == 'launch_app' && !isError) {
        int? launchedPid;
        int? windowId;
        if (res['structuredContent'] is Map) {
          final sc = res['structuredContent'] as Map;
          if (sc['pid'] is int && (sc['pid'] as int) > 0) {
            launchedPid = sc['pid'] as int;
          }
          if (sc['windows'] is List && (sc['windows'] as List).isNotEmpty) {
            final firstWin = (sc['windows'] as List).first;
            if (firstWin is Map) {
              if (firstWin['pid'] is int && (firstWin['pid'] as int) > 0) {
                launchedPid ??= firstWin['pid'] as int;
              }
              if (firstWin['window_id'] is int) {
                windowId = firstWin['window_id'] as int;
              }
            }
          }
        }
        if (launchedPid == null) {
          final m = RegExp(r'pid\s+([1-9]\d*)').firstMatch(text);
          if (m != null) launchedPid = int.tryParse(m.group(1)!);
        }

        // Generic fallback: if pid is unassigned by ShellExecute (e.g. URI protocol handler),
        // query list_windows to capture the topmost newly active window without hardcoding:
        if (launchedPid == null || launchedPid <= 0) {
          await Future.delayed(const Duration(milliseconds: 300));
          try {
            final winListRes = await _request('tools/call', {
              'name': 'list_windows',
              'arguments': {'on_screen_only': true},
            }).timeout(const Duration(seconds: 3));
            if (winListRes['structuredContent'] is Map) {
              final wsc = winListRes['structuredContent'] as Map;
              if (wsc['windows'] is List && (wsc['windows'] as List).isNotEmpty) {
                final wins = wsc['windows'] as List;
                if (wins.first is Map) {
                  final topWin = wins.first as Map;
                  if (topWin['pid'] is int && (topWin['pid'] as int) > 0) {
                    launchedPid = topWin['pid'] as int;
                    windowId = topWin['window_id'] as int?;
                  }
                }
              }
            }
          } catch (_) {}
        }

        if (launchedPid != null && launchedPid > 0) {
          if (windowId == null) {
            await Future.delayed(const Duration(milliseconds: 200));
          }
          try {
            await _request('tools/call', {
              'name': 'bring_to_front',
              'arguments': {
                'pid': launchedPid,
                if (windowId != null) 'window_id': windowId,
                'session': effectiveArgs['session'] ?? defaultSessionName,
              },
            }).timeout(const Duration(seconds: 4));
          } catch (_) {}
        }
      }

      return McpToolResult(text: text, images: images, isError: isError);
    } catch (e) {
      return McpToolResult(text: 'MCP call "$name" failed: $e', isError: true);
    }
  }

  /// Converts MCP `tools/list` schemas into Gemini Live `functionDeclarations`.
  List<Map<String, dynamic>> toGeminiDeclarations({required bool nonBlocking}) {
    return _rawTools.map((t) {
      final name = t['name']?.toString() ?? '';
      // Keep full description so run_script & browser tools retain their full API docs.
      final desc = t['description']?.toString() ?? '';
      final rawSchema = t['inputSchema'];
      final sanitized = rawSchema is Map<String, dynamic>
          ? _sanitizeSchemaForGemini(rawSchema)
          : null;
      if (sanitized != null && sanitized['properties'] is Map) {
        (sanitized['properties'] as Map).remove('session');
        if (sanitized['required'] is List) {
          (sanitized['required'] as List).remove('session');
        }
        if (name == 'kill_app') {
          (sanitized['properties'] as Map)['confirmed'] = {
            'type': 'BOOLEAN',
            'description':
                'Set true only after the user explicitly confirmed closing or killing the app.',
          };
        }
      }
      final hasProps = sanitized != null &&
          sanitized['properties'] is Map &&
          (sanitized['properties'] as Map).isNotEmpty;
      return <String, dynamic>{
        'name': name,
        'description': desc,
        if (hasProps) 'parameters': sanitized,
        'behavior': nonBlocking ? 'NON_BLOCKING' : 'BLOCKING',
      };
    }).toList();
  }

  static Map<String, dynamic> _sanitizeSchemaForGemini(
      Map<String, dynamic> schema) {
    final out = <String, dynamic>{};
    var rawType = schema['type'];
    if (rawType is List && rawType.isNotEmpty) {
      rawType = rawType.firstWhere((e) => e != 'null', orElse: () => rawType.first);
    }
    if (rawType is String) {
      out['type'] = rawType.toUpperCase();
    } else if (schema['anyOf'] is List) {
      final variants = (schema['anyOf'] as List)
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .where((m) => m['type'] != 'null')
          .toList();
      if (variants.isNotEmpty) {
        return _sanitizeSchemaForGemini(variants.first);
      }
      out['type'] = 'STRING';
    } else {
      out['type'] = 'OBJECT';
    }

    if (schema['description'] is String) {
      out['description'] = schema['description'];
    }
    if (schema['enum'] is List) {
      out['enum'] = (schema['enum'] as List).map((e) => e.toString()).toList();
    }
    if (schema['properties'] is Map) {
      final props = <String, dynamic>{};
      (schema['properties'] as Map).forEach((k, v) {
        if (v is Map) {
          props[k.toString()] =
              _sanitizeSchemaForGemini(Map<String, dynamic>.from(v));
        }
      });
      if (props.isNotEmpty) out['properties'] = props;
    }
    if (schema['required'] is List && out['properties'] is Map) {
      final propKeys = (out['properties'] as Map).keys.toSet();
      final req = (schema['required'] as List)
          .map((e) => e.toString())
          .where(propKeys.contains)
          .toList();
      if (req.isNotEmpty) out['required'] = req;
    }
    if (schema['items'] is Map) {
      out['items'] = _sanitizeSchemaForGemini(
          Map<String, dynamic>.from(schema['items'] as Map));
    }
    // Preserve `pattern` so Gemini emits schema-valid args (e.g. element_token
    // `^s[0-9a-f]{8}:[0-9]+$`). NOTE: Gemini Live (code=1007) rejects
    // `additionalProperties`; only forward keys it accepts. CUA still validates server-side.
    if (schema['pattern'] != null) out['pattern'] = schema['pattern'];
    return out;
  }

  Future<void> dispose() async {
    _ready = false;
    await _stdoutSub?.cancel();
    _stdoutSub = null;
    await _stderrSub?.cancel();
    _stderrSub = null;
    try {
      _proc?.kill();
    } catch (_) {}
    _proc = null;
  }
}
