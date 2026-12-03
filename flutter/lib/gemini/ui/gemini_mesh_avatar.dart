import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../services/gemini_live_service.dart';
import 'gemini_live_page.dart';
import 'miko_motions.dart';

class _VertexWeights {
  final double x, y;
  final double head, turn, nose, mouth, eyeA, eyeB, earL, earR;
  final double bunL, bunR, brow, jaw, chest, breath, shoulder;
  final double rollFade, turnD;

  const _VertexWeights({
    required this.x,
    required this.y,
    required this.head,
    required this.turn,
    required this.nose,
    required this.mouth,
    required this.eyeA,
    required this.eyeB,
    required this.earL,
    required this.earR,
    required this.bunL,
    required this.bunR,
    required this.brow,
    required this.jaw,
    required this.chest,
    required this.breath,
    required this.shoulder,
    required this.rollFade,
    required this.turnD,
  });
}

class _HandWeights {
  final double x, y;
  final double arm, wrist, hand, finger, pinBottom;

  const _HandWeights({
    required this.x,
    required this.y,
    required this.arm,
    required this.wrist,
    required this.hand,
    required this.finger,
    required this.pinBottom,
  });
}

class _SpriteMesh {
  final Float32List texCoords;
  final Uint16List indices;
  final Float32List positions;
  final List<_VertexWeights> weights;
  final List<double> mouthInner;

  _SpriteMesh({
    required this.texCoords,
    required this.indices,
    required this.positions,
    required this.weights,
    required this.mouthInner,
  });
}

class _HandMesh {
  final Float32List texCoords;
  final Uint16List indices;
  final Float32List positions;
  final List<_HandWeights> weights;

  _HandMesh({
    required this.texCoords,
    required this.indices,
    required this.positions,
    required this.weights,
  });
}

/// Native Flutter 2D Mesh & Layered Sprite Avatar faithfully porting
/// mesh-avatar-studio's rig.js, motion.js, motions.js, physics.js, and sprites.js,
/// plus automatic Gemini Live audio/prosody/transcript mood detection.
class GeminiMeshAvatar extends StatefulWidget {
  final VoidCallback? onTap;
  final bool showMoodBadge;

  const GeminiMeshAvatar({
    Key? key,
    this.onTap,
    this.showMoodBadge = true,
  }) : super(key: key);

  @override
  State<GeminiMeshAvatar> createState() => _GeminiMeshAvatarState();
}

/// Draggable floating live Mesh Avatar for mobile RemotePage overlay.
class GeminiDraggableRemoteAvatar extends StatefulWidget {
  final double size;
  final Offset initialOffset;

  const GeminiDraggableRemoteAvatar({
    Key? key,
    this.size = 76,
    this.initialOffset = const Offset(14, 24),
  }) : super(key: key);

  @override
  State<GeminiDraggableRemoteAvatar> createState() =>
      _GeminiDraggableRemoteAvatarState();
}

