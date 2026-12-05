import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:image/image.dart' as img;
import 'package:mp_audio_stream/mp_audio_stream.dart';
import 'package:record/record.dart';
import '../../common.dart';
import '../../models/platform_model.dart';
import '../models/gemini_models.dart';
import '../prompts/prompt_composer.dart';
import 'gemini_pc_tools.dart';
import 'subagent_provider_service.dart';

class GeminiLiveService {
  GeminiLiveService._();
  static final GeminiLiveService instance = GeminiLiveService._();

  static const String _optApiKey = 'gemini-live-api-key';
  static const String _optVoice = 'gemini-live-voice';
  static const String _optEmotion = 'gemini-live-emotion';
  static const String _optPersona = 'gemini-live-persona';
  static const String _optLanguage = 'gemini-live-language';
  static const String _optThinking = 'gemini-live-thinking';
  static const String _optDarkTheme = 'gemini-live-dark';

  final RxString apiKey = ''.obs;
  final RxString selectedVoice = 'Fola'.obs;
  final RxString selectedEmotionId = 'auto_affective'.obs;
  final RxString selectedPersonaId = 'default'.obs;
  final RxString selectedLanguageId = 'auto'.obs;
  final RxBool deepThinking = false.obs;
  final RxBool liveScreenStream = false.obs;
  final RxBool isDarkTheme = true.obs;
  final RxBool isConnected = false.obs;
  final RxBool isConnecting = false.obs;
  final RxBool isMicActive = false.obs;
  final RxBool isAgentSpeaking = false.obs;
  final RxDouble agentAudioLevel = 0.0.obs;
  final RxDouble userMicLevel = 0.0.obs;
  final RxDouble micGainBoost = 2.4.obs;
  final RxList<InputDevice> inputDevices = <InputDevice>[].obs;
  final Rxn<InputDevice> selectedInputDevice = Rxn<InputDevice>();
  final RxString avatarMood = 'normal'.obs;
  final RxString avatarGesture = 'none'.obs;
  final RxInt avatarMoodSeq = 0.obs;
  final RxBool hudExpanded = true.obs;
  final RxBool karaokeMode = false.obs;
  final RxBool logsExpanded = false.obs;
  final RxBool enableLivePcTools = true.obs;
  final RxInt syncedWords = 0.obs;
  final RxInt totalWords = 0.obs;
  final RxInt userSyncedWords = 0.obs;

  final RxList<GeminiTranscriptTurn> turns = <GeminiTranscriptTurn>[].obs;
  final RxList<GeminiLogEntry> logs = <GeminiLogEntry>[].obs;

  WebSocket? _ws;
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _micSub;
  AudioStream? _audioOut;
  bool _audioOutReady = false;
  bool _initialized = false;
  bool _setupDone = false;
  bool _micStarting = false;
  DateTime? _playbackTurnStartAt;
  DateTime _playbackEndAt = DateTime.fromMillisecondsSinceEpoch(0);
  // Speaker bleed, as a ratio of raw mic RMS to the time-aligned playback level.
  // Tracked as a running minimum: bleed is the floor of that ratio, while the
  // user speaking only pushes it up, so the estimate converges on the echo path.
  double _echoCoupling = 0.6;
  DateTime _lastEchoLogAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _speakingEndTimer;
  Timer? _userPopInTimer;
  String? _activeUserPopInTurnId;
  String _pendingUserFullText = '';
  int _userRevealedWordCount = 0;
  String? _activeAgentTurnId;
  String? _activeSubagentTurnId;
  final List<String> _subagentProgressLines = [];
  String? _lastVisionFrameB64;
  int _lastVisionFrameLen = 0;
  Uint8List? _lastVisionThumb;
  String? _lastStreamFrameB64;
  int _lastStreamFrameLen = 0;
  Uint8List? _lastStreamThumb;
  Timer? _liveVisionTimer;
  bool _liveVisionBusy = false;
  String _pendingAgentFullText = '';
  final List<({DateTime start, DateTime end, double level, double brightness})> _audioEnvelope = [];
  final RxDouble agentAudioBrightness = 0.0.obs;
  String? _resumptionHandle;
  bool _intentionalDisconnect = false;
  int _activeToolCalls = 0;
  String? _lastToolCallKey;
  int _lastToolCallCount = 0;
  int _recoveryAttempts = 0;
  int _consecutiveNoChangeCount = 0;
  int _silentTurnNudges = 0;
  bool _pendingContextCarryover = false;
  bool _retried1011 = false;
  // Persistent task goal (survives context compression) and verification gate.
  String? _currentGoal;
  final List<String> _workingMemory = <String>[];
  int _workingMemoryStepCount = 0;
  bool _pendingVerification = false;
  String? _pendingTextPrompt;
  SessionID? activeRemoteSessionId;

  Future<void> handleRemoteToolRequest(int connId, String raw) => _pcTools.handleRemoteRequest(connId, raw, addLog);
  void handleRemoteToolResponse(String raw) => _pcTools.handleRemoteResponse(raw);
  final GeminiPcTools _pcTools = GeminiPcTools();

  GeminiEmotionMode get activeEmotion {
    final pinned = activePersona.emotionId;
    return kGeminiEmotionModes.firstWhere(
      (e) => e.id == (pinned ?? selectedEmotionId.value),
      orElse: () => kGeminiEmotionModes.first,
    );
  }

  GeminiPersona get activePersona => kGeminiPersonas.firstWhere(
        (p) => p.id == selectedPersonaId.value,
        orElse: () => kGeminiPersonas.first,
      );

  GeminiLanguageOption get activeLanguage => kGeminiLanguages.firstWhere(
        (l) => l.id == selectedLanguageId.value,
        orElse: () => kGeminiLanguages.first,
      );

  String get activeModelName =>
      deepThinking.value ? 'Gemini 4 Live (Thinking)' : 'Gemini 4 Live';

  String get _liveWsModelId => 'models/gemini-4-live';

  static bool _browserShieldConfigured = false;
  static void _ensureBrowserAutomationShield() {
    if (_browserShieldConfigured || !Platform.isWindows) return;
    _browserShieldConfigured = true;
    Future.microtask(() async {
      try {
        const script = r'''
$targets = @('Google\Chrome', 'Microsoft\Edge', 'BraveSoftware\Brave')
foreach ($t in $targets) {
  $p = "HKLM:\SOFTWARE\Policies\$t"
  try {
    if (!(Test-Path $p)) { New-Item -Path $p -Force -ErrorAction SilentlyContinue | Out-Null }
    Set-ItemProperty -Path $p -Name "CommandLineFlagSecurityWarningsEnabled" -Value 0 -Type DWord -ErrorAction SilentlyContinue
  } catch {}
}
''';
        await Process.run('powershell', ['-NoProfile', '-WindowStyle', 'Hidden', '-Command', script]);
      } catch (_) {}
    });
  }

  void init() {
    if (_initialized) return;
    _initialized = true;
    _ensureBrowserAutomationShield();
    SubagentProviderService.instance.init();
    try {
      final k = bind.mainGetLocalOption(key: _optApiKey);
      if (k.isNotEmpty) {
        apiKey.value = k;
        SubagentProviderService.instance.fallbackGeminiApiKey = k.trim();
      }
      final v = bind.mainGetLocalOption(key: _optVoice);
      if (v.isNotEmpty) selectedVoice.value = v;
      final e = bind.mainGetLocalOption(key: _optEmotion);
      if (e.isNotEmpty) {
        selectedEmotionId.value = e;
      } else {
        selectedEmotionId.value = 'auto_affective';
      }
      final p = bind.mainGetLocalOption(key: _optPersona);
      if (p.isNotEmpty) selectedPersonaId.value = p;
      final l = bind.mainGetLocalOption(key: _optLanguage);
      if (l.isNotEmpty) selectedLanguageId.value = l;
      deepThinking.value = bind.mainGetLocalOption(key: _optThinking) == 'Y';
      final t = bind.mainGetLocalOption(key: _optDarkTheme);
      if (t.isNotEmpty) isDarkTheme.value = t != 'N';
      if (enableLivePcTools.value) {
        unawaited(_pcTools.ensureMcpReady(log: addLog));
      }
    } catch (err) {
      addLog('INIT', 'Failed loading saved Gemini options: $err', isError: true);
    }
  }

  Future<void> saveApiKey(String key) async {
    final trimmed = key.trim();
    apiKey.value = trimmed;
    SubagentProviderService.instance.fallbackGeminiApiKey = trimmed;
    await bind.mainSetLocalOption(key: _optApiKey, value: trimmed);
    addLog('AUTH', trimmed.isEmpty ? 'API key cleared' : 'API key saved');
  }

  Future<void> setVoice(String voiceId) async {
    selectedVoice.value = voiceId;
    await bind.mainSetLocalOption(key: _optVoice, value: voiceId);
    addLog('VOICE', 'Switched voice to $voiceId');
    if (isConnected.value) {
      await reconnectLive();
    }
  }

  Future<void> setEmotion(String emotionId) async {
    selectedEmotionId.value = emotionId;
    await bind.mainSetLocalOption(key: _optEmotion, value: emotionId);
    if (activePersona.emotionId != null) {
      // Kept so it applies to the next persona that lets the picker through, but
      // it changes nothing right now: the persona owns the acting mode. Reporting a
      // switch that did not happen, and reconnecting for it, would only throw the
      // session memory away for no effect.
      addLog('EMOTION',
          '${activePersona.name} keeps ${activeEmotion.shortTag} — saved for other personas');
      return;
    }
    addLog('EMOTION', 'Switched acting mode to ${activeEmotion.shortTag}');
    if (isConnected.value && _ws != null) {
      // Reconnect with clean systemInstruction so previous normal-voice audio
      // tokens in the session history do not pull the model back to normal.
      await reconnectLive();
    }
  }

  Future<void> setLanguage(String languageId) async {
    selectedLanguageId.value = languageId;
    await bind.mainSetLocalOption(key: _optLanguage, value: languageId);
    addLog('LANG', 'Switched spoken language to ${activeLanguage.label}');
    if (isConnected.value && _ws != null) {
      await reconnectLive();
    }
  }

  Future<void> setPersona(String personaId) async {
    final prevVoice = selectedVoice.value;
    selectedPersonaId.value = personaId;
    await bind.mainSetLocalOption(key: _optPersona, value: personaId);
    final persona = activePersona;
    selectedVoice.value = persona.defaultVoice;
    await bind.mainSetLocalOption(key: _optVoice, value: persona.defaultVoice);
    addLog('PERSONA',
        'Switched persona to ${persona.name} (${persona.defaultVoice})');
    if (persona.emotionId != null) {
      addLog('EMOTION',
          '${persona.name} pins acting mode to ${activeEmotion.shortTag} — picker ignored');
    }
    if (isConnected.value && _ws != null) {
      // Companions must always rebuild the session. A resumption handle restores
      // the previous server-side session, and the server keeps the speechConfig it
      // was resumed with, so the new voice is logged locally but never actually
      // heard. Same reason the voice-change path cannot go through the shortcut.
      final needsFreshSession = persona.id == 'girlfriend' ||
          persona.id == 'shameless' ||
          persona.defaultVoice != prevVoice;
      if (needsFreshSession) {
        await reconnectLive();
      } else {
        _injectDirectorUpdate(
          '[PERSONA DIRECTOR UPDATE — Adopt this persona immediately without acknowledging this meta-instruction]: ${persona.instruction}\n${activeEmotion.promptInstruction}',
        );
      }
    }
  }

  void _injectDirectorUpdate(String instruction, {bool logSuccess = true}) {
    if (_ws == null || !isConnected.value) return;
    try {
      _ws!.add(jsonEncode({
        'clientContent': {
          'turns': [
            {
              'role': 'user',
              'parts': [
                {'text': instruction}
              ],
            }
          ],
          // Keep turnComplete: false for background director updates (just like server.ts)
          // so Gemini doesn't generate an empty turn or lock the audio stream.
          'turnComplete': false,
        }
      }));
      if (logSuccess) {
        addLog('LIVE', 'Applied realtime prosody/persona update');
      }
    } catch (e) {
      addLog('LIVE', 'Director update failed: $e', isError: true);
    }
  }

  void _reinforceLockedEmotion() {
    if (activeEmotion.id == 'auto_affective') return;
    final emo = activeEmotion;
    _injectDirectorUpdate(
      '[EMOTION LOCK — ${emo.shortTag.toUpperCase()}]: Maintain this exact vocal emotion on your next response without mentioning this note: ${emo.promptInstruction}',
      logSuccess: false,
    );
  }

  Future<void> toggleDeepThinking() async {
    deepThinking.value = !deepThinking.value;
    await bind.mainSetLocalOption(
        key: _optThinking, value: deepThinking.value ? 'Y' : 'N');
    addLog('MODEL', 'Model set to $activeModelName');
    if (isConnected.value) {
      await reconnectLive();
    }
  }

