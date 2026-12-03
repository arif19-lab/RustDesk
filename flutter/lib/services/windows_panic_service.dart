import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Windows Panic Service — powered by native C++ Panic Engine (panic_engine.dll).
/// 1:1 exact port from reference Panic Button project:
/// - Hardware Silent Zero Volume (IAudioEndpointVolume without media events)
/// - SendInput Hardware Virtual Desktop Switching (Win + Ctrl + D / F4)
/// - Full Browser Freeze & Thaw (Chrome, Edge, Firefox, Brave, Opera via NtSuspendProcess)
/// - High-Conviction VS Code Decoy (PANIC_NOTES.txt / Notepad fallback)
/// - Low-Level Keyboard & Mouse Traps with 13 Rotating Alarms at 100% Volume
/// - Physical single ALT key detection with debounce
class WindowsPanicService {
  static final WindowsPanicService instance = WindowsPanicService._();
  WindowsPanicService._();

  bool _isInitialized = false;
  DynamicLibrary? _panicLib;
  late final void Function() _startPanicEngine;
  late final int Function() _triggerPanicDirect;
  late final int Function() _getPanicState;

  int get state => _isInitialized ? _getPanicState() : 0;

  void init() {
    if (!Platform.isWindows || _isInitialized) return;

    try {
      try {
        final exeDir = File(Platform.resolvedExecutable).parent.path;
        _panicLib = DynamicLibrary.open('$exeDir\\panic_engine.dll');
      } catch (_) {
        try {
          _panicLib = DynamicLibrary.open('panic_engine.dll');
        } catch (_) {
          _panicLib = DynamicLibrary.open('C:\\ProgramData\\PanicButton\\panic_engine.dll');
        }
      }

      if (_panicLib != null) {
        _startPanicEngine = _panicLib!.lookupFunction<Void Function(), void Function()>('StartPanicEngine');
        _triggerPanicDirect = _panicLib!.lookupFunction<Int32 Function(), int Function()>('TriggerPanicDirect');
        _getPanicState = _panicLib!.lookupFunction<Int32 Function(), int Function()>('GetPanicState');

        _startPanicEngine();
        _isInitialized = true;
        debugPrint("🛡️ [WindowsPanicService] Native 1:1 Panic Engine active (watching physical ALT key)");
      }
    } catch (e) {
      debugPrint("⚠️ [WindowsPanicService] Failed to load panic_engine.dll: $e");
    }
  }

  int triggerPanic() {
    if (_isInitialized) {
      return _triggerPanicDirect();
    }
    return 0;
  }
}