class _GeminiDraggableRemoteAvatarState
    extends State<GeminiDraggableRemoteAvatar> {
  late Offset _pos = widget.initialOffset;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context).size;
    return Positioned(
      left: _pos.dx.clamp(6.0, math.max(6.0, media.width - widget.size - 6)),
      top: _pos.dy.clamp(6.0, math.max(6.0, media.height - widget.size - 6)),
      child: GestureDetector(
        onPanUpdate: (d) => setState(() => _pos += d.delta),
        onLongPress: GeminiLiveService.instance.toggleMic,
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF0F131D).withValues(alpha: 0.72),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.22),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipOval(
            child: GeminiMeshAvatar(
              showMoodBadge: false,
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const GeminiLiveStudioPage(),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _GeminiMeshAvatarState extends State<GeminiMeshAvatar>
    with SingleTickerProviderStateMixin {
  static const double _imgSize = 1254.0;
  static const int _baseGrid = 28;

  Map<String, ui.Image>? _images;

  late final Ticker _ticker;
  final _svc = GeminiLiveService.instance;
  final _repaint = ValueNotifier<int>(0);
  final _rng = math.Random();

  Offset? _pointerNorm;
  double _lastSec = 0;
  double _t = 0;

  // Motion parameters + spring state (mirrors motion.js)
  final Map<String, double> _cur = Map<String, double>.from(kParamDefaults);
  final Map<String, double> _vel = {for (final k in kParamDefaults.keys) k: 0.0};
  final Map<String, double> _exprMix = {};

  // Active expression + auto mood state
  String _expr = 'normal';
  double _emotionUntil = double.infinity;
  bool _wasSpeaking = false;
  bool _wasThinking = false;
  int _lastTurnCount = 0;
  String _lastTurnText = '';
  double _lastBurstAt = -10.0;
  double _prevAudioLvl = 0.0;
  double _speechQuietSec = 0.0;
  int _lastAiMoodSeq = 0;
  double _aiMoodUntil = -1.0;

  // Idle / reaction motion player
  MikoMotionDef? _playDef;
  double _playT = 0.0;
  String? _lastAutoMotion;
  double _nextAutoMotion = 7.5;
  double _nextIdleMotion = 0.6;

  // Saccades & finger tap
  double _gazeX = 0, _gazeY = 0, _nextGaze = 0.8;
  double _tapNext = 4.0, _tapUntil = -1.0;

  // Breathing
  double _breathPhase = 0.0;
  double _breathPeriod = 3.8;

  // Blinking
  double _blinkNext = 1.6;
  bool _blinkDouble = false;

  // Bun & tassel secondary physics
  double _bunLX = 0, _bunLXV = 0, _bunRX = 0, _bunRXV = 0;
  double _tasselAngleL = 0, _tasselVelL = 0;
  double _tasselAngleR = 0, _tasselVelR = 0;
  double _talkNod = 0.0;

  // Syllable-based lip sync (exact motion.js speechMouth)
  double _voicePeak = 0.0, _voiceTrough = 0.0;
  bool _syllableArmed = true;
  String _vowel = 'a';
  double _vowelForm = 0.0;
  double _mouth = 0.0;
  double? _lipOpen;
  double _lipForm = 0.0;

  // Precomputed GPU meshes
  late _SpriteMesh _baseMesh;
  double _baseTopPad = 0.0;
  double _baseBottomPad = 0.0;
  late _HandMesh _handMesh;
  final Map<String, _SpriteMesh> _spriteMeshes = {};

  static double _sstep(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
  }

  static double _gauss(
      double x, double y, double cx, double cy, double rx, double ry) {
    final dx = (x - cx) / rx;
    final dy = (y - cy) / ry;
    return math.exp(-(dx * dx + dy * dy));
  }

  static _VertexWeights _computeWeight(double x, double y) {
    final head = 1.0 - _sstep(630.0, 800.0, y);
    final turn = 1.0 - _sstep(640.0, 900.0, y);
    final nx = (x - 615.0) / 430.0;
    final ny = (y - 400.0) / 470.0;
    final t = 1.0 - nx * nx - ny * ny;
    final turnD = t > 0 ? _sstep(0.0, 0.84, t) : 0.0;

    return _VertexWeights(
      x: x,
      y: y,
      head: head,
      turn: turn,
      nose: _gauss(x, y, 615, 515, 45, 45),
      mouth: _gauss(x, y, 635, 568, 60, 30),
      eyeA: _gauss(x, y, 493, 478, 80, 55),
      eyeB: _gauss(x, y, 713, 415, 75, 55),
      earR: _gauss(x, y, 828, 400, 35, 60),
      earL: _gauss(x, y, 418, 520, 30, 55),
      bunL: _gauss(x, y, 262, 250, 105, 115),
      bunR: _gauss(x, y, 820, 110, 115, 105),
      brow: _gauss(x, y, 700, 326, 78, 20) * (1.0 - _sstep(346, 358, y)),
      jaw: _gauss(x, y, 632, 625, 100, 55) * _sstep(572, 598, y),
      chest: _gauss(x, y, 660, 960, 260, 200),
      breath: 1.0 - _sstep(1040, 1254, y),
      shoulder: _gauss(x, y, 230, 800, 160, 120) +
          _gauss(x, y, 1040, 870, 160, 120),
      rollFade: 1.0 - _sstep(950, 1254, y),
      turnD: turnD,
    );
  }

  static double _hypot(double x, double y) => math.sqrt(x * x + y * y);

  static double _mouthInner(double x, double y) {
    const cx = 636.0, cy = 574.0, rx = 62.0, ry = 34.0, ang = -0.244346;
    final c = math.cos(-ang), s = math.sin(-ang);
    final dx = x - cx, dy = y - cy;
    final u = (dx * c - dy * s) / rx;
    final v = (dx * s + dy * c) / ry;
    return 1.0 - _sstep(0.55, 0.95, _hypot(u, v));
  }

  static _SpriteMesh _buildRectMesh(
    double rx,
    double ry,
    double rw,
    double rh,
    int cols,
    int rows, {
    bool isMouth = false,
    bool normalizedTex = false,
  }) {
    final vCount = (cols + 1) * (rows + 1);
    final tex = Float32List(vCount * 2);
    final pos = Float32List(vCount * 2);
    final weights = <_VertexWeights>[];
    final inner = <double>[];

    var vi = 0;
    for (var r = 0; r <= rows; r++) {
      final vFrac = r / rows;
      final y = ry + vFrac * rh;
      for (var c = 0; c <= cols; c++) {
        final uFrac = c / cols;
        final x = rx + uFrac * rw;
        tex[vi * 2] = normalizedTex ? uFrac * rw : x;
        tex[vi * 2 + 1] = normalizedTex ? vFrac * rh : y;
        pos[vi * 2] = x;
        pos[vi * 2 + 1] = y;
        weights.add(_computeWeight(x, y));
        inner.add(isMouth ? _mouthInner(x, y) : 0.0);
        vi++;
      }
    }

    final idx = <int>[];
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final i0 = r * (cols + 1) + c;
        final i1 = i0 + 1;
        final i2 = i0 + (cols + 1);
        final i3 = i2 + 1;
        idx.addAll([i0, i2, i1, i1, i2, i3]);
      }
    }

    return _SpriteMesh(
      texCoords: tex,
      indices: Uint16List.fromList(idx),
      positions: pos,
      weights: weights,
      mouthInner: inner,
    );
  }

  static _HandMesh _buildHandMesh({double extraH = 0.0}) {
    const rx = 237.0, ry = 604.0, rw = 347.0;
    final rh = 650.0 + extraH;
    const cols = 10, rows = 20;
    const vCount = (cols + 1) * (rows + 1);
    final tex = Float32List(vCount * 2);
    final pos = Float32List(vCount * 2);
    final weights = <_HandWeights>[];

    var vi = 0;
    for (var r = 0; r <= rows; r++) {
      final vf = r / rows;
      final y = ry + vf * rh;
      for (var c = 0; c <= cols; c++) {
        final uf = c / cols;
        final x = rx + uf * rw;
        tex[vi * 2] = uf * rw;
        tex[vi * 2 + 1] = vf * rh;
        pos[vi * 2] = x;
        pos[vi * 2 + 1] = y;
        weights.add(_HandWeights(
          x: x,
          y: y,
          arm: 1.0 - _sstep(1180 + extraH, 1300 + extraH, y),
          wrist: 1.0 - _sstep(790, 900, y),
          hand: 1.0 - _sstep(800, 900, y),
          finger: _sstep(482, 540, x) * (1.0 - _sstep(678, 722, y)),
          pinBottom: _sstep(1180 + extraH, 1254 + extraH, y),
        ));
        vi++;
      }
    }

    final idx = <int>[];
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final i0 = r * (cols + 1) + c;
        final i1 = i0 + 1;
        final i2 = i0 + (cols + 1);
        final i3 = i2 + 1;
        idx.addAll([i0, i2, i1, i1, i2, i3]);
      }
    }

    return _HandMesh(
      texCoords: tex,
      indices: Uint16List.fromList(idx),
      positions: pos,
      weights: weights,
    );
  }

  @override
  void initState() {
    super.initState();
    _baseMesh = _buildRectMesh(0, 0, _imgSize, _imgSize, _baseGrid, _baseGrid);
    _handMesh = _buildHandMesh();
    _initSpriteMeshes();
    _loadAssets();
    _ticker = createTicker(_onTick)..start();
  }

  void _initSpriteMeshes() {
    // Open eye layers (from layers.json)
    _spriteMeshes['eye0_ball'] = _buildRectMesh(442, 446, 104, 67, 6, 4, normalizedTex: true);
    _spriteMeshes['eye0_low'] = _buildRectMesh(423, 490, 90, 30, 6, 3, normalizedTex: true);
    _spriteMeshes['eye0_lash'] = _buildRectMesh(422, 434, 120, 60, 6, 4, normalizedTex: true);
    _spriteMeshes['eye0_crease'] = _buildRectMesh(445, 421, 99, 40, 6, 3, normalizedTex: true);
    _spriteMeshes['eye1_ball'] = _buildRectMesh(661, 379, 112, 77, 6, 4, normalizedTex: true);
    _spriteMeshes['eye1_low'] = _buildRectMesh(651, 420, 78, 29, 6, 3, normalizedTex: true);
    _spriteMeshes['eye1_lash'] = _buildRectMesh(645, 363, 126, 61, 6, 4, normalizedTex: true);
    _spriteMeshes['eye1_crease'] = _buildRectMesh(662, 361, 107, 34, 6, 3, normalizedTex: true);

    // Drawn eye expressions (from sprites.json)
    for (final k in ['eyes_closed', 'eyes_half', 'eyes_smile', 'eyes_sad', 'eyes_surprise']) {
      _spriteMeshes['${k}_0'] = _buildRectMesh(417, 417, 147, 107, 8, 6, normalizedTex: true);
      _spriteMeshes['${k}_1'] = _buildRectMesh(641, 347, 133, 119, 8, 6, normalizedTex: true);
    }

    // Mouth sprites (from sprites.json)
    for (final k in ['mouth_a', 'mouth_a_half', 'mouth_i', 'mouth_o', 'mouth_sad', 'mouth_angry']) {
      _spriteMeshes[k] = _buildRectMesh(575, 538, 123, 73, 8, 6, isMouth: true, normalizedTex: true);
    }

    // Tassels
    _spriteMeshes['tassel_l'] = _buildRectMesh(241, 411, 112, 198, 4, 10, normalizedTex: true);
    _spriteMeshes['tassel_r'] = _buildRectMesh(851, 274, 101, 202, 4, 10, normalizedTex: true);
  }

  Future<void> _loadAssets() async {
    final loaded = await _decodeAllMikoAssets();
    final baseImg = loaded['base'];
    final handImg = loaded['hand'];
    final extraTotal = (baseImg != null && baseImg.height > _imgSize)
        ? baseImg.height - _imgSize
        : 0.0;
    final topPad = extraTotal >= 80.0 ? 80.0 : extraTotal;
    final bottomPad = extraTotal > 80.0 ? extraTotal - 80.0 : 0.0;
    final handExtraH = (handImg != null && handImg.height > 650)
        ? handImg.height - 650.0
        : 0.0;
    if (mounted) {
      setState(() {
        _baseTopPad = topPad;
        _baseBottomPad = bottomPad;
        _baseMesh = _buildRectMesh(
          0,
          -topPad,
          _imgSize,
          _imgSize + topPad + bottomPad,
          _baseGrid,
          _baseGrid,
          normalizedTex: true,
        );
        _handMesh = _buildHandMesh(extraH: handExtraH);
        _images = loaded;
      });
    }
  }

  static Future<Map<String, ui.Image>> _decodeAllMikoAssets() async {
    const base = 'assets/avatar/miko';
    const files = <String, String>{
      'base': '$base/base.png',
      'hand': '$base/hand.png',
      'tassel_l': '$base/tassel_l.png',
      'tassel_r': '$base/tassel_r.png',
      'eye0_ball': '$base/eye0_ball.png',
      'eye0_low': '$base/eye0_low.png',
      'eye0_lash': '$base/eye0_lash.png',
      'eye0_crease': '$base/eye0_crease.png',
      'eye1_ball': '$base/eye1_ball.png',
      'eye1_low': '$base/eye1_low.png',
      'eye1_lash': '$base/eye1_lash.png',
      'eye1_crease': '$base/eye1_crease.png',
      'eyes_closed_0': '$base/sprites/eyes_closed_0.png',
      'eyes_closed_1': '$base/sprites/eyes_closed_1.png',
      'eyes_half_0': '$base/sprites/eyes_half_0.png',
      'eyes_half_1': '$base/sprites/eyes_half_1.png',
      'eyes_smile_0': '$base/sprites/eyes_smile_0.png',
      'eyes_smile_1': '$base/sprites/eyes_smile_1.png',
      'eyes_sad_0': '$base/sprites/eyes_sad_0.png',
      'eyes_sad_1': '$base/sprites/eyes_sad_1.png',
      'eyes_surprise_0': '$base/sprites/eyes_surprise_0.png',
      'eyes_surprise_1': '$base/sprites/eyes_surprise_1.png',
      'mouth_a': '$base/sprites/mouth_a.png',
      'mouth_a_half': '$base/sprites/mouth_a_half.png',
      'mouth_i': '$base/sprites/mouth_i.png',
      'mouth_o': '$base/sprites/mouth_o.png',
      'mouth_sad': '$base/sprites/mouth_sad.png',
      'mouth_angry': '$base/sprites/mouth_angry.png',
    };
    final out = <String, ui.Image>{};
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    await Future.wait(files.entries.map((e) async {
      try {
        Uint8List bytes;
        try {
          final data = await rootBundle.load(e.value);
          bytes = data.buffer.asUint8List();
        } catch (_) {
          final f = File('$exeDir/data/flutter_assets/${e.value}');
          if (!await f.exists()) return;
          bytes = await f.readAsBytes();
        }
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
        out[e.key] = frame.image;
      } catch (_) {}
    }));
    return out;
  }

  double _noise(double t, double seed) {
    final i = t.floorToDouble();
    final f = t - i;
    double h(double n) {
      final x = math.sin((n + seed * 57.3) * 127.1) * 43758.5453;
      return x - x.floorToDouble();
    }

    final u = f * f * (3.0 - 2.0 * f);
    return (h(i) * (1.0 - u) + h(i + 1.0) * u) * 2.0 - 1.0;
  }

  double _fbm(double t, double seed) =>
      _noise(t, seed) * 0.7 + _noise(t * 2.3, seed + 9.0) * 0.3;

  void _playMotion(MikoMotionDef def) {
    _lastAutoMotion = def.id;
    _playDef = def;
    _playT = 0.0;
  }

  void _playRandom(List<MikoMotionDef> list) {
    final pool = list.where((m) => m.id != _lastAutoMotion).toList();
    final pick = (pool.isNotEmpty ? pool : list)[_rng.nextInt(pool.isNotEmpty ? pool.length : list.length)];
    _playMotion(pick);
  }

  void _updateAutoMood(bool speaking, double audioLvl, double brightness, double dt) {
    final manualEmotion = _svc.selectedEmotionId.value;
    final thinking = _svc.deepThinking.value;

    // 1. Respect explicit non-auto user emotion selection
    // (Whisper and Real Human also run full auto affective expressions/gestures)
    if (manualEmotion != 'auto_affective' &&
        manualEmotion != 'whisper_intimate' &&
        manualEmotion != 'natural_human') {
      switch (manualEmotion) {
        case 'excited_hyped':
          _expr = 'happyTalk';
          _emotionUntil = double.infinity;
          break;
        case 'playful_witty':
          _expr = 'smile';
          _emotionUntil = double.infinity;
          break;
        case 'empathetic_warm':
          _expr = 'sadTalk';
          _emotionUntil = double.infinity;
          break;
        case 'dramatic_cinematic':
          _expr = 'surprisedTalk';
          _emotionUntil = double.infinity;
          break;
        case 'angry_intense':
          _expr = 'angryTalk';
          _emotionUntil = double.infinity;
          break;
        default:
          _expr = 'relaxedTalk';
          _emotionUntil = double.infinity;
      }
      return;
    }

    // 2. Real-time AI tool-driven mood (NON_BLOCKING SILENT set_avatar_mood)
    if (_svc.avatarMoodSeq.value != _lastAiMoodSeq) {
      _lastAiMoodSeq = _svc.avatarMoodSeq.value;
      const moodMap = {
        'normal': 'normal',
        'happy': 'happyTalk',
        'smile': 'smile',
        'shy': 'shy',
        'surprised': 'surprisedTalk',
        'sad': 'sadTalk',
        'angry': 'angryTalk',
        'wink': 'wink',
        'jito': 'jito',
        'thinking': 'normal',
      };
      _expr = moodMap[_svc.avatarMood.value] ?? 'happyTalk';
      _aiMoodUntil = _t + 3.2;
      _emotionUntil = _t + 3.5;
      final g = _svc.avatarGesture.value;
      if (g != 'none' && kMikoMotions.containsKey(g)) {
        _playMotion(kMikoMotions[g]!);
      }
    }

    // 3. Auto affective mode: instant acoustic prosody + transcript mood switching
    final onset = audioLvl - _prevAudioLvl;
    _prevAudioLvl = audioLvl;

    if (speaking && !_wasSpeaking) {
      _emotionUntil = double.infinity;
      _speechQuietSec = 0.0;
      if (_t > _aiMoodUntil) _expr = 'happyTalk';
      _playMotion(_rng.nextDouble() < 0.5
          ? kMikoMotions['nod']!
          : kMikoMotions['tilt']!);
    } else if (!speaking && _wasSpeaking) {
      _emotionUntil = _t + 1.4;
      _speechQuietSec = 0.0;
    }
    _wasSpeaking = speaking;

    if (thinking && !_wasThinking && !speaking) {
      _playMotion(kMikoMotions['think']!);
    }
    _wasThinking = thinking;

    // Instant real-time acoustic prosody -> mood & micro-reactions while speaking
    if (speaking && _t > _aiMoodUntil) {
      if (audioLvl < 0.045) {
        _speechQuietSec += dt;
        // Natural phrase pause -> warm smile + gentle tilt/nod
        if (_speechQuietSec > 0.18 && _t - _lastBurstAt > 1.0) {
          _lastBurstAt = _t;
          _expr = _rng.nextDouble() < 0.65 ? 'smile' : 'shy';
          _emotionUntil = _t + 1.2;
          if (_playDef == null) {
            _playMotion(kMikoMotions[_rng.nextDouble() < 0.5 ? 'tilt' : 'nod']!);
          }
        }
      } else {
        _speechQuietSec = 0.0;
        if ((onset > 0.08 && audioLvl > 0.24) || audioLvl > 0.38) {
          if (_t - _lastBurstAt > 0.75) {
            _lastBurstAt = _t;
            _expr = (audioLvl > 0.36 || brightness > 0.24)
                ? 'surprisedTalk'
                : 'happyTalk';
            _emotionUntil = _t + 1.4;
            if (_playDef == null) {
              _playMotion(audioLvl > 0.38
                  ? kMikoMotions['surprise']!
                  : kMikoMotions['nod']!);
            }
          }
        } else if (brightness > 0.17 && audioLvl > 0.12) {
          if (_t - _lastBurstAt > 0.70) {
            _lastBurstAt = _t;
            _expr = audioLvl > 0.22 ? 'happyTalk' : 'smile';
            _emotionUntil = _t + 1.3;
          }
        } else if (audioLvl > 0.045 && audioLvl <= 0.14) {
          if (_t - _lastBurstAt > 0.85) {
            _lastBurstAt = _t;
            _expr = brightness < 0.16 ? 'shy' : 'smile';
            _emotionUntil = _t + 1.2;
          }
        } else if (_t - _lastBurstAt > 1.2) {
          _lastBurstAt = _t;
          _expr = audioLvl > 0.16 ? 'happyTalk' : 'smile';
          _emotionUntil = _t + 1.2;
        }
      }
    }

    // Transcript sentiment cues
    final turns = _svc.turns;
    if (turns.isNotEmpty) {
      final last = turns.last;
      if (last.role == 'agent' &&
          (turns.length != _lastTurnCount || last.text != _lastTurnText)) {
        _lastTurnCount = turns.length;
        _lastTurnText = last.text;
        final lower = last.text.toLowerCase();
        if (lower.contains('haha') ||
            lower.contains('hehe') ||
            lower.contains('😂') ||
            lower.contains('😄')) {
          _expr = 'happyTalk';
          _emotionUntil = _t + 3.0;
          _playMotion(kMikoMotions['giggle']!);
        } else if (lower.contains('wow') ||
            lower.contains('whoa') ||
            lower.contains('omg') ||
            lower.contains('amazing') ||
            lower.contains('😮')) {
          _expr = 'surprisedTalk';
          _emotionUntil = _t + 2.6;
          _playMotion(kMikoMotions['surprise']!);
        } else if (lower.contains('love') ||
            lower.contains('blush') ||
            lower.contains('cute') ||
            lower.contains('miss you') ||
            lower.contains('❤️') ||
            lower.contains('💖')) {
          _expr = 'shy';
          _emotionUntil = _t + 3.2;
          _playMotion(kMikoMotions['shy']!);
        } else if (lower.contains('sorry') ||
            lower.contains('sad') ||
            lower.contains('unfortunately') ||
            lower.contains('worried') ||
            lower.contains('😢')) {
          _expr = 'sadTalk';
          _emotionUntil = _t + 3.0;
          _playMotion(kMikoMotions['tilt']!);
        } else if (lower.contains('angry') ||
            lower.contains('warning') ||
            lower.contains('error') ||
            lower.contains('stop')) {
          _expr = 'angryTalk';
          _emotionUntil = _t + 2.8;
          _playMotion(kMikoMotions['no']!);
        } else if (lower.contains('wink') || lower.contains('😉')) {
          _expr = 'wink';
          _emotionUntil = _t + 2.4;
          _playMotion(kMikoMotions['wink']!);
        } else if (lower.contains('really?') ||
            lower.contains('seriously?') ||
            lower.contains('suspicious') ||
            lower.contains('doubt') ||
            lower.contains('yeah right')) {
          _expr = 'jito';
          _emotionUntil = _t + 2.6;
          _playMotion(kMikoMotions['tilt']!);
        } else if (lower.contains('hello') ||
            lower.contains('hi ') ||
            lower.contains('hey ') ||
            lower.contains('welcome')) {
          _expr = 'happyTalk';
          _emotionUntil = _t + 2.6;
          _playMotion(kMikoMotions['greet']!);
        } else if (lower.contains('?')) {
          _expr = 'relaxedTalk';
          _emotionUntil = _t + 2.4;
          if (_playDef == null) _playMotion(kMikoMotions['tilt']!);
        } else if (speaking && _expr == 'normal') {
          _expr = audioLvl > 0.35 ? 'happyTalk' : 'relaxedTalk';
        }
      }
    }

    if (!speaking && _t > _emotionUntil) {
      _expr = 'normal';
      _emotionUntil = double.infinity;
    }
  }

  (double, double)? _speechMouth(
      double dt, bool speaking, double voice, double brightness) {
    final v = speaking ? voice : 0.0;
    final relax = 1.0 - math.exp(-dt * 5.5);
    _voicePeak = v > _voicePeak ? v : _voicePeak + (v - _voicePeak) * relax;
    _voiceTrough =
        v < _voiceTrough ? v : _voiceTrough + (v - _voiceTrough) * relax;
    final peak = math.max(_voicePeak, 0.04);
    if (v < peak * 0.42) {
      _syllableArmed = true;
    } else if (_syllableArmed && v > peak * 0.58 && v > 0.06) {
      _syllableArmed = false;
      // Pick vowel directly from real-time spectral brightness (ZCR)
      if (brightness > 0.38) {
        _vowel = 'i';
      } else if (brightness > 0.28) {
        _vowel = 'e';
      } else if (brightness < 0.16) {
        _vowel = v > 0.35 ? 'o' : 'u';
      } else {
        _vowel = 'a';
      }
    }
    final range = _voicePeak - _voiceTrough;
    final rise = range < peak * 0.15
        ? 1.0
        : math.max(0.0, (v - _voiceTrough) / math.max(1e-4, range));
    const vowelOpen = {'a': 0.95, 'o': 0.80, 'e': 0.70, 'i': 0.60, 'u': 0.58};
    const vowelForm = {'i': -1.0, 'e': -0.35, 'a': 0.0, 'o': 0.7, 'u': 1.0};
    final level = math.min(1.0, math.pow(v, 0.55) * 1.35) * math.pow(rise, 0.72);
    final target = speaking
        ? math.min(0.98, level) * (0.45 + 0.55 * (vowelOpen[_vowel] ?? 0.95) / 0.95)
        : 0.0;
    final k = target > _mouth
        ? 1.0 - math.exp(-dt * 44.0)
        : 1.0 - math.exp(-dt * 24.0);
    _mouth += (target - _mouth) * k;
    if (speaking) _vowelForm = vowelForm[_vowel] ?? 0.0;
    return (speaking || _mouth > 0.01) ? (_mouth, _vowelForm) : null;
  }

  double _breathValue(double dt) {
    _breathPhase += dt / _breathPeriod;
    if (_breathPhase >= 1.0) {
      _breathPhase -= 1.0;
      _breathPeriod = 3.2 + _rng.nextDouble() * 1.4;
    }
    final x = _breathPhase;
    if (x < 0.4) return _sstep(0.0, 0.4, x);
    if (x < 0.88) return 1.0 - _sstep(0.4, 0.88, x);
    return 0.0;
  }

  double _blinkValue() {
    if (_t < _blinkNext) return 1.0;
    final x = (_t - _blinkNext) / 0.17;
    if (x >= 1.0) {
      if (_blinkDouble) {
        _blinkDouble = false;
        _blinkNext = _t + 0.07;
      } else {
        _blinkNext = _t + 1.8 + _rng.nextDouble() * 4.2;
        _blinkDouble = _rng.nextDouble() < 0.18;
      }
      return 1.0;
    }
    return x < 0.45 ? 1.0 - x / 0.45 : (x - 0.45) / 0.55;
  }

  void _onTick(Duration elapsed) {
    final nowSec = elapsed.inMicroseconds / 1000000.0;
    final dt = (_lastSec == 0 ? 0.016 : (nowSec - _lastSec)).clamp(0.001, 0.05);
    _lastSec = nowSec;
    _t += dt;

    final speaking = _svc.isAgentSpeaking.value;
    final features = _svc.samplePlaybackAudioFeatures();
    final audioLvl = features.level;
    final brightness = features.brightness;
    final listening = _svc.isMicActive.value && !speaking;

    _updateAutoMood(speaking, audioLvl, brightness, dt);

    // 1. Target parameters (degrees -30..30 for head, -10..10 for body)
    final T = Map<String, double>.from(kParamDefaults);
    if (_t > _nextGaze) {
      final r = _rng.nextDouble();
      _gazeX = r < 0.45 ? 0.0 : (_rng.nextDouble() * 2.0 - 1.0) * 0.8;
      _gazeY = r < 0.45 ? 0.0 : (_rng.nextDouble() * 2.0 - 1.0) * 0.5;
      _nextGaze = _t + 0.8 + _rng.nextDouble() * 2.5;
    }
    T['angleX'] = _fbm(_t * 0.18, 1.0) * 10.0 + _gazeX * 11.0;
    T['angleY'] = _fbm(_t * 0.15, 2.0) * 6.0 - 1.0 + _gazeY * 7.0;
    T['angleZ'] = _fbm(_t * 0.12, 3.0) * 10.0;
    T['bodyAngleX'] = _fbm(_t * 0.10, 4.0) * 5.0;
    T['bodyAngleZ'] = _fbm(_t * 0.09, 5.0) * 4.0;
    T['armAngle'] = _fbm(_t * 0.14, 6.0) * 5.0;
    T['handAngle'] = _fbm(_t * 0.21, 7.0) * 5.0;
    T['gazeX'] = (_gazeX + T['angleX']! / 60.0).clamp(-1.0, 1.0);
    T['gazeY'] = (_gazeY + T['angleY']! / 60.0).clamp(-1.0, 1.0);

    if (_pointerNorm != null) {
      final dx = _pointerNorm!.dx;
      final dy = _pointerNorm!.dy;
      T['angleX'] = (T['angleX']! * 0.35 + dx * 24.0).clamp(-30.0, 30.0);
      T['angleY'] = (T['angleY']! * 0.35 - dy * 22.0).clamp(-30.0, 30.0);
      T['angleZ'] = (T['angleZ']! * 0.4 - dx * dy * 18.0).clamp(-14.0, 14.0);
      T['bodyAngleX'] = (T['bodyAngleX']! * 0.4 + dx * 6.0).clamp(-10.0, 10.0);
      T['gazeX'] = (dx * 1.1).clamp(-1.0, 1.0);
      T['gazeY'] = (-dy * 1.1).clamp(-1.0, 1.0);
      T['handAngle'] = (dx * 4.0).clamp(-5.0, 5.0);
    }

    if (_t > _tapNext) {
      _tapUntil = _t + 1.1;
      _tapNext = _t + 5.0 + _rng.nextDouble() * 6.0;
    }
    if (speaking) {
      _nextIdleMotion = math.max(_nextIdleMotion, _t + 3.0);
      _talkNod += (audioLvl * 11.0 - _talkNod) * math.min(1.0, dt * 8.0);
      T['angleY'] = (T['angleY']! - _talkNod).clamp(-30.0, 30.0);
      T['angleX'] = (T['angleX']! + _fbm(_t * 0.80, 11.0) * 8.5).clamp(-30.0, 30.0);
      T['angleZ'] = (T['angleZ']! + _fbm(_t * 0.65, 12.0) * 7.0).clamp(-30.0, 30.0);
      T['bodyAngleZ'] = (T['bodyAngleZ']! + _fbm(_t * 0.50, 15.0) * 3.0).clamp(-10.0, 10.0);
      T['armAngle'] = (T['armAngle']! + _fbm(_t * 0.9, 17.0) * 4.0 + audioLvl * 7.0).clamp(-12.0, 12.0);
      T['handAngle'] = (T['handAngle']! + _fbm(_t * 1.1, 19.0) * 5.0 + audioLvl * 8.0).clamp(-15.0, 15.0);

      // Periodic conversational gestures while speaking (nod, tilt, wink, giggle, greet)
      if (_playDef == null && _t > _nextAutoMotion) {
        _playRandom([
          kMikoMotions['nod']!,
          kMikoMotions['tilt']!,
          kMikoMotions['giggle']!,
          kMikoMotions['wink']!,
          kMikoMotions['greet']!,
        ]);
        _nextAutoMotion = _t + 2.8 + _rng.nextDouble() * 2.4;
      }
    } else if (_playDef == null && _t > _nextIdleMotion) {
      // Calm subtle idle only when silent (no random big emotion bursts while quiet)
      _nextAutoMotion = _t + 0.5;
      if (listening && _rng.nextDouble() < 0.55) {
        _playMotion(kMikoIdleMotions['hum']!);
      } else {
        _playRandom(kMikoIdleMotions.values.toList());
      }
      _nextIdleMotion = _t + 6.5 + _rng.nextDouble() * 6.0;
    }

    T['breath'] = _breathValue(dt);
    if (_t < _tapUntil) {
      final s = math.sin((_tapUntil - _t) * math.pi * 3.6);
      T['fingerTap'] = math.max(0.0, s) * math.max(0.0, s);
    }

    // 2. Sample active keyframed motion
    Map<String, double>? M;
    double mw = 0.0;
    if (_playDef != null) {
      _playT += dt;
      if (_playT >= _playDef!.dur) {
        _playDef = null;
      } else {
        M = {};
        mw = _sstep(0.0, 0.15, _playT) *
            (1.0 - _sstep(_playDef!.dur - 0.25, _playDef!.dur, _playT));
        for (final entry in _playDef!.tracks.entries) {
          final v = sampleMotionTrack(entry.value, _playT);
          M[entry.key] = v;
          if (kAdditiveTracks.contains(entry.key)) {
            T[entry.key] = (T[entry.key] ?? 0.0) + v;
          } else if (entry.key == 'breath') {
            T['breath'] = T['breath']! + (v - T['breath']!) * mw;
          } else if (!kFaceTracks.contains(entry.key)) {
            T[entry.key] = math.max(T[entry.key] ?? 0.0, math.max(0.0, v));
          }
        }
      }
    }
    T['angleY'] = T['angleY']! + T['breath']! * 1.6;

    // 3. Expression smoothing
    final E = kMikoExpressions[_expr] ?? kMikoExpressions['normal']!;
    final exprTarget = <String, double>{
      'eyeOpen': E.eyeOpen,
      'eyeOpenL': E.eyeOpenL ?? E.eyeOpen,
      'eyeSmile': E.eyeSmile,
      'eyeSmileL': E.eyeSmileL ?? E.eyeSmile,
      'mouthOpen': E.mouthOpen,
      'mouthForm': E.mouthForm,
      'blush': E.blush,
      'browY': E.browY,
      'browAngle': E.browAngle,
      'gx': E.gx,
      'gy': E.gy,
    };
    final ek = 1.0 - math.exp(-dt * 9.0);
    for (final e in exprTarget.entries) {
      _exprMix[e.key] = (_exprMix[e.key] ?? e.value) +
          (e.value - (_exprMix[e.key] ?? e.value)) * ek;
    }

    // 4. Spring-damper integration
    for (final key in kParamDefaults.keys) {
      final sp = kParamSprings[key] ?? const [120.0, 0.95];
      var stiff = sp[0];
      var zeta = sp[1];
      if (M != null && (key.startsWith('angle') || key.startsWith('body'))) {
        if (_playDef!.idle) {
          stiff *= 1.8;
          zeta = 0.8;
        } else if (key.startsWith('angle')) {
          stiff *= 4.5;
          zeta = 0.75;
        }
      }
      final damp = 2.0 * math.sqrt(stiff) * zeta;
      _vel[key] = _vel[key]! + (stiff * (T[key]! - _cur[key]!) - damp * _vel[key]!) * dt;
      _cur[key] = _cur[key]! + _vel[key]! * dt;
    }

    final blink = _blinkValue();
    _cur['eyeROpen'] = _exprMix['eyeOpen']! * blink;
    _cur['eyeLOpen'] = _exprMix['eyeOpenL']! * blink;
    _cur['eyeSmile'] = _exprMix['eyeSmile']!;
    _cur['eyeSmileL'] = _exprMix['eyeSmileL']!;
    _cur['mouthOpen'] = _exprMix['mouthOpen']!;
    _cur['mouthForm'] = _exprMix['mouthForm']!;
    _cur['blush'] = _exprMix['blush']!;
    _cur['browY'] = _exprMix['browY']! +
        (_cur['angleY']! > 0 ? _cur['angleY']! / 60.0 : 0.0) -
        (1.0 - blink) * 0.18;
    _cur['browAngle'] = _exprMix['browAngle']!;
    _cur['gazeX'] = (_cur['gazeX']! + _exprMix['gx']!).clamp(-1.0, 1.0);
    _cur['gazeY'] = (_cur['gazeY']! + _exprMix['gy']!).clamp(-1.0, 1.0);

    // Layer motion face tracks on top
    if (M != null) {
      void mixFace(String k, double v) {
        _cur[k] = _cur[k]! + (v - _cur[k]!) * mw;
      }

      if (M.containsKey('eyeOpen')) {
        final v = M['eyeOpen']!.clamp(0.0, 1.3) * blink;
        mixFace('eyeROpen', v);
        if (!M.containsKey('eyeOpenL')) mixFace('eyeLOpen', v);
      }
      if (M.containsKey('eyeOpenL')) {
        mixFace('eyeLOpen', M['eyeOpenL']!.clamp(0.0, 1.3) * blink);
      }
      if (M.containsKey('eyeSmile')) {
        mixFace('eyeSmile', M['eyeSmile']!);
        if (!M.containsKey('eyeSmileL')) mixFace('eyeSmileL', M['eyeSmile']!);
      }
      if (M.containsKey('eyeSmileL')) mixFace('eyeSmileL', M['eyeSmileL']!);
      for (final k in const ['mouthOpen', 'mouthForm', 'blush', 'browY', 'browAngle']) {
        if (M.containsKey(k)) {
          final v = (k == 'mouthOpen' || k == 'blush')
              ? math.max(0.0, M[k]!)
              : M[k]!;
          mixFace(k, v);
        }
      }
    }

    // 5. Real-time lip sync override
    final sm = _speechMouth(dt, speaking, audioLvl, brightness);
    if (sm != null) {
      _lipOpen = sm.$1;
      _lipForm = sm.$2;
    } else if (!speaking) {
      _lipOpen = null;
    }
    if (_lipOpen != null) {
      _cur['mouthOpen'] = math.max(_cur['mouthOpen']! * 0.3, _lipOpen!);
      _cur['mouthForm'] = _lipForm.clamp(-1.0, 1.0);
    }

    // 6. Secondary physics: buns + hair tassels pendulum
    final roll = -_cur['angleZ']! / 30.0 * 0.1570796 - _cur['bodyAngleZ']! / 10.0 * 0.0523598;
    final wind = math.sin(_t * 1.3) * 0.6 + math.sin(_t * 2.9) * 0.4;
    final bunTarget = -math.sin(roll) * 3.0 + wind * 0.5;
    _bunLXV += (260.0 * (bunTarget - _bunLX) - 11.0 * _bunLXV) * dt;
    _bunLX += _bunLXV * dt;
    _bunRXV += (260.0 * (bunTarget - _bunRX) - 11.0 * _bunRXV) * dt;
    _bunRX += _bunRXV * dt;

    final tTargetL = -roll * 0.85 + math.sin(_t * 1.9) * 0.03 + _vel['angleX']! * 0.002;
    _tasselVelL += (26.0 * (tTargetL - _tasselAngleL) - 2.4 * _tasselVelL) * dt;
    _tasselAngleL = (_tasselAngleL + _tasselVelL * dt).clamp(-0.55, 0.55);

    final tTargetR = -roll * 0.85 + math.cos(_t * 2.1) * 0.03 + _vel['angleX']! * 0.002;
    _tasselVelR += (26.0 * (tTargetR - _tasselAngleR) - 2.4 * _tasselVelR) * dt;
    _tasselAngleR = (_tasselAngleR + _tasselVelR * dt).clamp(-0.55, 0.55);

    _repaint.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_images == null) {
      return const Center(
        child: SizedBox(
          width: 32,
          height: 32,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onHover: (e) {
        final box = context.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize) return;
        final c = box.size.center(Offset.zero);
        _pointerNorm = Offset(
          ((e.localPosition.dx - c.dx) / (box.size.width * 0.5)).clamp(-1.0, 1.0),
          ((e.localPosition.dy - c.dy) / (box.size.height * 0.5)).clamp(-1.0, 1.0),
        );
      },
      onExit: (_) => _pointerNorm = null,
      child: GestureDetector(
        onTap: widget.onTap ?? _svc.toggleMic,
        child: LayoutBuilder(
          builder: (_, constraints) {
            final side = math.min(constraints.maxWidth, constraints.maxHeight);
            return Center(
              child: SizedBox(
                width: side,
                height: side,
                child: ValueListenableBuilder<int>(
                  valueListenable: _repaint,
                  builder: (_, __, ___) => CustomPaint(
                    size: Size(side, side),
                    painter: _MikoMeshPainter(
                      images: _images!,
                      baseMesh: _baseMesh,
                      baseTopPad: _baseTopPad,
                      baseBottomPad: _baseBottomPad,
                      handMesh: _handMesh,
                      spriteMeshes: _spriteMeshes,
                      params: _cur,
                      bunLX: _bunLX,
                      bunRX: _bunRX,
                      tasselAngleL: _tasselAngleL,
                      tasselAngleR: _tasselAngleR,
                      expr: _expr,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _MikoMeshPainter extends CustomPainter {
  static const double _imgSize = 1254.0;
  static const double _headPivotX = 640.0;
  static const double _headPivotY = 700.0;
  static const double _bodyPivotX = 640.0;
  static const double _bodyPivotY = 1650.0;
  static final Float64List _identityMatrix = Float64List.fromList([
    1, 0, 0, 0,
    0, 1, 0, 0,
    0, 0, 1, 0,
    0, 0, 0, 1,
  ]);

  final Map<String, ui.Image> images;
  final _SpriteMesh baseMesh;
  final double baseTopPad;
  final double baseBottomPad;
  final _HandMesh handMesh;
  final Map<String, _SpriteMesh> spriteMeshes;
  final Map<String, double> params;
  final double bunLX, bunRX, tasselAngleL, tasselAngleR;
  final String expr;

  _MikoMeshPainter({
    required this.images,
    required this.baseMesh,
    required this.baseTopPad,
    required this.baseBottomPad,
    required this.handMesh,
    required this.spriteMeshes,
    required this.params,
    required this.bunLX,
    required this.bunRX,
    required this.tasselAngleL,
    required this.tasselAngleR,
    required this.expr,
  });

  double get _ax => (params['angleX'] ?? 0.0) / 30.0;
  double get _ay => (params['angleY'] ?? 0.0) / 30.0;
  double get _az => (params['angleZ'] ?? 0.0) / 30.0;
  double get _bx => (params['bodyAngleX'] ?? 0.0) / 10.0;
  double get _bz => (params['bodyAngleZ'] ?? 0.0) / 10.0;
  double get _breath => params['breath'] ?? 0.0;
  double get _mouthOpen => params['mouthOpen'] ?? 0.0;
  double get _mouthForm => params['mouthForm'] ?? 0.0;
  double get _browY => params['browY'] ?? 0.0;
  double get _browAngle => params['browAngle'] ?? 0.0;
  double get _blush => params['blush'] ?? 0.0;

  (double, double) _deformWithWeights(_VertexWeights w, [double? overrideX, double? overrideY]) {
    var px = overrideX ?? w.x;
    var py = overrideY ?? w.y;

    // Hair buns secondary spring lag
    px += bunLX * w.bunL + bunRX * w.bunR;

    // Brows
    py -= _browY * 7.0 * w.brow;
    if (w.brow > 0.01) {
      py += (px - 700.0) * math.sin(_browAngle * 0.12 * w.brow);
    }

    // Jaw drop on speech
    py += _mouthOpen * 3.5 * w.jaw;

    // Per-feature 3D parallax
    final ax = _ax, ay = _ay;
    px += ax * (8.0 * w.nose + 5.0 * w.mouth) +
        (w.x - 493.0) * 0.12 * ax * w.eyeA -
        (w.x - 713.0) * 0.12 * ax * w.eyeB -
        ax * 9.0 * w.earR +
        ax * 4.0 * w.earL -
        ax * 10.0 * (w.bunL + w.bunR);
    py -= ay * (6.0 * w.nose + 3.0 * w.mouth);
    py += (w.y - 478.0) * -0.06 * ay.abs() * w.eyeA +
        (w.y - 415.0) * -0.06 * ay.abs() * w.eyeB;

    // Ellipsoid head turn (shiftX: 50, shiftY: 40)
    px += ax * 50.0 * w.turnD * w.turn;
    py -= ay * 40.0 * w.turnD * w.turn;

    // Head roll around (640, 700)
    if (w.head > 0) {
      final a = -_az * 0.1570796 * w.head;
      final c = math.cos(a), s = math.sin(a);
      final dx = px - _headPivotX, dy = py - _headPivotY;
      px = _headPivotX + dx * c - dy * s;
      py = _headPivotY + dx * s + dy * c;
    }

    // Body breath & sway
    py -= _breath * (5.0 * w.breath + 4.0 * w.shoulder);
    px += (px - 660.0) * 0.012 * _breath * w.chest;
    px += _bx * (7.0 + 9.0 * w.chest);

    final ba = -_bz * 0.0523598 * w.rollFade;
    final bc = math.cos(ba), bs = math.sin(ba);
    final bdx = px - _bodyPivotX, bdy = py - _bodyPivotY;
    px = _bodyPivotX + bdx * bc - bdy * bs;
    py = _bodyPivotY + bdx * bs + bdy * bc;

    return (px, py);
  }

  (double, double) _deformPoint(double x, double y) =>
      _deformWithWeights(_GeminiMeshAvatarState._computeWeight(x, y));

  void _drawMesh(
    Canvas canvas,
    String imgKey,
    _SpriteMesh mesh, {
    double alpha = 1.0,
    double offsetX = 0.0,
    double offsetY = 0.0,
    double mouthSquash = 1.0,
    double mouthWidth = 1.0,
  }) {
    final img = images[imgKey];
    if (img == null || alpha <= 0.01) return;

    const mouthSlope = -0.31502; // tan(-0.305223)
    for (var i = 0; i < mesh.weights.length; i++) {
      final w = mesh.weights[i];
      var x = w.x + offsetX;
      var y = w.y + offsetY;
      final iw = mesh.mouthInner[i];
      if (iw > 0) {
        final line = 567.5 + (x - 635.5) * mouthSlope;
        y = line + (y - line) * (1.0 + (mouthSquash - 1.0) * iw);
        x = 636.0 + (x - 636.0) * (1.0 + (mouthWidth - 1.0) * iw);
      }
      final (dx, dy) = _deformWithWeights(w, x, y);
      mesh.positions[i * 2] = dx;
      mesh.positions[i * 2 + 1] = dy;
    }

    final verts = ui.Vertices.raw(
      VertexMode.triangles,
      mesh.positions,
      textureCoordinates: mesh.texCoords,
      indices: mesh.indices,
    );
    final paint = Paint()
      ..color = Color.fromRGBO(255, 255, 255, alpha.clamp(0.0, 1.0))
      ..shader = ImageShader(
        img,
        TileMode.clamp,
        TileMode.clamp,
        _identityMatrix,
        filterQuality: FilterQuality.medium,
      );
    canvas.drawVertices(verts, BlendMode.srcOver, paint);
  }

  void _drawTassel(
    Canvas canvas,
    String key,
    double pivX,
    double pivY,
    double angle,
  ) {
    final img = images[key];
    final mesh = spriteMeshes[key];
    if (img == null || mesh == null) return;

    final (ax, ay) = _deformPoint(pivX, pivY);
    final c = math.cos(angle), s = math.sin(angle);
    for (var i = 0; i < mesh.weights.length; i++) {
      final w = mesh.weights[i];
      final vx = w.x - pivX;
      final vy = w.y - pivY;
      mesh.positions[i * 2] = ax + vx * c - vy * s;
      mesh.positions[i * 2 + 1] = ay + vx * s + vy * c;
    }

    final verts = ui.Vertices.raw(
      VertexMode.triangles,
      mesh.positions,
      textureCoordinates: mesh.texCoords,
      indices: mesh.indices,
    );
    final paint = Paint()
      ..shader = ImageShader(
        img,
        TileMode.clamp,
        TileMode.clamp,
        _identityMatrix,
        filterQuality: FilterQuality.medium,
      );
    canvas.drawVertices(verts, BlendMode.srcOver, paint);
  }

  void _drawArticulatedHand(Canvas canvas) {
    final img = images['hand'];
    if (img == null) return;

    // Exact rig.js handFrame + deformHand
    const elbowX = 300.0, elbowY = 1390.0;
    const wristX = 505.0, wristY = 850.0;
    const knuckleX = 497.0, knuckleY = 652.0;
    const contactX = 530.0, contactY = 628.0;
    const forearmShare = 0.3;

    final (cX, cY) = _deformPoint(contactX, contactY);
    final eX = elbowX + _bx * 7.0;
    final eY = elbowY;

    final fullAngle = math.atan2(cY - eY, cX - eX) -
        math.atan2(contactY - elbowY, contactX - elbowX);
    final a = fullAngle * forearmShare;
    final ca = math.cos(a), sa = math.sin(a);

    (double, double) tr(double px, double py) {
      final dx = px - elbowX, dy = py - elbowY;
      return (
        eX + dx * ca - dy * sa,
        eY + dx * sa + dy * ca,
      );
    }

    final (wX, wY) = tr(wristX, wristY);
    final (c1X, c1Y) = tr(contactX, contactY);
    final b = math.atan2(cY - wY, cX - wX) - math.atan2(c1Y - wY, c1X - wX);
    final k = (math.sqrt((cX - wX) * (cX - wX) + (cY - wY) * (cY - wY)) /
            math.max(1e-4, math.sqrt((c1X - wX) * (c1X - wX) + (c1Y - wY) * (c1Y - wY))))
        .clamp(0.97, 1.03);

    final fingerTap = params['fingerTap'] ?? 0.0;
    final handAngle = params['handAngle'] ?? 0.0;
    final armAngle = params['armAngle'] ?? 0.0;

    (double, double) rot(double px, double py, double ox, double oy, double cosV, double sinV) {
      final dx = px - ox, dy = py - oy;
      return (ox + dx * cosV - dy * sinV, oy + dx * sinV + dy * cosV);
    }

    for (var i = 0; i < handMesh.weights.length; i++) {
      final hw = handMesh.weights[i];
      var px = hw.x, py = hw.y;
      final fa = fingerTap * 0.07 * hw.finger;
      (px, py) = rot(px, py, knuckleX, knuckleY, math.cos(fa), math.sin(fa));
      final ha = -handAngle / 10.0 * 0.045 * hw.wrist;
      (px, py) = rot(px, py, wristX, wristY, math.cos(ha), math.sin(ha));
      final aa = -armAngle / 10.0 * 0.015 * hw.arm;
      (px, py) = rot(px, py, elbowX, elbowY, math.cos(aa), math.sin(aa));
      (px, py) = tr(px, py);
      final bw = b * hw.hand;
      final kw = 1.0 + (k - 1.0) * hw.hand;
      (px, py) = rot(px, py, wX, wY, math.cos(bw) * kw, math.sin(bw) * kw);
      py += (hw.y - py) * hw.pinBottom;

      handMesh.positions[i * 2] = px;
      handMesh.positions[i * 2 + 1] = py;
    }

    final verts = ui.Vertices.raw(
      VertexMode.triangles,
      handMesh.positions,
      textureCoordinates: handMesh.texCoords,
      indices: handMesh.indices,
    );
    final paint = Paint()
      ..shader = ImageShader(
        img,
        TileMode.clamp,
        TileMode.clamp,
        _identityMatrix,
        filterQuality: FilterQuality.medium,
      );
    canvas.drawVertices(verts, BlendMode.srcOver, paint);
  }

  void _drawBlush(Canvas canvas) {
    if (_blush <= 0.01) return;
    const cheeks = [
      [488.0, 532.0],
      [748.0, 468.0],
    ];
    for (final c in cheeks) {
      final (dx, dy) = _deformPoint(c[0], c[1]);
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          Offset(dx, dy),
          48.0,
          [
            Color.fromRGBO(255, 110, 125, 0.36 * _blush.clamp(0.0, 1.0)),
            const Color.fromRGBO(255, 110, 125, 0.0),
          ],
        );
      canvas.drawCircle(Offset(dx, dy), 48.0, paint);
    }
  }

  String? _pickEyeSprite(double open, double smile) {
    if ((expr == 'sadTalk') && open >= 0.3) return 'eyes_sad';
    if ((expr == 'surprise' || expr == 'surprisedTalk') && open >= 0.3) {
      return 'eyes_surprise';
    }
    if (expr == 'angryTalk' && open >= 0.3) return 'eyes_half';
    if ((expr == 'smile' || (expr == 'happyTalk' && smile >= 0.42)) &&
        open >= 0.3 &&
        open < 0.84) {
      return 'eyes_smile';
    }
    if (open < 0.3) return smile >= 0.45 ? 'eyes_smile' : 'eyes_closed';
    if (open < 0.76) return smile >= 0.45 ? 'eyes_smile' : 'eyes_half';
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final totalH = _imgSize + baseTopPad + baseBottomPad;
    final scale = math.min(size.width / _imgSize, size.height / totalH);
    final xPad = (size.width - _imgSize * scale) * 0.5;
    final yPad = (size.height - totalH * scale) * 0.5 + baseTopPad * scale;
    canvas.save();
    canvas.translate(xPad, yPad);
    canvas.scale(scale, scale);

    // 1. Deformed base body + face + hair
    _drawMesh(canvas, 'base', baseMesh);

    // 2. Soft cheek blush (driven by expression/motion blush)
    _drawBlush(canvas);

    // 3. Hair tassels with 2D pendulum physics
    _drawTassel(canvas, 'tassel_l', 292.0, 419.0, tasselAngleL);
    _drawTassel(canvas, 'tassel_r', 868.0, 282.0, tasselAngleR);

    // 4. Independent Left & Right Eyes (open layered mesh OR expression/blink sprite mesh)
    final eyeROpen = params['eyeROpen'] ?? 1.0;
    final eyeLOpen = params['eyeLOpen'] ?? 1.0;
    final eyeSmileR = params['eyeSmile'] ?? 0.0;
    final eyeSmileL = params['eyeSmileL'] ?? eyeSmileR;
    final gx = (params['gazeX'] ?? 0.0) * 7.0;
    final gy = -(params['gazeY'] ?? 0.0) * 4.2;

    final sprite0 = _pickEyeSprite(eyeROpen, eyeSmileR);
    final sprite1 = _pickEyeSprite(eyeLOpen, eyeSmileL);

    if (sprite0 != null) {
      _drawMesh(canvas, '${sprite0}_0', spriteMeshes['${sprite0}_0']!);
    } else {
      _drawMesh(canvas, 'eye0_ball', spriteMeshes['eye0_ball']!,
          offsetX: gx, offsetY: gy);
      _drawMesh(canvas, 'eye0_low', spriteMeshes['eye0_low']!);
      _drawMesh(canvas, 'eye0_crease', spriteMeshes['eye0_crease']!);
      _drawMesh(canvas, 'eye0_lash', spriteMeshes['eye0_lash']!);
    }

    if (sprite1 != null) {
      _drawMesh(canvas, '${sprite1}_1', spriteMeshes['${sprite1}_1']!);
    } else {
      _drawMesh(canvas, 'eye1_ball', spriteMeshes['eye1_ball']!,
          offsetX: gx * 0.85, offsetY: gy);
      _drawMesh(canvas, 'eye1_low', spriteMeshes['eye1_low']!);
      _drawMesh(canvas, 'eye1_crease', spriteMeshes['eye1_crease']!);
      _drawMesh(canvas, 'eye1_lash', spriteMeshes['eye1_lash']!);
    }

    // 5. Mouth (lip-sync vowel classification + squash/width + mood closed mouths)
    String? mouthKey;
    double mouthSquash = 1.0;
    double mouthWidth = 1.0;
    if (_mouthOpen >= 0.09) {
      if (_mouthForm < -0.55) {
        mouthKey = 'mouth_i';
        mouthSquash = (_mouthOpen / 0.55).clamp(0.35, 1.25);
      } else if (_mouthForm < -0.20) {
        mouthKey = 'mouth_a_half';
        mouthSquash = (_mouthOpen / 0.65).clamp(0.35, 1.25);
        mouthWidth = 1.06;
      } else if (_mouthForm < 0.35) {
        if (_mouthOpen >= 0.60) {
          mouthKey = 'mouth_a';
          mouthSquash = (_mouthOpen / 0.90).clamp(0.45, 1.15);
        } else {
          mouthKey = 'mouth_a_half';
          mouthSquash = (_mouthOpen / 0.55).clamp(0.35, 1.25);
        }
      } else if (_mouthForm < 0.75) {
        mouthKey = 'mouth_o';
        mouthSquash = (_mouthOpen / 0.75).clamp(0.4, 1.2);
      } else {
        mouthKey = 'mouth_o';
        mouthSquash = (_mouthOpen / 0.75).clamp(0.4, 1.2);
        mouthWidth = 0.78;
      }
    } else if (expr == 'angryTalk') {
      mouthKey = 'mouth_angry';
    } else if (expr == 'sadTalk') {
      mouthKey = 'mouth_sad';
    }

    if (mouthKey != null) {
      _drawMesh(
        canvas,
        mouthKey,
        spriteMeshes[mouthKey]!,
        mouthSquash: mouthSquash,
        mouthWidth: mouthWidth,
      );
    }

    // 6. Articulated Hand (forearm + wrist + finger tap)
    _drawArticulatedHand(canvas);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _MikoMeshPainter oldDelegate) => true;
}