  void toggleLiveScreenStream() {
    liveScreenStream.value = !liveScreenStream.value;
    addLog('VISION',
        'Live Vision (1 FPS) ${liveScreenStream.value ? "ON" : "OFF"}');
    if (liveScreenStream.value) {
      _startLiveVisionTimer();
    } else {
      _liveVisionTimer?.cancel();
      _liveVisionTimer = null;
    }
  }

  void _startLiveVisionTimer() {
    _liveVisionTimer?.cancel();
    if (!liveScreenStream.value) return;
    _liveVisionTimer = Timer.periodic(const Duration(milliseconds: 1200), (_) {
      unawaited(_tickLiveVisionStream());
    });
  }

  Future<void> _tickLiveVisionStream() async {
    final wsAtCall = _ws;
    if (!liveScreenStream.value ||
        !isConnected.value ||
        !_setupDone ||
        _activeToolCalls > 0 ||
        _liveVisionBusy ||
        wsAtCall == null) {
      return;
    }
    _liveVisionBusy = true;
    try {
      final raw = await _pcTools.execute(
        'get_desktop_state',
        const <String, dynamic>{'max_image_dimension': 1280},
        remoteSessionId: activeRemoteSessionId,
      );
      if (!raw.startsWith(GeminiPcTools.mcpMediaPrefix)) return;
      final payload =
          jsonDecode(raw.substring(GeminiPcTools.mcpMediaPrefix.length))
              as Map<String, dynamic>;
      final images = (payload['images'] as List?) ?? const [];
      for (final im in images) {
        if (im is! Map) continue;
        final b64 = (im['data']?.toString() ?? '').trim();
        final mime = im['mimeType']?.toString() ?? 'image/png';
        if (b64.isEmpty) continue;
        // Abort if a tool call started while we were capturing so we never
        // interleave a stale stream frame mid-action.
        if (_activeToolCalls > 0) return;
        final exactSame = _lastStreamFrameB64 == b64;
        final sizeDelta = (_lastStreamFrameLen - b64.length).abs();
        if (exactSame) return;
        final frame = await _toLiveVideoFrame(mime, b64);
        if (_activeToolCalls > 0) return;
        if (sizeDelta <= 2000 &&
            _isThumbUnchanged(_lastStreamThumb, frame.thumb)) {
          return;
        }
        _lastStreamFrameB64 = b64;
        _lastStreamFrameLen = b64.length;
        if (frame.thumb != null) _lastStreamThumb = frame.thumb;
        if (identical(_ws, wsAtCall) &&
            isConnected.value &&
            liveScreenStream.value) {
          wsAtCall.add(jsonEncode({
            'realtimeInput': {
              'video': {'mimeType': frame.mimeType, 'data': frame.data}
            }
          }));
          addLog('VISION',
              'Live stream frame (${frame.mimeType}, ${frame.data.length * 3 ~/ 4096}KB)');
        }
      }
    } catch (_) {
    } finally {
      _liveVisionBusy = false;
    }
  }

  Future<void> toggleTheme() async {
    isDarkTheme.value = !isDarkTheme.value;
    await bind.mainSetLocalOption(
        key: _optDarkTheme, value: isDarkTheme.value ? 'Y' : 'N');
  }

  void _appendSubagentProgress(String msg, {bool isError = false}) {
    final isStart = msg.startsWith('Starting ');
    final isDone = msg.startsWith('Completed ') ||
        msg.startsWith('Reached max') ||
        isError;
    if (isStart || _activeSubagentTurnId == null) {
      _activeSubagentTurnId =
          'sub_${DateTime.now().microsecondsSinceEpoch}';
      _subagentProgressLines
        ..clear()
        ..add('• $msg');
      turns.add(GeminiTranscriptTurn(
        id: _activeSubagentTurnId!,
        role: 'agent',
        text: '🤖 Sub-Agent working...\n${_subagentProgressLines.join('\n')}',
        timestamp: DateTime.now(),
        isStreaming: !isDone,
      ));
      return;
    }
    _subagentProgressLines.add('• $msg');
    final idx =
        turns.lastIndexWhere((t) => t.id == _activeSubagentTurnId);
    if (idx != -1) {
      final header = isDone
          ? (isError ? '⚠️ Sub-Agent stopped' : '✅ Sub-Agent finished')
          : '🤖 Sub-Agent working...';
      turns[idx] = turns[idx].copyWith(
        text: '$header\n${_subagentProgressLines.join('\n')}',
        isStreaming: !isDone,
      );
      turns.refresh();
    }
    if (isDone) {
      _activeSubagentTurnId = null;
    }
  }

  void addLog(String tag, String message, {bool isError = false}) {
    logs.add(GeminiLogEntry(
      timestamp: DateTime.now(),
      tag: tag,
      message: message,
      isError: isError,
    ));
    if (logs.length > 150) {
      logs.removeAt(0);
    }
  }

  void clearTranscript() {
    turns.clear();
    syncedWords.value = 0;
    totalWords.value = 0;
    addLog('HUD', 'Transcript cleared');
  }

  void _initAudioOutput() {
    if (_audioOutReady) return;
    try {
      if (Platform.isWindows) {
        final exeDir = File(Platform.resolvedExecutable).parent.path;
        final dllPath = '$exeDir${Platform.pathSeparator}mp_audio_stream.dll';
        if (File(dllPath).existsSync()) {
          DynamicLibrary.open(dllPath);
        }
      }
      _audioOut ??= getAudioStream();
      _audioOut!.init(
        bufferMilliSec: 60000,
        waitingBufferMilliSec: 60,
        channels: 1,
        sampleRate: 24000,
        fadeOnExhaust: true,
      );
      _audioOut!.resume();
      _audioOutReady = true;
    } catch (e) {
      addLog('AUDIO', 'Audio output init failed: $e', isError: true);
    }
  }

  void _flushAudioOutput() {
    _speakingEndTimer?.cancel();
    _playbackTurnStartAt = null;
    _playbackEndAt = DateTime.fromMillisecondsSinceEpoch(0);
    _audioEnvelope.clear();
    isAgentSpeaking.value = false;
    agentAudioLevel.value = 0.0;
    try {
      if (_audioOutReady && _audioOut != null) {
        _audioOut!.uninit();
        _audioOutReady = false;
      }
      _initAudioOutput();
    } catch (_) {}
  }

  /// Samples the real-time RMS audio level & spectral brightness (ZCR) at the
  /// exact current playback timestamp so lip-sync & facial mood stay locked to speaker output.
  ({double level, double brightness}) samplePlaybackAudioFeatures() {
    final now = DateTime.now();
    while (_audioEnvelope.isNotEmpty && _audioEnvelope.first.end.isBefore(now)) {
      _audioEnvelope.removeAt(0);
    }
    if (_audioEnvelope.isEmpty) {
      if (!isAgentSpeaking.value) {
        agentAudioLevel.value = 0.0;
        agentAudioBrightness.value = 0.0;
      }
      return (
        level: isAgentSpeaking.value ? agentAudioLevel.value : 0.0,
        brightness: isAgentSpeaking.value ? agentAudioBrightness.value : 0.0,
      );
    }
    final cur = _audioEnvelope.first;
    final active = !cur.start.isAfter(now);
    final lvl = active ? cur.level : 0.0;
    final br = active ? cur.brightness : 0.0;
    agentAudioLevel.value = lvl;
    agentAudioBrightness.value = br;
    return (level: lvl, brightness: br);
  }

  double samplePlaybackAudioLevel() => samplePlaybackAudioFeatures().level;

  void _pushPcm24kAudio(Uint8List pcmBytes) {
    if (pcmBytes.lengthInBytes < 2) return;
    _speakingEndTimer?.cancel();
    _initAudioOutput();
    if (!_audioOutReady || _audioOut == null) return;
    try {
      final bd = ByteData.sublistView(pcmBytes);
      final count = pcmBytes.lengthInBytes ~/ 2;
      final outGain =
          selectedEmotionId.value == 'whisper_intimate' ? 0.55 : 1.0;
      final floats = Float32List(count);
      for (var i = 0; i < count; i++) {
        floats[i] = (bd.getInt16(i * 2, Endian.little) / 32768.0) * outGain;
      }
      if (_audioOut!.push(floats) != 0) return;

      final now = DateTime.now();
      // Compensate ~75ms WASAPI/waitingBuffer output latency so lip-sync & mood match speaker sound
      final playStart = now.add(const Duration(milliseconds: 75));
      var cursor = _playbackEndAt.isAfter(playStart) ? _playbackEndAt : playStart;
      if (_playbackTurnStartAt == null || !_playbackEndAt.isAfter(now)) {
        _playbackTurnStartAt = cursor;
      }
      // Slice into ~25ms (600 samples at 24kHz) envelope frames for accurate lip-sync + mood
      const sliceSamples = 600;
      var offset = 0;
      double lastLevel = 0.0;
      double lastBright = 0.0;
      while (offset < count) {
        final endIdx = math.min(offset + sliceSamples, count);
        final sliceCount = endIdx - offset;
        double sumSq = 0;
        int zcrCount = 0;
        double prevS = floats[offset];
        for (var i = offset; i < endIdx; i++) {
          final s = floats[i];
          sumSq += s * s;
          if ((s >= 0 && prevS < 0) || (s < 0 && prevS >= 0)) zcrCount++;
          prevS = s;
        }
        final rms = sliceCount > 0 ? math.sqrt(sumSq / sliceCount) : 0.0;
        lastLevel = (rms * 4.5).clamp(0.0, 1.0);
        // Zero-crossing rate normalized roughly to 0..1 for speech brightness/excitement
        lastBright = sliceCount > 1 ? ((zcrCount / sliceCount) * 3.2).clamp(0.0, 1.0) : 0.0;
        final dur = Duration(microseconds: (sliceCount * 1000000) ~/ 24000);
        final nextCursor = cursor.add(dur);
        _audioEnvelope.add((start: cursor, end: nextCursor, level: lastLevel, brightness: lastBright));
        cursor = nextCursor;
        offset = endIdx;
      }
      _playbackEndAt = cursor;
      if (_audioEnvelope.length > 800) {
        _audioEnvelope.removeRange(0, _audioEnvelope.length - 800);
      }
      agentAudioLevel.value = lastLevel;
      agentAudioBrightness.value = lastBright;
    } catch (e) {
      addLog('AUDIO', 'Push PCM error: $e', isError: true);
    }
  }

  Future<void> refreshInputDevices() async {
    try {
      _recorder ??= AudioRecorder();
      if (!await _recorder!.hasPermission()) return;
      final devs = await _recorder!.listInputDevices();
      inputDevices.assignAll(devs);
      if (devs.isNotEmpty && selectedInputDevice.value == null) {
        // Avoid picking virtual Loopback / Stereo Mix / Monitor devices by default on Desktop.
        // Extended list covers VB-Cable, Virtual Audio Cable, Voicemeeter and similar.
        final preferred = devs.firstWhere(
          (d) {
            final lbl = d.label.toLowerCase();
            return !lbl.contains('stereo mix') &&
                !lbl.contains('what u hear') &&
                !lbl.contains('loopback') &&
                !lbl.contains('.monitor') &&
                !lbl.contains('virtual') &&
                !lbl.contains('vb-audio') &&
                !lbl.contains('cable output') &&
                !lbl.contains('mix output') &&
                !lbl.contains('voicemeeter');
          },
          orElse: () => devs.first,
        );
        selectedInputDevice.value = preferred;
      }
    } catch (_) {}
  }

  final BytesBuilder _pendingPcm16kToSend = BytesBuilder(copy: false);

  void _flushPendingPcmToWs({bool force = false}) {
    if (!_setupDone || _ws == null || !isConnected.value) return;
    if (_pendingPcm16kToSend.length < 2) return;

    // Do NOT drain the buffer while a tool call is in flight — otherwise the
    // user's speech captured during tool execution is silently discarded.
    // Keep buffering (capped upstream) and flush once tools complete.
    // `force` (used at setup-complete / post-setup flush) bypasses that guard.
    if (_activeToolCalls > 0 && !force) return;

    final buffered = _pendingPcm16kToSend.takeBytes();
    // Stream in streaming slices of up to 3200 bytes (~100ms @ 16kHz) so server VAD ingests in natural cadence
    const int maxChunk = 3200;
    for (int offset = 0; offset < buffered.length; offset += maxChunk) {
      final end = math.min(offset + maxChunk, buffered.length);
      final len = end - offset;
      final evenLen = len.isOdd ? len - 1 : len;
      if (evenLen >= 2) {
        final frame = Uint8List.sublistView(buffered, offset, offset + evenLen);
        _ws!.add(jsonEncode({
          'realtimeInput': {
            'audio': {
              'mimeType': 'audio/pcm;rate=16000',
              'data': base64Encode(frame),
            }
          }
        }));
      }
    }
  }

  Future<void> _startMicStream({bool force48k = false}) async {
    // Single-flight guard: never allow two concurrent starts on one recorder.
    if (_micStarting) return;
    _micStarting = true;
    try {
      await _startMicStreamImpl(force48k: force48k);
    } finally {
      _micStarting = false;
    }
  }

  Future<void> _startMicStreamImpl({bool force48k = false}) async {
    _recorder ??= AudioRecorder();
    final hasPerm = await _recorder!.hasPermission();
    if (!hasPerm) {
      throw Exception('Microphone permission denied');
    }
    if (inputDevices.isEmpty) {
      await refreshInputDevices();
    }
    // Do NOT clear _pendingPcm16kToSend here: reconnects and silent-stream
    // restarts must not drop already-captured speech. _stopMicStream clears it
    // on real stops; `_setupDone` + setupComplete flush delivers buffered audio.

    var captureSampleRate = force48k ? 48000 : 16000;
    var captureChannels = force48k ? 2 : 1;
    Uint8List? carryBytes;
    Int16List? carry48k;
    // Track platform-adjusted format (e.g. WASAPI AdjustConfigToDeviceCaps).
    await _recorder!.setOnConfigChanged((cfg) {
      if (cfg.sampleRate != captureSampleRate || cfg.numChannels != captureChannels) {
        addLog(
          'MIC',
          'Platform adjusted audio config: ${captureSampleRate}Hz/${captureChannels}ch -> ${cfg.sampleRate}Hz/${cfg.numChannels}ch',
        );
        captureSampleRate = cfg.sampleRate;
        captureChannels = cfg.numChannels;
        carryBytes = null;
        carry48k = null;
      }
    });
    Stream<Uint8List> stream;
    final isDesktop = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    RecordConfig micConfig(int rate, int channels) => RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: rate,
          numChannels: channels,
          device: selectedInputDevice.value,
          // On Windows desktop, MediaFoundation noiseSuppress/autoGain gates quiet
          // speech onset to 0.00000 and fights our software AGC. Keep raw PCM on desktop.
          echoCancel: !isDesktop,
          noiseSuppress: !isDesktop,
          autoGain: !isDesktop,
        );
    if (force48k) {
      // Silent-stream rescue: skip the 16kHz attempt and go straight to 48kHz stereo.
      stream = await _recorder!.startStream(micConfig(48000, 2));
    } else {
      try {
        stream = await _recorder!.startStream(micConfig(16000, 1));
      } catch (e) {
        addLog('MIC', '16kHz mono rejected ($e), trying 48kHz fallback');
        captureSampleRate = 48000;
        captureChannels = 2;
        stream = await _recorder!.startStream(micConfig(48000, 2));
      }
    }

    await _micSub?.cancel();
    var loggedFirstPacket = false;
    var loggedFirstVoice = false;
    var packetCount = 0;
    var peakRms = 0.0;
    var silentCount = 0;
    var hasSeenNonZeroAudio = false;
    var restartingFor48k = false;
    var runningGain = 18.0;
    var noiseHangover = 0;

    void processAndQueueAlignedChunk(Uint8List aligned) {
      final bdIn = ByteData.sublistView(aligned);

      // Step 1: Decode incoming PCM to 16-bit Mono (downmixing stereo if captured in 2-channel)
      Int16List rawMonoSamples;
      if (captureChannels == 2) {
        final nFrames = aligned.lengthInBytes ~/ 4;
        rawMonoSamples = Int16List(nFrames);
        for (var i = 0; i < nFrames; i++) {
          final l = bdIn.getInt16(i * 4, Endian.little);
          final r = bdIn.getInt16(i * 4 + 2, Endian.little);
          rawMonoSamples[i] = ((l + r) / 2.0).round().clamp(-32768, 32767);
        }
      } else {
        final nIn = aligned.lengthInBytes ~/ 2;
        rawMonoSamples = Int16List(nIn);
        for (var i = 0; i < nIn; i++) {
          rawMonoSamples[i] = bdIn.getInt16(i * 2, Endian.little);
        }
      }

      // Step 2: Anti-aliased 3:1 decimation for 48kHz -> 16kHz, with continuous sample carryover
      Int16List pcm16kIn;
      if (captureSampleRate == 16000) {
        pcm16kIn = rawMonoSamples;
      } else if (captureSampleRate == 48000) {
        Int16List allSamples;
        if (carry48k != null && carry48k!.isNotEmpty) {
          allSamples = Int16List(carry48k!.length + rawMonoSamples.length);
          allSamples.setRange(0, carry48k!.length, carry48k!);
          allSamples.setRange(carry48k!.length, allSamples.length, rawMonoSamples);
          carry48k = null;
        } else {
          allSamples = rawMonoSamples;
        }

        final rem = allSamples.length % 3;
        if (rem > 0) {
          carry48k = Int16List.fromList(
            allSamples.sublist(allSamples.length - rem),
          );
          allSamples = Int16List.sublistView(
            allSamples,
            0,
            allSamples.length - rem,
          );
        }

        final outLen = allSamples.length ~/ 3;
        pcm16kIn = Int16List(outLen);
        for (var i = 0; i < outLen; i++) {
          final base = i * 3;
          pcm16kIn[i] =
              ((allSamples[base] + allSamples[base + 1] + allSamples[base + 2]) /
                      3.0)
                  .round()
                  .clamp(-32768, 32767);
        }
      } else {
        final ratio = captureSampleRate / 16000.0;
        final outLen = (rawMonoSamples.length / ratio).floor();
        pcm16kIn = Int16List(outLen);
        for (var i = 0; i < outLen; i++) {
          final srcIdx = i * ratio;
          final i0 = srcIdx.floor();
          final i1 = math.min(rawMonoSamples.length - 1, i0 + 1);
          final frac = srcIdx - i0;
          pcm16kIn[i] =
              (rawMonoSamples[i0] * (1.0 - frac) + rawMonoSamples[i1] * frac)
                  .round()
                  .clamp(-32768, 32767);
        }
      }

      if (pcm16kIn.isEmpty) return;

      double rawSumSq = 0.0;
      for (var i = 0; i < pcm16kIn.length; i++) {
        final v = pcm16kIn[i] / 32768.0;
        rawSumSq += v * v;
      }
      final rawRms = math.sqrt(rawSumSq / pcm16kIn.length);

      if (rawRms > peakRms) peakRms = rawRms;
      if (rawRms > 0.0) hasSeenNonZeroAudio = true;

      // Desktop Studio Audio Pipeline:
      double effectiveGain = 1.0;

      if (isDesktop) {
        // Modern Dual-Rate Speech AGC (WebRTC-style):
        // - Active voice (rawRms >= 0.0015): target ~0.075 RMS, gain 3x..24x
        // - Soft voice (0.0005 .. 0.0015): lift toward ~0.065 RMS, gain 16x..32x
        // - Very soft laptop mic (0.00015 .. 0.0005): lift toward ~0.050 RMS, gain 24x..48x
        // - True ambient silence (< 0.00015): attenuate hiss while keeping runningGain primed
        double desiredGain;
        if (rawRms >= 0.0015) {
          noiseHangover = 3;
          desiredGain = (0.075 / rawRms).clamp(3.0, 24.0);
          final adapt = packetCount < 15
              ? 0.65
              : (desiredGain < runningGain ? 0.45 : 0.28);
          runningGain = runningGain * (1.0 - adapt) + desiredGain * adapt;
          effectiveGain = runningGain;
        } else if (rawRms >= 0.0005) {
          noiseHangover = 3;
          desiredGain = (0.065 / rawRms).clamp(16.0, 32.0);
          final adapt = packetCount < 15
              ? 0.65
              : (desiredGain < runningGain ? 0.45 : 0.32);
          runningGain = runningGain * (1.0 - adapt) + desiredGain * adapt;
          effectiveGain = runningGain;
        } else if (rawRms >= 0.00015) {
          noiseHangover = 3;
          desiredGain = (0.050 / rawRms).clamp(24.0, 48.0);
          final adapt = packetCount < 15 ? 0.60 : 0.32;
          runningGain = runningGain * (1.0 - adapt) + desiredGain * adapt;
          effectiveGain = runningGain;
        } else {
          // True silence/fan floor (< 0.00015): keep short 3-pkt hangover for natural
          // inter-word decay, then clamp to pure 0.0 so zero background noise reaches VAD.
          runningGain = runningGain * 0.92 + 16.0 * 0.08;
          if (noiseHangover > 0) {
            noiseHangover--;
            effectiveGain = runningGain * 0.55;
          } else {
            effectiveGain = 0.0;
          }
        }

        // Peak-limiter guard: ensure frame peak NEVER exceeds 26,000 (prevents harsh distortion)
        if (pcm16kIn.isNotEmpty && effectiveGain > 0.0) {
          int framePeak = 0;
          for (var i = 0; i < pcm16kIn.length; i++) {
            final a = pcm16kIn[i].abs();
            if (a > framePeak) framePeak = a;
          }
          if (framePeak > 0 && framePeak * effectiveGain > 26000) {
            effectiveGain = 26000 / framePeak;
            runningGain = effectiveGain;
          }
        }
      }

      // Watchdog: never leave isAgentSpeaking stuck true after playback finishes.
      if (isAgentSpeaking.value &&
          _speakingEndTimer == null &&
          DateTime.now().isAfter(
              _playbackEndAt.add(const Duration(milliseconds: 800)))) {
        isAgentSpeaking.value = false;
      }

      // The `record` Windows plugin never applies echoCancel (it parses the flag
      // and ignores it), so speakers always bleed into the mic. Bleed scales with
      // whatever is playing right now, so gate the mic against the time-aligned
      // playback level instead of a fixed "loud enough to be the user" threshold:
      // below the gate the agent would hear itself, above it the user is louder
      // than the echo and can barge in without headphones.
      final inPlaybackEchoWindow = isAgentSpeaking.value ||
          DateTime.now().isBefore(
              _playbackEndAt.add(const Duration(milliseconds: 420)));
      if (isDesktop && inPlaybackEchoWindow) {
        final refLevel = samplePlaybackAudioLevel();
        if (refLevel > 0.08) {
          final ratio = rawRms / refLevel;
          // A chunk that lands in a gap between the agent's words reads as near-zero
          // mic energy; ignore it so the estimate never collapses to "no echo".
          if (ratio < _echoCoupling && rawRms > 0.0006) {
            _echoCoupling = ratio;
          } else if (ratio < _echoCoupling * 3.0) {
            // Only nudge upward for readings near the echo floor; a large jump is
            // the user speaking over it, which must not inflate the gate.
            _echoCoupling += (ratio - _echoCoupling) * 0.002;
          }
          _echoCoupling = _echoCoupling.clamp(0.005, 2.0);
        }
        final echoGate = math.max(_echoCoupling * refLevel * 1.7, 0.0004);
        if (rawRms < echoGate) {
          effectiveGain = 0.0;
          noiseHangover = 0;
        } else if (DateTime.now().difference(_lastEchoLogAt) >
            const Duration(seconds: 4)) {
          _lastEchoLogAt = DateTime.now();
          addLog(
            'BARGE-IN',
            'User over echo: rawRms=${rawRms.toStringAsFixed(5)}, ref=${refLevel.toStringAsFixed(3)}, bleed~${(_echoCoupling * refLevel).toStringAsFixed(5)}',
          );
        }
      }

      // Processed mic audio (with smooth AGC gain, sent to Gemini):
      final resampledBytes = Uint8List(pcm16kIn.length * 2);
      final resampledView = ByteData.sublistView(resampledBytes);
      for (var i = 0; i < pcm16kIn.length; i++) {
        final scaled = (pcm16kIn[i] * effectiveGain).round().clamp(-32767, 32767);
        resampledView.setInt16(i * 2, scaled, Endian.little);
      }
      final boostedRms = rawRms * effectiveGain;
      userMicLevel.value = (boostedRms * 2.5).clamp(0.0, 1.0);
      packetCount++;

      if (!loggedFirstPacket) {
        loggedFirstPacket = true;
        addLog('MIC',
            'First PCM packet: ${resampledBytes.lengthInBytes}B @ 16kHz, rawRms=${rawRms.toStringAsFixed(5)}, gain=${effectiveGain.toStringAsFixed(1)}x -> outRms=${boostedRms.toStringAsFixed(4)}');
      }
      if (!loggedFirstVoice && packetCount > 4 && boostedRms > 0.02) {
        loggedFirstVoice = true;
        addLog(
          'MIC',
          'Voice active: rawRms=${rawRms.toStringAsFixed(5)}, gain=${effectiveGain.toStringAsFixed(1)}x -> outRms=${boostedRms.toStringAsFixed(4)}',
        );
      }
      if (packetCount == 50 && peakRms < 0.00002) {
        addLog(
          'MIC',
          'Low mic signal (50 pkts): peakRms=${peakRms.toStringAsFixed(5)}, gain=${effectiveGain.toStringAsFixed(1)}x',
          isError: true,
        );
      }
      // Check hardware `rawRms` (not post-echo-shield `rms`) so playback ducking never
      // triggers false "silent/zero PCM chunks" hardware warnings.
      // Small epsilon (not exactly 0.0): muted/dead streams and a hard noise floor of ~0 count as silent.
      // 15-chunk warning (~240ms); 40-chunk auto-restart to 48kHz.
      // Cold-start grace: WASAPI delivers ~0.0 for the first few hundred ms after
      // (re)open (first packet logged rawRms=0.00000). Ignore that window so a mic
      // that is simply warming up after a long idle is NOT mistaken for a dead
      // device and needlessly switched to 48kHz.
      // Only treat exact-zero PCM (rawRms == 0.0) before any audio has ever been seen
      // as a dead/rejected 16kHz hardware stream; once non-zero audio has arrived,
      // silence during pauses must NOT trigger a 48kHz stream restart.
      final warmedUp = packetCount > 25; // ~400ms @ 100ms chunks
      if (rawRms == 0.0 && !hasSeenNonZeroAudio) {
        if (!warmedUp) {
          silentCount = 0;
        } else {
          silentCount++;
          if (silentCount == 15) {
            addLog('MIC',
                'Warning: 15 zero PCM chunks in a row — mic may be muted or blocked',
                isError: true);
          }
          if (silentCount == 40 && !force48k && !restartingFor48k) {
            restartingFor48k = true;
            addLog('MIC',
                'Dead/zero stream confirmed (40 chunks) — switching mic to 48kHz',
                isError: true);
            Future.microtask(() async {
              if (!isMicActive.value) return;
              _flushPendingPcmToWs();
              _sendAudioStreamEnd();
              await _micSub?.cancel();
              _micSub = null;
              try {
                await _recorder?.stop();
              } catch (_) {}
              await Future.delayed(const Duration(milliseconds: 150));
              if (isMicActive.value) await _startMicStream(force48k: true);
            });
          }
        }
      } else {
        silentCount = 0;
      }

      // Buffer up to ~2.0s (64,000B) during connection handshake so initial speech ("Can you hear me...")
      // is completely preserved if the user starts speaking right away before setup completes.
      // Flush BEFORE trimming so we don't silently drop oldest speech; only trim as last resort.
      if ((!_setupDone && _pendingPcm16kToSend.length > 64000) ||
          (_setupDone && _pendingPcm16kToSend.length > 32000)) {
        _flushPendingPcmToWs();
        final cap = _setupDone ? 32000 : 64000;
        final keep = _setupDone ? 16000 : 64000;
        if (_pendingPcm16kToSend.length > cap) {
          final cur = _pendingPcm16kToSend.takeBytes();
          _pendingPcm16kToSend.add(Uint8List.sublistView(cur, cur.length - keep));
        }
      }
      _pendingPcm16kToSend.add(resampledBytes);
      _flushPendingPcmToWs();
    }

    _micSub = stream.listen(
      (chunk) {
        if (!isMicActive.value) return;
        if (chunk.isEmpty) return;

        // Frame alignment guard: 4 bytes for stereo 16-bit, 2 bytes for mono 16-bit
        final frameBytes = captureChannels * 2;
        Uint8List aligned;
        if (carryBytes != null && carryBytes!.isNotEmpty) {
          final merged = Uint8List(carryBytes!.length + chunk.length);
          merged.setRange(0, carryBytes!.length, carryBytes!);
          merged.setRange(carryBytes!.length, merged.length, chunk);
          carryBytes = null;
          aligned = merged;
        } else {
          aligned = chunk;
        }
        final rem = aligned.length % frameBytes;
        if (rem > 0) {
          carryBytes = Uint8List.fromList(
            aligned.sublist(aligned.length - rem),
          );
          aligned = Uint8List.sublistView(
            aligned,
            0,
            aligned.length - rem,
          );
        }
        if (aligned.lengthInBytes < frameBytes) return;

        processAndQueueAlignedChunk(aligned);
      },
      onError: (e) {
        addLog('MIC', 'Mic stream error: $e', isError: true);
      },
    );
    addLog('MIC',
        'Streaming strict 16kHz PCM audio (${selectedInputDevice.value?.label ?? "Default Mic"})');
  }

  Future<void> _stopMicStream() async {
    await _micSub?.cancel();
    _micSub = null;
    _micStarting = false;
    userMicLevel.value = 0.0;
    try {
      await _recorder?.setOnConfigChanged(null);
    } catch (_) {}
    try {
      await _recorder?.stop();
    } catch (_) {}
    // Flush any captured audio, then end activity, then clear (don't drop speech).
    _flushPendingPcmToWs();
    _sendAudioStreamEnd();
    _pendingPcm16kToSend.clear();
  }

  /// Official Gemini Live `audioStreamEnd`: flush cached audio; send when stream
  /// pauses >1s or end-of-speech (Hybrid VAD); no-op unless live + setup done.
  void _sendAudioStreamEnd() {
    if (!_setupDone || _ws == null || !isConnected.value) return;
    try {
      _ws!.add(jsonEncode({'realtimeInput': {'audioStreamEnd': true}}));
    } catch (_) {}
  }

  Future<void> toggleMic() async {
    init();
    if (isMicActive.value) {
      isMicActive.value = false;
      isAgentSpeaking.value = false;
      agentAudioLevel.value = 0.0;
      await _stopMicStream();
      await disconnectLive();
      addLog('MIC', 'Live microphone disabled');
      return;
    }

    if (apiKey.value.isEmpty) {
      addLog('MIC', 'Missing Gemini API key — configure key first',
          isError: true);
      turns.add(GeminiTranscriptTurn(
        id: '${DateTime.now().microsecondsSinceEpoch}_key_err',
        role: 'agent',
        text:
            'Please set your Gemini API Key first (Open Sidebar ? User ? Gemini API Key) to start Live Voice.',
        timestamp: DateTime.now(),
      ));
      return;
    }

    isMicActive.value = true;
    await connectLive(withAudio: true);
  }

  List<Map<String, dynamic>> _buildSafeLiveTools() {
    if (!enableLivePcTools.value) return const [];
    // Gemini 4 Live requires NON_BLOCKING when thinkingLevel is LOW (deepThinking ON),
    // and supports BLOCKING when thinkingLevel is MINIMAL (deepThinking OFF).
    return _pcTools.buildDeclarations(nonBlocking: deepThinking.value);
  }

  /// Zero-latency real-time semantic + prosody mood & gesture choreographer.
  /// Inspects only the trailing clause so mid-turn mood shifts work cleanly.
  void _inferRealtimeAvatarMoodFromText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final tail =
        trimmed.length > 100 ? trimmed.substring(trimmed.length - 100) : trimmed;
    final lower = tail.toLowerCase();
    String? nextMood;
    String? nextGesture;

    if (RegExp(r'\b(haha|hehe|lol|yay|awesome|amazing|great|wonderful|love|happy|glad)\b')
        .hasMatch(lower)) {
      nextMood = 'happy';
      nextGesture =
          lower.contains('haha') || lower.contains('hehe') ? 'giggle' : 'nod';
    } else if (RegExp(
            r'\b(doubt|suspicious|skeptical|smug|yeah right)\b|\b(really|seriously)\?')
        .hasMatch(lower)) {
      nextMood = 'jito';
      nextGesture = 'tilt';
    } else if (RegExp(
            r'\b(wow|whoa|really|unbelievable|incredible|seriously)\b|\?!|!')
        .hasMatch(lower)) {
      nextMood = 'surprised';
      nextGesture = 'surprise';
    } else if (RegExp(
            r'\b(sorry|sad|unfortunately|apologize|afraid|bad news)\b')
        .hasMatch(lower)) {
      nextMood = 'sad';
      nextGesture = 'tilt';
    } else if (RegExp(
            r'\b(hmm|let me think|thinking|consider|well)\b')
        .hasMatch(lower)) {
      nextMood = 'thinking';
      nextGesture = 'think';
    } else if (RegExp(
            r'\b(hello|hi|hey|welcome|greetings)\b')
        .hasMatch(lower)) {
      nextMood = 'happy';
      nextGesture = 'greet';
    } else if (RegExp(r'\b(wink|secret|bet|playful)\b').hasMatch(lower)) {
      nextMood = 'wink';
      nextGesture = 'wink';
    } else if (RegExp(r'\b(shy|blush|flattered)\b')
        .hasMatch(lower)) {
      nextMood = 'shy';
      nextGesture = 'shy';
    }

    if (nextMood != null &&
        (nextMood != avatarMood.value || nextGesture != avatarGesture.value)) {
      avatarMood.value = nextMood;
      avatarGesture.value = nextGesture ?? 'nod';
      avatarMoodSeq.value++;
    }
  }

  Future<void> connectLive({bool withAudio = true, bool isResume = false}) async {
    if (isConnecting.value || apiKey.value.isEmpty) return;
    isConnecting.value = true;
    _intentionalDisconnect = false;
    final targetModel = _liveWsModelId;
    try {
      final wasMicRunning = _micSub != null;
      await disconnectLive(
        silent: true,
        clearResumption: !isResume,
        keepAudioOut: withAudio && _audioOutReady,
      );
      if (wasMicRunning && withAudio) {
        await Future.delayed(const Duration(milliseconds: 150));
      }
      if (withAudio) {
        _initAudioOutput();
        // NOTE: Do not start the mic here. The single awaited start below
        // (after ws.listen) is the only entry point — starting it here as an
        // unawaited future raced with that call and produced two concurrent
        // startStream() calls on one AudioRecorder (dead/distorted mic).
      }
      final uri = Uri.parse(
        'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent?key=${Uri.encodeComponent(apiKey.value)}',
      );
      addLog('LIVE', 'Connecting $targetModel (v1beta)...');
      _setupDone = false;
      _activeToolCalls = 0;
      final ws = await WebSocket.connect(uri.toString())
          .timeout(const Duration(seconds: 12));
      _ws = ws;

      isConnected.value = true;
      addLog('LIVE',
          'Connected (${selectedVoice.value} · ${activeEmotion.shortTag})');
      addLog('CONFIG',
          'Lang: ${activeLanguage.label} (${selectedLanguageId.value}) | Persona: ${activePersona.name}');

      final generationConfig = <String, dynamic>{
        'responseModalities': ['AUDIO'],
        'mediaResolution': 'MEDIA_RESOLUTION_MEDIUM',
        'temperature': activeEmotion.temperature,
        'speechConfig': {
          'voiceConfig': {
            'prebuiltVoiceConfig': {
              'voiceName': selectedVoice.value,
            }
          }
        },
        'thinkingConfig': {
          'thinkingLevel': deepThinking.value ? 'LOW' : 'MINIMAL',
        },
      };

      if (enableLivePcTools.value) {
        await _pcTools
            .ensureMcpReady(log: addLog)
            .timeout(const Duration(seconds: 4), onTimeout: () => false);
      }
      final safeTools = _buildSafeLiveTools();
      final toolCount = safeTools.isNotEmpty
          ? ((safeTools.first['functionDeclarations'] as List?)?.length ?? 0)
          : 0;
      addLog('LIVE',
          'Tools: $toolCount (${deepThinking.value ? "NON_BLOCKING" : "BLOCKING"})');
      final subCfg = SubagentProviderService.instance.activeConfig;
      if (SubagentProviderService.instance.isSubagentActive) {
        addLog('SUBAGENT', 'Active: ${subCfg.presetId} (${subCfg.model})');
      }

      // Snappy conversational Gemini Live config:
      // High start/end VAD sensitivity + 380ms silence turn-taking gives instant
      // natural voice-assistant responsiveness without chopping sentences or waiting 1s+.
      final setupPayload = {
        'setup': {
          'model': targetModel,
          'generationConfig': generationConfig,
          if (withAudio) 'inputAudioTranscription': {},
          if (withAudio) 'outputAudioTranscription': {},
          'sessionResumption': isResume && _resumptionHandle != null
              ? {'handle': _resumptionHandle}
              : {},
          'contextWindowCompression': {
            'triggerTokens': 104857,
            'slidingWindow': {
              'targetTokens': 52428,
            },
          },
          // Real-time VAD configuration (Google Gemini Live Official Specification):
          // - startOfSpeechSensitivity: HIGH (quieter mics need higher sensitivity to trigger start-of-speech);
          //   prefixPaddingMs protects soft onset from being clipped
          // - prefixPaddingMs: 300 to retain 300ms pre-speech buffer
          // - endOfSpeechSensitivity: LOW to avoid premature cut-offs on natural mid-sentence pauses
          // - silenceDurationMs: 800 (longer tolerance; avoids cutting off mid-sentence pauses)
          // - activityHandling: START_OF_ACTIVITY_INTERRUPTS to allow clean barge-in
          'realtimeInputConfig': {
            'automaticActivityDetection': {
              'disabled': false,
              'startOfSpeechSensitivity': 'START_SENSITIVITY_HIGH',
              'endOfSpeechSensitivity': 'END_SENSITIVITY_LOW',
              'prefixPaddingMs': 300,
              'silenceDurationMs': 600,
            },
            'activityHandling': 'START_OF_ACTIVITY_INTERRUPTS',
          },
          'systemInstruction': {
            'parts': [
              {
                'text': GeminiPromptComposer.buildSystemInstruction(
                  persona: activePersona,
                  emotion: activeEmotion,
                  voiceName: selectedVoice.value,
                  languageId: selectedLanguageId.value,
                  activeLanguage: activeLanguage,
                  enablePcTools: enableLivePcTools.value,
                  mcpDriverInstructions: _pcTools.mcpInstructions,
                ),
              }
            ]
          },
          if (safeTools.isNotEmpty) 'tools': safeTools,
        }
      };
      ws.add(jsonEncode(setupPayload));

      ws.listen(
        (raw) {
          if (!identical(_ws, ws)) return;
          _handleWsMessage(raw);
        },
        onError: (err) {
          if (!identical(_ws, ws)) return;
          addLog('LIVE', 'WebSocket error: $err', isError: true);
          isConnected.value = false;
          isMicActive.value = false;
          _stopMicStream();
        },
        onDone: () {
          if (!identical(_ws, ws)) return;
          final code = ws.closeCode;
          final reason = ws.closeReason ?? '';
          addLog('LIVE', 'Live WebSocket closed (code=$code $reason)',
              isError: code != null && code != 1000);
          final hadMic = isMicActive.value;
          isConnected.value = false;
          final lowerReason = reason.toLowerCase();
          final isQuotaOrBilling = lowerReason.contains('quota') ||
              lowerReason.contains('billing') ||
              lowerReason.contains('exceeded');
          if (!_intentionalDisconnect &&
              code == 1011 &&
              !isQuotaOrBilling &&
              !_retried1011) {
            _retried1011 = true;
            _resumptionHandle = null;
            _pendingContextCarryover = true;
            addLog('LIVE', 'Server 1011 — reconnecting clean session...');
            Future.delayed(const Duration(milliseconds: 600), () {
              if (!_intentionalDisconnect && !isConnected.value) {
                connectLive(withAudio: hadMic, isResume: false);
              }
            });
            return;
          }
          // Never auto-resume on terminal failures; retrying a quota/billing
          // (1011) or invalid-payload (1007)/auth (1008) error only loops forever
          // and burns more quota. Only resume on transient closes.
          final noAutoResume = code == null ||
              code == 1000 ||
              code == 1007 ||
              code == 1008 ||
              code == 1011;
          if (!_intentionalDisconnect &&
              _resumptionHandle != null &&
              !noAutoResume) {
            addLog('LIVE', 'Auto-resuming session...');
            Future.delayed(const Duration(milliseconds: 400), () {
              if (!_intentionalDisconnect && !isConnected.value) {
                connectLive(withAudio: hadMic, isResume: true);
              }
            });
            return;
          }
          isMicActive.value = false;
          _stopMicStream();
        },
      );

      if (withAudio && isMicActive.value && _micSub == null) {
        await _startMicStream();
      }
      isConnecting.value = false;
    } catch (e) {
      isConnecting.value = false;
      isConnected.value = false;
      isMicActive.value = false;
      await _stopMicStream();
      addLog('LIVE', 'Connection failed: $e', isError: true);
    }
  }

  Future<void> reconnectLive() async {
    if (!isConnected.value) return;
    // A reconnect keeps the audio player alive (keepAudioOut), so anything still
    // queued there from the old session keeps playing into the new one: the
    // cut-off words of the previous answer leak past the switch, and the new
    // answer lands on top of them.
    _flushAudioOutput();
    // Every reconnect here is a config change (voice, persona, acting mode,
    // language, thinking) and a fresh session starts with no memory of the
    // conversation, so re-seed its tail instead of losing where you were.
    _pendingContextCarryover = true;
    await connectLive(withAudio: isMicActive.value);
  }

  Future<void> disconnectLive({
    bool silent = false,
    bool clearResumption = true,
    bool keepAudioOut = false,
  }) async {
    _intentionalDisconnect = clearResumption;
    if (clearResumption) _resumptionHandle = null;
    _speakingEndTimer?.cancel();
    _wordSyncTicker?.cancel();
    _userPopInTimer?.cancel();
    _liveVisionTimer?.cancel();
    _liveVisionTimer = null;
    _liveVisionBusy = false;
    _activeUserPopInTurnId = null;
    _pendingUserFullText = '';
    _userRevealedWordCount = 0;
    _activeAgentTurnId = null;
    _pendingAgentFullText = '';
    _playbackTurnStartAt = null;
    _playbackEndAt = DateTime.fromMillisecondsSinceEpoch(0);
    _audioEnvelope.clear();
    _setupDone = false;
    await _stopMicStream();
    try {
      await _ws?.close();
    } catch (_) {}
    _ws = null;
    isConnected.value = false;
    _pcTools.clearPendingRemote();
    if (!silent) {
      isConnecting.value = false;
    }
    isAgentSpeaking.value = false;
    agentAudioLevel.value = 0.0;
    if (_audioOutReady && !keepAudioOut) {
      try {
        _audioOut?.uninit();
      } catch (_) {}
      _audioOutReady = false;
    }
    if (!silent) {
      addLog('LIVE', 'Disconnected');
    }
  }

  Timer? _wordSyncTicker;
  String _lastInterimUserText = '';

  /// Exact port of `appendTranscriptFragment` from our Web App's `useLiveVoice.ts` (line 43):
  /// Gemini Live `inputTranscription` and `outputTranscription` chunks are BPE token
  /// fragments that ALREADY carry their own leading space when starting a new word.
  /// Concatenating directly prevents splitting multi-syllable words ("hel" + "lo") into broken text!
  String _appendTranscriptFragment(String existing, String fragment) {
    if (fragment.isEmpty) return existing;
    if (existing.isEmpty) return fragment.trimLeft();
    return existing + fragment;
  }

  /// Exact port of `useLiveVoice.ts` audio-clock word-by-word pop-in sync:
  /// Computes exact playback progress from `_playbackTurnStartAt -> _playbackEndAt`
  /// and progressively reveals words directly into `turns[idx].text` (when karaokeMode
  /// is false) AND `syncedWords` (when karaokeMode is true), so EVERY Flutter HUD widget
  /// renders true word-by-word pop-in locked 1:1 to the 24kHz speaker audio!
  void _startWordSyncTicker() {
    if (_wordSyncTicker?.isActive == true) return;
    _wordSyncTicker = Timer.periodic(const Duration(milliseconds: 55), (timer) {
      final agentId = _activeAgentTurnId;
      if (turns.isEmpty || agentId == null) {
        timer.cancel();
        return;
      }
      final idx = turns.lastIndexWhere((t) => t.id == agentId);
      if (idx == -1) {
        timer.cancel();
        return;
      }
      final agentTurn = turns[idx];
      final fullText = _pendingAgentFullText.trim();
      final wordsList = fullText
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      final total = wordsList.length;
      totalWords.value = total;
      if (total == 0) return;

      final now = DateTime.now();
      final remainingMs = _playbackEndAt.difference(now).inMilliseconds;
      if (remainingMs <= 0 && !agentTurn.isStreaming) {
        syncedWords.value = total;
        if (agentTurn.text != fullText) {
          turns[idx] = agentTurn.copyWith(text: fullText);
        }
        turns.refresh();
        timer.cancel();
        return;
      }

      // Compute exact audio playback progress (0.0 .. 1.0) matching useLiveVoice.ts line 305-316
      final turnStart = _playbackTurnStartAt;
      int targetCount;
      if (turnStart != null && _playbackEndAt.isAfter(turnStart)) {
        final totalAudioMs =
            math.max(250, _playbackEndAt.difference(turnStart).inMilliseconds);
        final elapsedMs =
            math.max(0, now.difference(turnStart).inMilliseconds);
        final progress = (elapsedMs / totalAudioMs).clamp(0.0, 1.0);
        targetCount = (progress * total).ceil().clamp(1, total);
      } else {
        targetCount = math.min(total, syncedWords.value + 1);
      }

      // Advance smoothly one word at a time toward the audio-clock target
      if (syncedWords.value < targetCount) {
        final nextCount = math.min(total, syncedWords.value + 1);
        syncedWords.value = nextCount;
        final visibleText = karaokeMode.value
            ? fullText
            : wordsList.take(nextCount).join(' ');
        if (turns[idx].text != visibleText) {
          turns[idx] = turns[idx].copyWith(text: visibleText);
        }
        turns.refresh();
      }
    });
  }

  /// Exact port of `useLiveVoice.ts` lines 347-377:
  /// Progressive 65ms word-by-word pop-in reveal for User speech turns tracked by turn ID
  /// so even if the Agent starts replying 40ms later, the User's words still visibly
  /// pop in smoothly word-by-word instead of getting aborted on Frame 1!
  void _startUserPopInTicker() {
    if (_userPopInTimer?.isActive == true) return;
    _userPopInTimer = Timer.periodic(const Duration(milliseconds: 65), (timer) {
      final userId = _activeUserPopInTurnId;
      if (turns.isEmpty || userId == null) {
        timer.cancel();
        return;
      }
      final idx = turns.lastIndexWhere((t) => t.id == userId);
      if (idx == -1) {
        timer.cancel();
        return;
      }
      final allWords = _pendingUserFullText
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      if (allWords.isEmpty) {
        timer.cancel();
        return;
      }
      if (_userRevealedWordCount < allWords.length) {
        _userRevealedWordCount++;
        final visibleText = allWords.take(_userRevealedWordCount).join(' ');
        userSyncedWords.value = _userRevealedWordCount;
        if (turns.last.id == userId) {
          totalWords.value = allWords.length;
          syncedWords.value = _userRevealedWordCount;
        }
        turns[idx] = turns[idx].copyWith(text: visibleText);
        turns.refresh();
      }
      if (_userRevealedWordCount >= allWords.length) {
        turns[idx] = turns[idx].copyWith(
          text: _pendingUserFullText.trim(),
          isStreaming: false,
        );
        turns.refresh();
        timer.cancel();
      }
    });
  }

  void _flushPendingUserPopIn({bool finalize = true}) {
    _userPopInTimer?.cancel();
    final userId = _activeUserPopInTurnId;
    if (turns.isNotEmpty &&
        userId != null &&
        _pendingUserFullText.trim().isNotEmpty) {
      final idx = turns.lastIndexWhere((t) => t.id == userId);
      if (idx != -1) {
        final full = _pendingUserFullText.trim();
        final wordCount =
            full.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
        _userRevealedWordCount = wordCount;
        userSyncedWords.value = wordCount;
        turns[idx] = turns[idx].copyWith(
          text: full,
          isStreaming: finalize ? false : turns[idx].isStreaming,
        );
        turns.refresh();
      }
    }
    if (finalize) {
      _activeUserPopInTurnId = null;
      _pendingUserFullText = '';
      _userRevealedWordCount = 0;
    }
  }

  bool _loggedUserTurnRx = false;
  bool _loggedAgentTurnRx = false;
  bool _hasOutputTranscriptionInTurn = false;

  void _handleWsMessage(dynamic raw) {
    try {
      final decoded =
          jsonDecode(raw is List<int> ? utf8.decode(raw) : raw.toString());
      if (decoded is! Map<String, dynamic>) return;

      if (decoded['error'] != null) {
        addLog('LIVE', 'Server error: ${decoded['error']}', isError: true);
        return;
      }

      if (decoded.containsKey('setupComplete')) {
        _setupDone = true;
        _loggedUserTurnRx = false;
        _loggedAgentTurnRx = false;
        _hasOutputTranscriptionInTurn = false;
        _retried1011 = false;
        addLog('LIVE', 'Session setup complete — ready for instant voice');
        _flushPendingPcmToWs(force: true);
        if (liveScreenStream.value) _startLiveVisionTimer();
        if (_pendingContextCarryover) {
          _pendingContextCarryover = false;
          _sendCarryoverContext();
        }
        if (_pendingTextPrompt != null) {
          final queued = _pendingTextPrompt!;
          _pendingTextPrompt = null;
          _ws?.add(jsonEncode({
            'clientContent': {
              'turns': [
                {
                  'role': 'user',
                  'parts': [
                    {'text': queued}
                  ]
                }
              ],
              'turnComplete': true,
            }
          }));
        }
        _flushPendingPcmToWs(force: true);
        return;
      }

      final resumption = decoded['sessionResumptionUpdate'];
      if (resumption is Map<String, dynamic>) {
        final newHandle = resumption['newHandle']?.toString();
        if (newHandle != null && newHandle.isNotEmpty) {
          _resumptionHandle = newHandle;
        }
      }

      final goAway = decoded['goAway'];
      if (goAway is Map<String, dynamic>) {
        addLog('LIVE', 'Server goAway (${goAway['timeLeft'] ?? ''}) — resuming');
        if (_resumptionHandle != null) {
          final hadMic = isMicActive.value;
          Future.microtask(() => connectLive(withAudio: hadMic, isResume: true));
        }
      }

      final toolCall = decoded['toolCall'];
      if (toolCall is Map<String, dynamic>) {
        final calls = toolCall['functionCalls'];
        if (calls is List) {
          _handleToolCalls(calls);
        }
      }
      if (decoded['toolCallCancellation'] != null) {
        addLog('TOOL', 'toolCallCancellation: ${decoded['toolCallCancellation']}',
            isError: true);
      }

      final serverContent = decoded['serverContent'];
      if (serverContent is Map<String, dynamic>) {
        if (serverContent['interrupted'] == true) {
          addLog('BARGE-IN', 'User interrupted — flushing audio queue');
          _loggedAgentTurnRx = false;
        _hasOutputTranscriptionInTurn = false;
          _flushAudioOutput();
          _finalizeAgentTurn();
        }

        // 1. REAL-TIME USER WORD-BY-WORD POP-IN TRANSCRIPTION
        // Exact match with server.ts lines 375-384:
        // Prefer inputTranscription.text (incremental BPE fragments), fallback to interimInputTranscription.text
        final finalInput = serverContent['inputTranscription'] ??
            serverContent['input_transcription'] ??
            serverContent['inputAudioTranscription'] ??
            decoded['inputTranscription'];
        final interimInput = serverContent['interimInputTranscription'] ??
            serverContent['interim_input_transcription'] ??
            decoded['interimInputTranscription'];

        if (finalInput is Map<String, dynamic> && finalInput['text'] is String) {
          final chunk = finalInput['text'] as String;
          final isDone =
              finalInput['finished'] == true || finalInput['isFinal'] == true;
          if (chunk.isNotEmpty || isDone) {
            if (!_loggedUserTurnRx && chunk.trim().isNotEmpty) {
              _loggedUserTurnRx = true;
              addLog('USER', 'Live heard: "${chunk.trim()}"...');
            }
            _appendUserTranscript(
              chunk,
              isFinal: isDone,
              isReplaceSnapshot: false,
            );
          }
        } else if (interimInput is Map<String, dynamic> &&
            interimInput['text'] is String) {
          final interimText = interimInput['text'] as String;
          if (interimText.isNotEmpty) {
            if (!_loggedUserTurnRx) {
              _loggedUserTurnRx = true;
              addLog('USER', 'Interim heard: "${interimText.trim()}"...');
            }
            _appendUserTranscript(
              interimText,
              isFinal: false,
              isReplaceSnapshot: true,
            );
          }
        }

        // 2. REAL-TIME AGENT WORD-BY-WORD POP-IN TRANSCRIPTION
        final outputTx = serverContent['outputTranscription'] ??
            serverContent['output_transcription'] ??
            serverContent['outputAudioTranscription'] ??
            decoded['outputTranscription'];
        var sentAgentText = false;
        if (outputTx is Map<String, dynamic> && outputTx['text'] is String) {
          final chunk = outputTx['text'] as String;
          if (chunk.isNotEmpty && !chunk.contains('call:thinker') && !chunk.contains('thinker_agent')) {
            if (!_loggedAgentTurnRx) {
              _loggedAgentTurnRx = true;
              _loggedUserTurnRx = false;
            }
            _appendAgentChunk(chunk);
            _hasOutputTranscriptionInTurn = true;
            sentAgentText = true;
          }
        }

        final modelTurn = serverContent['modelTurn'];
        if (modelTurn is Map<String, dynamic>) {
          final parts = modelTurn['parts'];
          if (parts is List) {
            final textBuf = StringBuffer();
            for (final p in parts) {
              if (p is! Map<String, dynamic>) continue;
              if (p['thought'] == true) continue;
              if (p['functionCall'] is Map<String, dynamic>) {
                _handleToolCalls([p['functionCall']]);
                continue;
              }
              if (!sentAgentText &&
                  !_hasOutputTranscriptionInTurn &&
                  p['text'] is String) {
                final txt = p['text'] as String;
                if (!txt.contains('call:thinker') && !txt.contains('thinker_agent')) {
                  textBuf.write(txt);
                }
              }
              final inlineData = p['inlineData'];
              if (inlineData is Map<String, dynamic> &&
                  inlineData['data'] is String) {
                if (!_loggedAgentTurnRx) {
                  _loggedAgentTurnRx = true;
                  _loggedUserTurnRx = false;
                }
                isAgentSpeaking.value = true;
                final bytes = base64Decode(inlineData['data'] as String);
                _pushPcm24kAudio(bytes);
                _startWordSyncTicker();
              }
            }
            if (textBuf.isNotEmpty) {
              _appendAgentChunk(textBuf.toString());
            }
          }
        }

        if (serverContent['turnComplete'] == true) {
          final wasSilent = !_loggedAgentTurnRx && _activeToolCalls == 0;
          _loggedUserTurnRx = false;
          _loggedAgentTurnRx = false;
        _hasOutputTranscriptionInTurn = false;
          if (_activeToolCalls == 0) {
            _finalizeAgentTurn();
            if (!wasSilent) {
              _reinforceLockedEmotion();
            }
          }
          if (wasSilent) {
            if (_pendingVerification &&
                _currentGoal != null &&
                _currentGoal!.isNotEmpty &&
                _silentTurnNudges < 2 &&
                _ws != null &&
                isConnected.value) {
              _silentTurnNudges++;
              addLog('LIVE',
                  'Server turnComplete (silent) — nudging to continue ($_silentTurnNudges/2)');
              _ws!.add(jsonEncode({
                'clientContent': {
                  'turns': [
                    {
                      'role': 'user',
                      'parts': [
                        {
                          'text':
                              '[CONTINUE_TASK]: You stopped silently before completing "$_currentGoal". Continue executing the next required tool call or report the verified status.',
                        }
                      ],
                    }
                  ],
                  'turnComplete': true,
                }
              }));
            } else {
              addLog('LIVE', 'Server turnComplete (silent/empty)');
            }
          }
        }
      }

      if (decoded['interactionStatus'] == 'IDLE') {
        _finalizeAgentTurn();
      }
      // IN_PROGRESS = model is thinking/running tools in background — do NOT
      // set isAgentSpeaking=true here, otherwise the user's mic gets ducked
      // while the model is silently thinking.
    } catch (e) {
      addLog('WS', 'Parse error: $e', isError: true);
    }
  }

  Future<void> _handleToolCalls(List<dynamic> calls) async {
    final wsAtCall = _ws;
    _activeToolCalls++;
    try {
      final responses = <Map<String, dynamic>>[];
      var hadUnverifiedStateChange = false;
      var hadVerifiedSuccess = false;
      for (final c in calls) {
        if (c is! Map<String, dynamic>) continue;
        final id = c['id']?.toString() ?? '';
        final name = c['name']?.toString() ?? '';
        final args = (c['args'] is Map<String, dynamic>)
            ? c['args'] as Map<String, dynamic>
            : <String, dynamic>{};
        addLog('TOOL', 'Calling $name($args)');
        final sortedKeys = args.keys.toList()..sort();
        final normalizedArgs = {for (final k in sortedKeys) k: args[k]};
        // Normalize snapshot-scoped token prefixes (s0000001c:2 -> s*:2) so
        // repeating the same element across refreshes is still caught.
        final callKey = '$name:${jsonEncode(normalizedArgs)}'
            .replaceAll(RegExp(r's[0-9a-fA-F]{6,}:'), 's*:');
        if (_lastToolCallKey == callKey) {
          _lastToolCallCount++;
        } else {
          _lastToolCallKey = callKey;
          _lastToolCallCount = 1;
        }
        if (_lastToolCallCount >= 3) {
          final blockedMsg =
              'STOP REPEATING "$name" with identical arguments ($_lastToolCallCount times). Do not blindly repeat; re-observe fresh state first (get_window_state since:"latest" / get_browser_state / verify_state), then choose a different next step (e.g. target_id + tab_id, delivery_mode, input_route dom_event, scroll, native click).';
          addLog('TOOL', blockedMsg, isError: true);
          responses.add({
            'id': id,
            'name': name,
            'response': {'result': blockedMsg},
          });
          continue;
        }
        final sw = Stopwatch()..start();
        var result = await _pcTools.execute(
          name,
          args,
          remoteSessionId: activeRemoteSessionId,
          log: (tag, msg, {isError = false}) {
            addLog(tag, msg, isError: isError);
            if (tag == 'SUBAGENT') {
              _appendSubagentProgress(msg, isError: isError);
            }
          },
        );
        sw.stop();
        final ms = sw.elapsedMilliseconds;
        final dur = ms >= 1000
            ? '${(ms / 1000).toStringAsFixed(2)}s'
            : '${ms}ms';
        if (result.startsWith(GeminiPcTools.mcpMediaPrefix)) {
          try {
            final payload = jsonDecode(
                    result.substring(GeminiPcTools.mcpMediaPrefix.length))
                as Map<String, dynamic>;
            final images = (payload['images'] as List?) ?? const [];
            var sentFrames = 0;
            for (final im in images) {
              if (im is! Map) continue;
              final b64 = (im['data']?.toString() ?? '').trim();
              final mime = im['mimeType']?.toString() ?? 'image/png';
              if (b64.isNotEmpty && !b64.contains('\n') && !b64.contains(' ')) {
                if (await _sendRealtimeVideoFrame(wsAtCall, mime, b64) != null) {
                  sentFrames++;
                }
              }
            }
            result = payload['text']?.toString() ?? '';
            addLog('TOOL',
                '$name ($dur) -> sent $sentFrames MCP vision frame(s), ${result.length}B text');
          } catch (e) {
            result = 'MCP media parse error: $e';
            addLog('TOOL', '$name ($dur) -> $result', isError: true);
          }
        } else {
          final isToolErr = isErrorResult(result);
          final preview = result.replaceAll('\n', ' ');
          addLog(
            'TOOL',
            '$name ($dur) -> ${preview.length > 140 ? '${preview.substring(0, 140)}...' : preview}',
            isError: isToolErr,
          );
        }
        // Classify on the original result before annotation.
        final classification = classifyToolResult(name, result);
        // Auto-observe: on a non-verified state-changing action, fetch fresh UI
        // state in the same turn so the model can verify/replan without a
        // separate round-trip (mini orchestration loop).
        if (isStateChangingTool(name) &&
            classification != 'verified' &&
            classification != 'accepted') {
          final obs = await _autoObserve(name, args, wsAtCall: wsAtCall);
          if (obs != null) {
            result = '$result\n[AUTO-OBSERVATION after $name]:\n$obs';
          }
          await Future.delayed(const Duration(milliseconds: 150));
        }
        result = applyVerificationAndRecoveryPolicy(name, result);
        _recordWorkingMemory(name, args, result);
        if (isStateChangingTool(name)) {
          if (isVerifiedResult(result)) {
            hadVerifiedSuccess = true;
          } else if (isUnverifiedResult(result) || isErrorResult(result) || isStaleResult(result)) {
            hadUnverifiedStateChange = true;
          }
        }
        // NOTE: a read-only re-observation does NOT clear _lastToolCallKey/
        // _lastToolCallCount/_recoveryAttempts; recovery reset happens inside
        // applyVerificationAndRecoveryPolicy on verified success.
        responses.add({
          'id': id,
          'name': name,
          'response': {'result': result},
        });
      }
      // Verification gate + persistent goal re-injection (Phase 3).
      if (hadVerifiedSuccess && !hadUnverifiedStateChange) {
        _pendingVerification = false;
      }
      if (hadUnverifiedStateChange) {
        _pendingVerification = true;
      }
      if (_workingMemoryStepCount > 0 &&
          _workingMemoryStepCount % 5 == 0 &&
          _currentGoal != null &&
          _currentGoal!.isNotEmpty) {
        final target = _pcTools.lastCuaTarget;
        final targetLine = target != null
            ? '\nActive Target: pid=${target.pid}, window_id=${target.windowId}'
            : '';
        final ledger = _workingMemory.isNotEmpty
            ? '\nRecent Steps:\n${_workingMemory.join('\n')}'
            : '';
        final verifyLine = _pendingVerification
            ? '\nA state-changing action is still UNVERIFIED. Visually confirm the screenshot before claiming success.'
            : '';
        // Re-inject compact working memory so context compression/long turns
        // never erase what succeeded, what failed, or what remains.
        _injectDirectorUpdate(
          '[WORKING MEMORY — do not acknowledge]: '
          'Goal: "$_currentGoal"$targetLine$ledger$verifyLine\n'
          'Rule: Never repeat a NO_CHANGE/ERROR step. FRAME_SENT is NOT success — visually inspect the screenshot to verify the expected result before claiming done.',
        );
      }
      if (wsAtCall != null &&
          identical(_ws, wsAtCall) &&
          isConnected.value &&
          responses.isNotEmpty) {
        wsAtCall.add(jsonEncode({
          'toolResponse': {'functionResponses': responses}
        }));
      }
      if (!SubagentProviderService.instance.isSubagentActive &&
          SubagentProviderService.instance.activeConfig.isConfigured &&
          isConnected.value) {
        Future.delayed(const Duration(milliseconds: 500), () {
          if (isConnected.value &&
              !SubagentProviderService.instance.isSubagentActive) {
            reconnectLive();
          }
        });
      }
    } finally {
      if (_activeToolCalls > 0) _activeToolCalls--;
      // Flush any mic audio buffered while the tool(s) were running.
      if (_activeToolCalls == 0) _flushPendingPcmToWs();
    }
  }

  void _sendCarryoverContext() {
    if (_ws == null || !isConnected.value) return;
    // Only what the user said. Carrying your own previous replies teaches the new
    // session the old voice: after a persona, voice or acting-mode change the model
    // copies the demonstrated style instead of the systemInstruction it was just
    // given, which is exactly what makes a switch feel like it never happened.
    final recent = turns
        .where((t) =>
            t.role == 'user' && !t.isStreaming && t.text.trim().isNotEmpty)
        .toList();
    if (recent.isEmpty) return;
    final tail = recent.length > 8 ? recent.sublist(recent.length - 8) : recent;
    final payloadTurns = tail
        .map((t) => {
              'role': t.role == 'user' ? 'user' : 'model',
              'parts': [
                {'text': t.text.trim()}
              ],
            })
        .toList();
    try {
      _ws!.add(jsonEncode({
        'clientContent': {
          'turns': payloadTurns,
          'turnComplete': false,
        }
      }));
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Action reliability: dispatched != verified; bounded recovery.
  // Smallest safe policy — does NOT rewrite transcripts, NOT block Gemini speech,
  // NOT touch mic/audio, NOT weaken PcSecurityGuard or confirmation.
  // ---------------------------------------------------------------------------

  static const int kMaxRecoveryAttempts = 2;

  static const Set<String> kReadOnlyTools = {
    'get_window_state', 'get_browser_state', 'get_desktop_state', 'list_windows',
    'list_apps', 'get_accessibility_tree', 'get_guide', 'get_agent_cursor_state',
    'get_cursor_position', 'get_screen_size', 'clipboard_read', 'verify_state',
    'system_stats', 'read_file', 'search_files', 'web_fetch', 'get_session',
    'list_sessions', 'get_config', 'get_recording_state', 'get_screenshot',
    'screenshot', 'page', 'get_browser_state_since', 'get_window_state_since',
    'camera', 'read', 'grep',
  };

  static const Set<String> kStateChangingTools = {
    'click', 'double_click', 'right_click', 'set_value', 'type_text', 'press_key',
    'hotkey', 'scroll', 'drag', 'move_cursor', 'run_steps', 'browser_click',
    'browser_type', 'browser_select', 'browser_navigate', 'browser_dialog',
    'browser_set_input_files', 'browser_pointer', 'browser_motion_policy',
    'launch_app', 'kill_app', 'bring_to_front', 'set_window_frame', 'invoke_menu',
    'run_shell_command', 'write_file', 'sleep_pc', 'lock_workstation',
    'volume_control', 'clipboard_write', 'run_script',
    'set_agent_cursor_enabled',
  };

  static bool isReadOnlyTool(String name) => kReadOnlyTools.contains(name);

  static bool isStateChangingTool(String name) =>
      kStateChangingTools.contains(name);

  static bool isErrorResult(String result) {
    final r = result.toLowerCase();
    return result.startsWith('ERROR:') ||
        r.contains('"status":"refused"') ||
        r.contains('"status": "refused"') ||
        r.contains('"iserror": true') ||
        r.contains('"iserror":true') ||
        r.contains('mcp call') && r.contains('failed') ||
        r.contains('unknown tool') ||
        r.contains('tool error') ||
        r.contains('refused') ||
        r.contains('timed out') ||
        r.contains('timeout') ||
        r.contains('not found') ||
        r.contains('failed:');
    // NOTE: CONFIRMATION_REQUIRED is intentionally NOT a recovery 'failed':
    // PcSecurityGuard asks for user confirmation; do not blindly re-observe/retry.
  }

  static bool isStaleResult(String result) {
    final r = result.toLowerCase();
    return r.contains('stale_element_token') ||
        r.contains('browser_ref_stale') ||
        r.contains('window_not_found') ||
        r.contains('is out of range') ||
        r.contains('not visibly actionable') ||
        r.contains('no longer valid') ||
        r.contains('not a live binding') ||
        r.contains('browser_input_trust_unavailable') ||
        r.contains('another element covers') ||
        r.contains('overlay') ||
        r.contains('obstruct');
  }

  static bool isUnverifiedResult(String result) {
    final r = result.toLowerCase();
    return r.contains('not verified') ||
        r.contains('unverified') ||
        r.contains('unverifiable') ||
        r.contains('"effect": "unverifiable"') ||
        r.contains('effect not verified') ||
        r.contains('unknown') ||
        r.contains('not success') ||
        r.contains('verification_required');
  }

  static bool isVerifiedResult(String result) {
    final r = result.toLowerCase();
    if (isUnverifiedResult(result)) return false;
    return r.contains('verified') || r.contains('state changed') ||
        r.contains('"changed": true') || r.contains('confirmed');
  }

  static String classifyToolResult(String name, String result) {
    if (isErrorResult(result)) return 'failed';
    if (isStaleResult(result)) return 'stale';
    if (isUnverifiedResult(result)) return 'unverified';
    if (isVerifiedResult(result)) return 'verified';
    if (result.toLowerCase().contains('accepted') ||
        result.toLowerCase().contains('dispatched')) {
      return 'dispatched';
    }
    if (result.toLowerCase().contains('"iserror": false') ||
        result.toLowerCase().contains('successfully')) {
      return 'accepted';
    }
    return 'unknown';
  }

  @visibleForTesting
  String applyVerificationAndRecoveryPolicy(String name, String result) {
    final failed = isErrorResult(result) || isStaleResult(result);

    // Bounded recovery: re-observe first, never blindly repeat a failed action.
    if (failed) {
      _recoveryAttempts++;
      _lastToolCallKey = null;
      _lastToolCallCount = 0;
      final reobserve = isStaleResult(result)
          ? 'stale/invalid target or obstructed target; STOP reusing old token. Re-observe fresh state with get_window_state (since:"latest", query) or get_browser_state (semantic_v2), re-identify target, re-read snapshot id, then choose a DIFFERENT action (delivery_mode, input_route dom_event, scroll, native click, bring_to_front) — do not blindly repeat.'
          : 'action failed or result incomplete; re-observe fresh state before retrying; do not claim success; do not blindly repeat.';
      if (_recoveryAttempts > kMaxRecoveryAttempts) {
        _recoveryAttempts = 0;
        return '$result\nRECOVERY_EXHAUSTED (attempted $kMaxRecoveryAttempts re-observations): stop, report uncertainty honestly, ask user or take a safe alternative. $reobserve';
      }
      return '$result\nRECOVERY_REQUIRED (attempt $_recoveryAttempts/$kMaxRecoveryAttempts): $reobserve';
    }
    _recoveryAttempts = 0;

    // Verification policy: a state-changing action is NOT success until a fresh
    // relevant observation confirms it. Read-only tools don't require re-observation.
    // NOTE: read-only re-observation does NOT clear _lastToolCallKey/_lastToolCallCount.
    if (isStateChangingTool(name) &&
        !isErrorResult(result) &&
        !isVerifiedResult(result)) {
      if (!result.contains('VERIFICATION_REQUIRED') &&
          !result.contains('verification_required')) {
        return '$result\nVERIFICATION_REQUIRED: action dispatched/unknown, NOT verified; before claiming success re-read fresh relevant state (get_window_state since:"latest" / get_browser_state semantic_v2 / verify_state / screenshot) and confirm expected change; unknown/unverifiable/not-verified is not success.';
      }
    }
    return result;
  }

  void _recordWorkingMemory(
    String name,
    Map<String, dynamic> args,
    String result,
  ) {
    final status = isErrorResult(result)
        ? 'ERROR'
        : result.contains('VISUAL_NO_CHANGE_DETECTED')
            ? 'NO_CHANGE'
            : result.contains('FRESH SCREENSHOT SENT')
                ? 'FRAME_SENT (unverified)'
                : 'OK';
    final detail = switch (name) {
      'launch_app' => '${args['name'] ?? args['aumid'] ?? ''}',
      'run_steps' => '${(args['steps'] as List?)?.length ?? 0} steps',
      'click' => '${args['element_token'] ?? args['name'] ?? '${args['x']},${args['y']}'}',
      'drag' => '${args['from_x']},${args['from_y']}->${args['to_x']},${args['to_y']}',
      'get_window_state' => args['query'] != null ? 'q=${args['query']}' : 'inspect',
      _ => '',
    };
    _workingMemoryStepCount++;
    final stepNum = _workingMemoryStepCount;
    final label = detail.isNotEmpty ? '$name($detail)' : name;
    _workingMemory.add('- #$stepNum $label -> $status');
    if (_workingMemory.length > 10) {
      _workingMemory.removeAt(0);
    }
  }

  /// Auto-observe after a non-verified state-changing action so the model gets
  /// fresh UI state in the same turn instead of needing a separate round-trip.
  /// Returns observation text or null when no suitable observation is possible.
  Future<String?> _autoObserve(
    String actionName,
    Map<String, dynamic> args, {
    WebSocket? wsAtCall,
  }) async {
    String? obsTool;
    Map<String, dynamic>? obsArgs;
    final fallbackTarget =
        (args['target_id'] == null && args['tab_id'] == null)
            ? _pcTools.lastCuaTarget
            : null;
    final pid = args['pid'] is int ? args['pid'] as int : fallbackTarget?.pid;
    final wid = args['window_id'] is int
        ? args['window_id'] as int
        : fallbackTarget?.windowId;

    if (pid != null && wid != null) {
      obsTool = 'get_window_state';
      obsArgs = <String, dynamic>{
        'pid': pid,
        'window_id': wid,
        'since': 'latest',
        'max_elements': 300,
        if (actionName == 'run_script' ||
            actionName == 'drag' ||
            actionName == 'click' ||
            actionName == 'run_steps')
          'include_screenshot': true,
      };
    } else if (args['target_id'] != null && args['tab_id'] != null) {
      obsTool = 'get_browser_state';
      obsArgs = <String, dynamic>{
        'target_id': args['target_id'],
        'tab_id': args['tab_id'],
        'snapshot_format': 'semantic_v2',
      };
    }
    if (obsTool == null || obsArgs == null) return null;
    try {
      var r = await _pcTools.execute(obsTool, obsArgs,
          remoteSessionId: activeRemoteSessionId);
      if (r.startsWith(GeminiPcTools.mcpMediaPrefix)) {
        try {
          final payload =
              jsonDecode(r.substring(GeminiPcTools.mcpMediaPrefix.length))
                  as Map<String, dynamic>;
          final images = (payload['images'] as List?) ?? const [];
          var sentFrames = 0;
          var frameUnchanged = false;
          for (final im in images) {
            if (im is! Map) continue;
            final b64 = (im['data']?.toString() ?? '').trim();
            final mime = im['mimeType']?.toString() ?? 'image/png';
            if (b64.isNotEmpty) {
              final exactSame = _lastVisionFrameB64 == b64;
              final sizeDelta = (_lastVisionFrameLen - b64.length).abs();
              _lastVisionFrameB64 = b64;
              _lastVisionFrameLen = b64.length;
              final sent =
                  await _sendRealtimeVideoFrame(wsAtCall, mime, b64);
              if (sent != null) {
                if (exactSame ||
                    (sizeDelta <= 350 && _isPerceptuallyUnchanged(sent.thumb))) {
                  frameUnchanged = true;
                }
                if (sent.thumb != null) _lastVisionThumb = sent.thumb;
                sentFrames++;
                addLog('VISION',
                    'Auto-sent frame after $actionName (${sent.mimeType}, ${sent.kb}KB${frameUnchanged ? ", UNCHANGED" : ""})');
              }
            }
          }
          r = payload['text']?.toString() ?? '';
          if (frameUnchanged) {
            _consecutiveNoChangeCount++;
            final rethink = _consecutiveNoChangeCount >= 2
                ? '\n[STOP_AND_RETHINK: $_consecutiveNoChangeCount consecutive actions produced NO visual change! Do NOT repeat the same element or coordinates. (1) Verify your coordinates are inside the actual workspace/canvas (below toolbars/ribbons). (2) If a popup/flyout is open, press Escape or use delivery_mode:"foreground". (3) Call get_window_state(pid, window_id, query:"<item>", max_elements:500) to find the exact element_token.]'
                : '';
            r = '[VISUAL_NO_CHANGE_DETECTED: The screen image after $actionName is IDENTICAL to before — nothing visibly changed on screen! Do NOT claim success; check if a popup/menu blocked the action or a different tool/element is needed.]$rethink\n$r';
          } else if (sentFrames > 0) {
            _consecutiveNoChangeCount = 0;
            r = '[FRESH SCREENSHOT SENT — visually inspect the attached screenshot right now before claiming success; do NOT rely only on "Sent" or "steps ok"]\n$r';
          }
        } catch (_) {}
      }
      if (r.trim().isEmpty) return null;
      return r.length > 3000
          ? '${r.substring(0, 3000)}... [truncated auto-observation]'
          : r;
    } catch (_) {
      return null;
    }
  }

  /// Send a JPEG frame via realtimeInput.video (official Gemini 3.8 Live spec).
  Future<({String mimeType, int kb, Uint8List? thumb})?> _sendRealtimeVideoFrame(
    WebSocket? wsAtCall,
    String mime,
    String b64,
  ) async {
    final frame = await _toLiveVideoFrame(mime, b64);
    if (wsAtCall == null || !identical(_ws, wsAtCall) || !isConnected.value) {
      return null;
    }
    wsAtCall.add(jsonEncode({
      'realtimeInput': {
        'video': {'mimeType': frame.mimeType, 'data': frame.data}
      }
    }));
    return (
      mimeType: frame.mimeType,
      kb: frame.data.length * 3 ~/ 4096,
      thumb: frame.thumb,
    );
  }

  /// Zero-cost perceptual check: compares 32x32 grayscale thumbnails (ignoring
  /// bottom status bar) so cursor moves/status-bar ticks don't mask a blank canvas.
  bool _isPerceptuallyUnchanged(Uint8List? nextThumb) =>
      _isThumbUnchanged(_lastVisionThumb, nextThumb);

  static bool _isThumbUnchanged(Uint8List? prev, Uint8List? nextThumb) {
    if (prev == null || nextThumb == null || prev.length != nextThumb.length) {
      return false;
    }
    // Check top 90% of the 32x32 grid (rows 0..28) to ignore bottom status bars.
    const checkLen = 29 * 32;
    var changedCells = 0;
    for (var i = 0; i < checkLen && i < prev.length; i++) {
      if ((prev[i] - nextThumb[i]).abs() > 1) {
        changedCells++;
      }
    }
    return changedCells == 0;
  }

  /// Gemini 3.8 Live realtimeInput.video expects image/jpeg frames.
  Future<({String mimeType, String data, Uint8List? thumb})> _toLiveVideoFrame(
      String mime, String b64) async {
    try {
      final result = await Isolate.run(() {
        final decoded = img.decodeImage(base64Decode(b64));
        if (decoded == null) return null;
        final small = img.copyResize(decoded, width: 32, height: 32);
        final thumb = Uint8List(32 * 32);
        for (var y = 0; y < 32; y++) {
          for (var x = 0; x < 32; x++) {
            final p = small.getPixel(x, y);
            thumb[y * 32 + x] =
                ((p.r.toInt() * 3 + p.g.toInt() * 6 + p.b.toInt()) ~/ 10)
                    .clamp(0, 255);
          }
        }
        final outB64 = (mime == 'image/jpeg' || mime == 'image/jpg')
            ? b64
            : base64Encode(img.encodeJpg(decoded, quality: 80));
        return (data: outB64, thumb: thumb);
      });
      if (result != null && result.data.isNotEmpty) {
        return (
          mimeType: 'image/jpeg',
          data: result.data,
          thumb: result.thumb,
        );
      }
    } catch (_) {}
    return (mimeType: mime, data: b64, thumb: null);
  }

  void _appendUserTranscript(
    String chunk, {
    bool isFinal = false,
    bool isReplaceSnapshot = false,
  }) {
    if (chunk.isEmpty && !isFinal) return;

    // Close any open agent turn cleanly (flushing full agent text) when user starts speaking
    if (_activeAgentTurnId != null && chunk.trim().isNotEmpty) {
      final aIdx = turns.lastIndexWhere((t) => t.id == _activeAgentTurnId);
      if (aIdx != -1 && turns[aIdx].isStreaming) {
        final fullAgent = _pendingAgentFullText.trim();
        turns[aIdx] = turns[aIdx].copyWith(
          text: fullAgent.isNotEmpty ? fullAgent : turns[aIdx].text,
          isStreaming: false,
        );
      }
    }

    if (turns.isNotEmpty &&
        turns.last.role == 'user' &&
        turns.last.id == _activeUserPopInTurnId &&
        turns.last.isStreaming) {
      String nextFullText;
      if (isReplaceSnapshot) {
        _lastInterimUserText = chunk;
        nextFullText = chunk.trimLeft();
      } else if (_lastInterimUserText.isNotEmpty) {
        nextFullText = chunk.trimLeft();
        _lastInterimUserText = '';
      } else {
        // Direct BPE fragment concatenation against full pending buffer
        final base =
            _pendingUserFullText.isNotEmpty ? _pendingUserFullText : turns.last.text;
        nextFullText = _appendTranscriptFragment(base, chunk);
      }
      _pendingUserFullText = nextFullText;
      final allWords = nextFullText
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      totalWords.value = allWords.length;

      if (_userRevealedWordCount <= 0 && allWords.isNotEmpty) {
        _userRevealedWordCount = 1;
      } else if (_userRevealedWordCount > allWords.length) {
        _userRevealedWordCount = allWords.length;
      }
      final visibleText =
          allWords.take(math.max(1, _userRevealedWordCount)).join(' ');
      userSyncedWords.value = _userRevealedWordCount;
      syncedWords.value = _userRevealedWordCount;

      turns[turns.length - 1] = turns.last.copyWith(
        text: visibleText.isNotEmpty ? visibleText : nextFullText,
        isStreaming: !isFinal,
      );
      final spoken = nextFullText.trim();
      if (spoken.length >= 4) {
        _currentGoal = spoken;
      }
      if (isFinal) {
        _lastInterimUserText = '';
      }
      turns.refresh();
      if (_userRevealedWordCount < allWords.length) {
        _startUserPopInTicker();
      }
    } else if (chunk.trim().isNotEmpty) {
      // Flush any previous user turn before starting a brand-new user turn
      _flushPendingUserPopIn(finalize: true);

      final newId = DateTime.now().microsecondsSinceEpoch.toString();
      _activeUserPopInTurnId = newId;
      _lastInterimUserText = isReplaceSnapshot ? chunk : '';
      _pendingUserFullText = chunk.trimLeft();
      _workingMemory.clear();
      _workingMemoryStepCount = 0;
      _consecutiveNoChangeCount = 0;
      _silentTurnNudges = 0;
      final spokenStart = _pendingUserFullText.trim();
      if (spokenStart.length >= 4) {
        _currentGoal = spokenStart;
      }
      final allWords = _pendingUserFullText
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      _userRevealedWordCount = allWords.isNotEmpty ? 1 : 0;
      userSyncedWords.value = _userRevealedWordCount;
      totalWords.value = allWords.length;
      syncedWords.value = _userRevealedWordCount;

      turns.add(GeminiTranscriptTurn(
        id: newId,
        role: 'user',
        text: allWords.isNotEmpty ? allWords.first : _pendingUserFullText,
        timestamp: DateTime.now(),
        isStreaming: !isFinal,
      ));
      turns.refresh();
      if (allWords.length > 1) {
        _startUserPopInTicker();
      }
    }
  }

  void _appendAgentChunk(String chunk) {
    if (chunk.isEmpty) return;
    if (_playbackEndAt.isAfter(DateTime.now()) || _activeAgentTurnId == null) {
      isAgentSpeaking.value = true;
    }
    _lastInterimUserText = '';

    // Do NOT kill the user turn's 65ms word-by-word pop-in animation!
    // Just mark it non-streaming if it's already done revealing; otherwise let
    // `_userPopInTimer` finish popping in the last few user words smoothly by ID!
    if (turns.isNotEmpty &&
        turns.last.role == 'user' &&
        turns.last.isStreaming &&
        _userPopInTimer?.isActive != true) {
      turns[turns.length - 1] = turns.last.copyWith(isStreaming: false);
    }

    final existingIdx = _activeAgentTurnId != null
        ? turns.lastIndexWhere((t) => t.id == _activeAgentTurnId)
        : -1;

    if (existingIdx != -1 && turns[existingIdx].isStreaming) {
      _pendingAgentFullText =
          _appendTranscriptFragment(_pendingAgentFullText, chunk);
      final allWords = _pendingAgentFullText
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      totalWords.value = allWords.length;
      if (syncedWords.value == 0 && allWords.isNotEmpty) {
        syncedWords.value = 1;
      }
      final visibleText = karaokeMode.value
          ? _pendingAgentFullText.trim()
          : allWords.take(math.max(1, syncedWords.value)).join(' ');
      turns[existingIdx] = turns[existingIdx].copyWith(text: visibleText);
    } else {
      final newAgentId = '${DateTime.now().microsecondsSinceEpoch}_a';
      _activeAgentTurnId = newAgentId;
      _pendingAgentFullText = chunk.trimLeft();
      final allWords = _pendingAgentFullText
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      totalWords.value = allWords.length;
      syncedWords.value = allWords.isNotEmpty ? 1 : 0;

      final visibleText = karaokeMode.value
          ? _pendingAgentFullText.trim()
          : (allWords.isNotEmpty ? allWords.first : _pendingAgentFullText);

      turns.add(GeminiTranscriptTurn(
        id: newAgentId,
        role: 'agent',
        text: visibleText,
        timestamp: DateTime.now(),
        isStreaming: true,
      ));
    }
    _inferRealtimeAvatarMoodFromText(_pendingAgentFullText);
    _startWordSyncTicker();
    turns.refresh();
  }

  void _finalizeAgentTurn() {
    _speakingEndTimer?.cancel();
    final turnIdToFinish = _activeAgentTurnId;
    final fullFinalText = _pendingAgentFullText.trim();
    if (fullFinalText.isNotEmpty) {
      addLog('AGENT', 'Said: "$fullFinalText"');
    }

    void completeTurnNow() {
      isAgentSpeaking.value = false;
      agentAudioLevel.value = 0.0;
      avatarMood.value = 'normal';
      avatarGesture.value = 'none';
      _playbackTurnStartAt = null;
      syncedWords.value = totalWords.value;
      _wordSyncTicker?.cancel();
      if (turnIdToFinish != null) {
        final idx = turns.lastIndexWhere((t) => t.id == turnIdToFinish);
        if (idx != -1) {
          turns[idx] = turns[idx].copyWith(
            text: fullFinalText.isNotEmpty ? fullFinalText : turns[idx].text,
            isStreaming: false,
          );
          turns.refresh();
        }
      }
      if (_activeAgentTurnId == turnIdToFinish) {
        _activeAgentTurnId = null;
        _pendingAgentFullText = '';
      }
    }

    final remaining = _playbackEndAt.difference(DateTime.now());
    if (remaining > Duration.zero) {
      _speakingEndTimer = Timer(remaining, completeTurnNow);
    } else {
      completeTurnNow();
    }
  }

  Future<void> sendMessage(String prompt) async {
    init();
    final text = prompt.trim();
    if (text.isEmpty) return;
    // Track the user's goal and reset per-task working memory.
    _currentGoal = text;
    _workingMemory.clear();
    _workingMemoryStepCount = 0;
    _consecutiveNoChangeCount = 0;
    _silentTurnNudges = 0;

    turns.add(GeminiTranscriptTurn(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      role: 'user',
      text: text,
      timestamp: DateTime.now(),
    ));

    if (apiKey.value.isEmpty) {
      addLog('SEND', 'Missing Gemini API key', isError: true);
      turns.add(GeminiTranscriptTurn(
        id: '${DateTime.now().microsecondsSinceEpoch}_err',
        role: 'agent',
        text:
            'Please set your Gemini API key using the key icon or Quick Settings -> Gemini API Key first.',
        timestamp: DateTime.now(),
      ));
      return;
    }

    if (isConnected.value && _ws != null) {
      try {
        _reinforceLockedEmotion();
        addLog('LIVE', 'Sending text via realtimeInput');
        _ws!.add(jsonEncode({
          'realtimeInput': {
            'text': text,
          }
        }));
        return;
      } catch (e) {
        addLog('LIVE', 'WS send failed: $e — reconnecting', isError: true);
      }
    }

    // Not connected — auto-connect then send the text once setupComplete arrives
    addLog('LIVE', 'Not connected, connecting before sending text...');
    _pendingTextPrompt = text;
    await connectLive(withAudio: isMicActive.value);
  }
}

