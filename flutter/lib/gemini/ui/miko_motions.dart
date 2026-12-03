import 'dart:math' as math;

/// Port of mesh-avatar-studio's motion.js + motions.js:
/// Keyframed reaction motions, idle choreographies, Cubic Hermite interpolation,
/// parameter spring-damper constants, and expression presets.

class MikoMotionDef {
  final String id;
  final String label;
  final double dur;
  final bool idle;
  final Map<String, List<List<double>>> tracks;

  const MikoMotionDef({
    required this.id,
    required this.label,
    required this.dur,
    required this.idle,
    required this.tracks,
  });
}

const Set<String> kAdditiveTracks = {
  'angleX',
  'angleY',
  'angleZ',
  'bodyAngleX',
  'bodyAngleZ',
  'armAngle',
  'handAngle',
  'gazeX',
  'gazeY',
};

const Set<String> kFaceTracks = {
  'eyeOpen',
  'eyeOpenL',
  'eyeSmileL',
  'eyeSmile',
  'mouthOpen',
  'mouthForm',
  'blush',
  'browY',
  'browAngle',
};

const Map<String, double> kParamDefaults = {
  'angleX': 0,
  'angleY': 0,
  'angleZ': 0,
  'bodyAngleX': 0,
  'bodyAngleZ': 0,
  'breath': 0,
  'eyeLOpen': 1,
  'eyeROpen': 1,
  'eyeSmile': 0,
  'eyeSmileL': 0,
  'gazeX': 0,
  'gazeY': 0,
  'browY': 0,
  'browAngle': 0,
  'mouthOpen': 0,
  'mouthForm': 0,
  'blush': 0,
  'armAngle': 0,
  'handAngle': 0,
  'fingerTap': 0,
};

const Map<String, List<double>> kParamSprings = {
  'gazeX': [260, 0.9],
  'gazeY': [260, 0.9],
  'angleX': [55, 0.72],
  'angleY': [55, 0.72],
  'angleZ': [45, 0.75],
  'bodyAngleX': [14, 0.9],
  'bodyAngleZ': [12, 0.9],
  'armAngle': [20, 0.85],
  'handAngle': [30, 0.8],
};

class MikoExpression {
  final double eyeOpen;
  final double? eyeOpenL;
  final double eyeSmile;
  final double? eyeSmileL;
  final double mouthOpen;
  final double mouthForm;
  final double blush;
  final double browY;
  final double browAngle;
  final double gx;
  final double gy;

  const MikoExpression({
    this.eyeOpen = 1,
    this.eyeOpenL,
    this.eyeSmile = 0,
    this.eyeSmileL,
    this.mouthOpen = 0,
    this.mouthForm = 0,
    this.blush = 0,
    this.browY = 0,
    this.browAngle = 0,
    this.gx = 0,
    this.gy = 0,
  });
}

const Map<String, MikoExpression> kMikoExpressions = {
  'normal': MikoExpression(),
  'smile': MikoExpression(eyeOpen: 0, eyeSmile: 1, blush: 0.35, browY: 0.2),
  'shy': MikoExpression(
      eyeOpen: 0.78,
      eyeSmile: 0.5,
      blush: 1.0,
      browAngle: -0.5,
      browY: -0.1,
      gx: 0.7,
      gy: 0.35),
  'jito': MikoExpression(eyeOpen: 0.5, browY: -0.5, browAngle: 0.6),
  'surprise':
      MikoExpression(eyeOpen: 1.22, browY: 1.0, mouthOpen: 0.6, mouthForm: 0.6),
  'wink': MikoExpression(eyeOpenL: 0, eyeSmileL: 1, blush: 0.3),
  'happyTalk': MikoExpression(
      eyeOpen: 0.76, eyeSmile: 0.55, blush: 0.42, browY: 0.25, mouthForm: -0.5),
  'sadTalk': MikoExpression(
      eyeOpen: 0.78, browAngle: -0.8, browY: -0.2, mouthForm: 0.3, gy: -0.35),
  'angryTalk':
      MikoExpression(eyeOpen: 0.72, browAngle: 0.85, browY: -0.55, mouthForm: 0.2),
  'surprisedTalk': MikoExpression(eyeOpen: 1.18, browY: 0.9, mouthForm: 0.9),
  'relaxedTalk':
      MikoExpression(eyeOpen: 0.84, eyeSmile: 0.35, blush: 0.18, browY: 0.1),
};

const Map<String, MikoMotionDef> kMikoMotions = {
  'nod': MikoMotionDef(
    id: 'nod',
    label: 'Nod',
    dur: 1.7,
    idle: false,
    tracks: {
      'angleY': [[0, 0], [0.32, -13], [0.62, 2], [0.95, -9], [1.3, 1], [1.7, 0]],
      'angleZ': [[0, 0], [0.4, -2], [1.0, -1], [1.7, 0]],
      'bodyAngleX': [[0, 0], [0.5, -1.5], [1.7, 0]],
      'eyeSmile': [[0, 0], [0.3, 0.45], [1.3, 0.45], [1.7, 0]],
      'eyeOpen': [[0, 1], [0.3, 0.72], [1.3, 0.72], [1.7, 1]],
      'mouthOpen': [[0, 0], [0.3, 0.12], [1.3, 0.12], [1.7, 0]],
      'mouthForm': [[0, 0], [0.3, -0.6], [1.7, -0.3]],
    },
  ),
  'tilt': MikoMotionDef(
    id: 'tilt',
    label: 'Head tilt',
    dur: 2.6,
    idle: false,
    tracks: {
      'angleZ': [[0, 0], [0.55, 17], [2.0, 15], [2.6, 0]],
      'angleX': [[0, 0], [0.6, 8], [2.0, 7], [2.6, 0]],
      'angleY': [[0, 0], [0.6, 4], [2.6, 0]],
      'bodyAngleZ': [[0, 0], [0.8, 3], [2.0, 3], [2.6, 0]],
      'gazeX': [[0, 0], [0.4, 0.5], [2.1, 0.4], [2.6, 0]],
      'gazeY': [[0, 0], [0.4, 0.35], [2.1, 0.3], [2.6, 0]],
      'browAngle': [[0, 0], [0.5, -0.7], [2.1, -0.6], [2.6, 0]],
      'browY': [[0, 0], [0.5, 0.35], [2.1, 0.3], [2.6, 0]],
    },
  ),
  'think': MikoMotionDef(
    id: 'think',
    label: 'Thinking',
    dur: 3.6,
    idle: false,
    tracks: {
      'angleX': [[0, 0], [0.7, -11], [3.0, -9], [3.6, 0]],
      'angleY': [[0, 0], [0.7, 9], [3.0, 8], [3.6, 0]],
      'angleZ': [[0, 0], [0.8, 6], [3.0, 5], [3.6, 0]],
      'gazeX': [[0, 0], [0.35, -0.8], [3.1, -0.7], [3.6, 0]],
      'gazeY': [[0, 0], [0.35, 0.7], [3.1, 0.6], [3.6, 0]],
      'handAngle': [[0, 0], [0.6, 3], [3.0, 3], [3.6, 0]],
      'fingerTap': [
        [0, 0], [0.9, 0], [1.05, 1], [1.2, 0], [1.4, 1], [1.55, 0],
        [1.75, 1], [1.9, 0], [2.3, 0], [2.45, 1], [2.6, 0], [3.6, 0]
      ],
      'browY': [[0, 0], [0.6, 0.25], [3.0, 0.2], [3.6, 0]],
      'browAngle': [[0, 0], [0.6, -0.3], [3.0, -0.3], [3.6, 0]],
      'mouthForm': [[0, 0], [0.6, 0.4], [3.6, 0]],
    },
  ),
  'giggle': MikoMotionDef(
    id: 'giggle',
    label: 'Chuckle',
    dur: 2.2,
    idle: false,
    tracks: {
      'eyeOpen': [[0, 1], [0.2, 0], [1.8, 0], [2.2, 1]],
      'eyeSmile': [[0, 0], [0.2, 1], [1.8, 1], [2.2, 0]],
      'mouthOpen': [
        [0, 0], [0.2, 0.5], [0.45, 0.32], [0.7, 0.55], [0.95, 0.34],
        [1.2, 0.5], [1.8, 0.3], [2.1, 0]
      ],
      'mouthForm': [[0, 0], [0.2, -0.8], [2.2, -0.2]],
      'blush': [[0, 0], [0.3, 0.7], [1.8, 0.7], [2.2, 0.1]],
      'angleY': [
        [0, 0], [0.2, -5], [0.45, -1], [0.7, -6], [0.95, -2],
        [1.2, -5], [1.6, -2], [2.2, 0]
      ],
      'angleZ': [[0, 0], [0.3, -6], [1.8, -5], [2.2, 0]],
      'bodyAngleZ': [
        [0, 0], [0.25, 2], [0.5, -1], [0.75, 2], [1.0, -1], [1.3, 1.5], [2.2, 0]
      ],
      'browY': [[0, 0], [0.3, 0.3], [1.8, 0.3], [2.2, 0]],
    },
  ),
  'surprise': MikoMotionDef(
    id: 'surprise',
    label: 'Surprise',
    dur: 2.0,
    idle: false,
    tracks: {
      'angleY': [[0, 0], [0.12, 10], [0.5, 6], [1.5, 5], [2.0, 0]],
      'angleX': [[0, 0], [0.12, -4], [2.0, 0]],
      'bodyAngleX': [[0, 0], [0.15, -4], [1.5, -3], [2.0, 0]],
      'eyeOpen': [[0, 1], [0.1, 1.25], [1.5, 1.2], [2.0, 1]],
      'browY': [[0, 0], [0.1, 1], [1.5, 0.9], [2.0, 0]],
      'mouthOpen': [[0, 0], [0.12, 0.6], [1.4, 0.45], [2.0, 0]],
      'mouthForm': [[0, 0], [0.12, 0.6], [1.5, 0.55], [2.0, 0]],
      'armAngle': [[0, 0], [0.15, -4], [1.5, -3], [2.0, 0]],
    },
  ),
  'shy': MikoMotionDef(
    id: 'shy',
    label: 'Shy',
    dur: 3.2,
    idle: false,
    tracks: {
      'angleX': [[0, 0], [0.6, 14], [2.6, 12], [3.2, 0]],
      'angleY': [[0, 0], [0.6, -9], [2.6, -8], [3.2, 0]],
      'angleZ': [[0, 0], [0.7, -8], [2.6, -7], [3.2, 0]],
      'gazeX': [
        [0, 0], [0.3, 0.8], [1.6, 0.8], [1.9, -0.3], [2.2, 0.8],
        [2.8, 0.6], [3.2, 0]
      ],
      'gazeY': [[0, 0], [0.3, -0.5], [2.8, -0.4], [3.2, 0]],
      'eyeOpen': [[0, 1], [0.5, 0.75], [2.7, 0.75], [3.2, 1]],
      'eyeSmile': [[0, 0], [0.5, 0.5], [2.7, 0.5], [3.2, 0]],
      'blush': [[0, 0], [0.8, 1], [2.7, 1], [3.2, 0]],
      'browAngle': [[0, 0], [0.5, -0.6], [2.7, -0.5], [3.2, 0]],
      'mouthForm': [[0, 0], [0.5, -0.4], [3.2, 0]],
      'handAngle': [[0, 0], [0.8, 4], [2.6, 4], [3.2, 0]],
    },
  ),
  'no': MikoMotionDef(
    id: 'no',
    label: 'Shake head',
    dur: 1.9,
    idle: false,
    tracks: {
      'angleX': [
        [0, 0], [0.2, 13], [0.45, -13], [0.7, 12], [0.95, -10],
        [1.2, 5], [1.5, 0]
      ],
      'angleY': [[0, 0], [0.2, -3], [1.3, -3], [1.9, 0]],
      'bodyAngleX': [[0, 0], [0.3, 1.5], [0.6, -1.5], [0.9, 1], [1.3, 0]],
      'eyeOpen': [[0, 1], [0.15, 0], [1.4, 0], [1.9, 1]],
      'eyeSmile': [[0, 0], [0.15, 1], [1.4, 1], [1.9, 0]],
      'browAngle': [[0, 0], [0.2, -0.5], [1.4, -0.5], [1.9, 0]],
    },
  ),
  'wink': MikoMotionDef(
    id: 'wink',
    label: 'Wink',
    dur: 2.0,
    idle: false,
    tracks: {
      'angleZ': [[0, 0], [0.35, -13], [1.5, -12], [2.0, 0]],
      'angleX': [[0, 0], [0.35, 9], [1.5, 8], [2.0, 0]],
      'bodyAngleZ': [[0, 0], [0.5, -2], [1.5, -2], [2.0, 0]],
      'eyeOpenL': [[0, 1], [0.25, 1], [0.4, 0], [1.4, 0], [1.6, 1]],
      'eyeSmileL': [[0, 0], [0.3, 1], [1.5, 1], [1.7, 0]],
      'mouthOpen': [[0, 0], [2.0, 0]],
      'mouthForm': [[0, 0], [0.35, -0.8], [2.0, 0]],
      'blush': [[0, 0], [0.4, 0.5], [1.6, 0.5], [2.0, 0]],
    },
  ),
  'greet': MikoMotionDef(
    id: 'greet',
    label: 'Greeting',
    dur: 2.6,
    idle: false,
    tracks: {
      'angleY': [[0, 0], [0.7, -18], [1.2, -17], [1.9, 2], [2.6, 0]],
      'bodyAngleX': [[0, 0], [0.8, 2], [1.8, 0]],
      'bodyAngleZ': [[0, 0], [0.8, 1.5], [2.0, 0]],
      'armAngle': [[0, 0], [0.8, 3], [2.0, 0]],
      'eyeOpen': [[0, 1], [0.5, 0], [1.4, 0], [1.8, 1]],
      'eyeSmile': [[0, 0], [0.5, 1], [1.6, 1], [2.3, 0.4], [2.6, 0]],
      'mouthOpen': [[0, 0], [1.6, 0], [1.8, 0.3], [2.3, 0.2], [2.6, 0]],
      'mouthForm': [[0, 0], [1.6, -0.8], [2.6, -0.3]],
      'blush': [[0, 0], [1.6, 0.3], [2.6, 0]],
    },
  ),
};

const Map<String, MikoMotionDef> kMikoIdleMotions = {
  'lookAround': MikoMotionDef(
    id: 'lookAround',
    label: 'Look around',
    dur: 5.2,
    idle: true,
    tracks: {
      'gazeX': [
        [0, 0], [0.25, -0.85], [1.5, -0.8], [1.8, 0.1], [2.1, 0.85],
        [3.4, 0.8], [3.7, 0], [5.2, 0]
      ],
      'gazeY': [
        [0, 0], [0.25, 0.15], [1.8, 0.25], [2.1, 0.1], [3.7, 0], [5.2, 0]
      ],
      'angleX': [
        [0, 0], [0.7, -20], [1.6, -18], [2.5, 19], [3.5, 17], [4.4, 0], [5.2, 0]
      ],
      'angleY': [[0, 0], [0.7, 3], [1.8, 5], [2.5, 3], [4.4, 0]],
      'angleZ': [[0, 0], [0.8, 4], [1.8, 0], [2.6, -4], [4.4, 0]],
      'bodyAngleX': [[0, 0], [1.0, -4], [2.8, 4], [4.6, 0]],
      'bodyAngleZ': [[0, 0], [1.0, 1.5], [2.8, -1.5], [4.6, 0]],
      'handAngle': [[0, 0], [1.0, -2], [2.8, 2], [4.6, 0]],
      'browY': [[0, 0], [0.5, 0.35], [3.6, 0.3], [4.4, 0]],
      'breath': [[0, 0.2], [0.6, 0.85], [3.6, 0.7], [4.6, 0], [5.2, 0.1]],
    },
  ),
  'glance': MikoMotionDef(
    id: 'glance',
    label: 'Side glance',
    dur: 4.6,
    idle: true,
    tracks: {
      'gazeX': [
        [0, 0], [0.18, 0.9], [2.6, 0.85], [2.9, 0.15], [3.2, 0], [4.6, 0]
      ],
      'gazeY': [[0, 0], [0.18, 0.4], [2.6, 0.35], [3.2, 0]],
      'angleX': [[0, 0], [0.6, 13], [2.6, 11], [3.6, 0]],
      'angleY': [[0, 0], [0.6, 6], [2.6, 5], [3.6, 0]],
      'angleZ': [[0, 0], [0.7, -5], [2.6, -4], [3.6, 0]],
      'bodyAngleX': [[0, 0], [1.0, 2.5], [2.8, 2], [4.0, 0]],
      'eyeOpen': [[0, 1], [0.3, 1.06], [2.5, 1.05], [2.8, 0.85], [3.4, 1]],
      'browY': [[0, 0], [0.4, 0.4], [2.5, 0.35], [3.4, 0]],
      'browAngle': [[0, 0], [0.4, -0.2], [2.5, -0.2], [3.4, 0]],
      'breath': [[0, 0], [0.5, 0.6], [2.6, 0.55], [3.8, 0], [4.6, 0.3]],
    },
  ),
  'sway': MikoMotionDef(
    id: 'sway',
    label: 'Sway',
    dur: 7.0,
    idle: true,
    tracks: {
      'bodyAngleZ': [[0, 0], [1.6, 6], [3.4, -6], [5.2, 5], [7.0, 0]],
      'bodyAngleX': [[0, 0], [1.6, 3], [3.4, -3], [5.2, 2.5], [7.0, 0]],
      'angleZ': [[0, 0], [1.8, -10], [3.6, 10], [5.4, -8], [7.0, 0]],
      'angleX': [[0, 0], [1.8, 6], [3.6, -6], [5.4, 5], [7.0, 0]],
      'angleY': [
        [0, 0], [0.9, 3], [1.8, 0], [2.7, 3], [3.6, 0], [4.5, 3], [5.4, 0], [7.0, 0]
      ],
      'armAngle': [[0, 0], [1.6, 3], [3.4, -3], [5.2, 2], [7.0, 0]],
      'handAngle': [[0, 0], [1.8, -4], [3.6, 4], [5.4, -3], [7.0, 0]],
      'gazeX': [[0, 0], [1.8, -0.3], [3.6, 0.3], [5.4, -0.2], [7.0, 0]],
      'eyeOpen': [[0, 1], [0.8, 0.82], [6.2, 0.82], [7.0, 1]],
      'eyeSmile': [[0, 0], [0.8, 0.35], [6.2, 0.35], [7.0, 0]],
      'breath': [
        [0, 0], [0.9, 1], [1.8, 0], [2.7, 1], [3.6, 0], [4.5, 1],
        [5.4, 0], [6.3, 0.8], [7.0, 0]
      ],
    },
  ),
  'sigh': MikoMotionDef(
    id: 'sigh',
    label: 'Sigh',
    dur: 5.6,
    idle: true,
    tracks: {
      'breath': [[0, 0], [1.3, 1.25], [1.9, 1.25], [3.6, 0], [5.6, 0]],
      'angleY': [[0, 0], [1.3, 9], [1.9, 9], [3.3, -9], [4.6, -6], [5.6, 0]],
      'angleZ': [[0, 0], [1.3, -3], [3.3, 5], [5.6, 0]],
      'bodyAngleX': [[0, 0], [1.3, -2.5], [3.3, 2.5], [5.6, 0]],
      'bodyAngleZ': [[0, 0], [1.9, 1], [3.3, -1.5], [5.6, 0]],
      'armAngle': [[0, 0], [1.3, -2.5], [3.3, 2], [5.6, 0]],
      'gazeY': [[0, 0], [1.2, 0.4], [2.0, 0.3], [3.2, -0.4], [4.8, -0.2], [5.6, 0]],
      'eyeOpen': [[0, 1], [1.0, 0.95], [1.9, 0.6], [3.4, 0.6], [4.6, 0.78], [5.6, 1]],
      'browY': [[0, 0], [1.3, 0.35], [3.2, -0.2], [5.6, 0]],
      'browAngle': [[0, 0], [1.9, -0.4], [4.6, -0.35], [5.6, 0]],
    },
  ),
  'doze': MikoMotionDef(
    id: 'doze',
    label: 'Drowsy',
    dur: 7.2,
    idle: true,
    tracks: {
      'eyeOpen': [
        [0, 1], [1.8, 0.78], [3.2, 0.62], [4.5, 0.55], [4.75, 1.1],
        [5.6, 1.05], [7.2, 1]
      ],
      'angleY': [
        [0, 0], [1.8, -6], [3.2, -9], [4.5, -17], [4.75, 5], [5.6, 2], [7.2, 0]
      ],
      'angleZ': [[0, 0], [2.0, 4], [4.5, 10], [4.75, -2], [7.2, 0]],
      'angleX': [
        [0, 0], [4.5, -4], [4.75, 3], [5.4, -6], [6.2, 5], [7.2, 0]
      ],
      'bodyAngleZ': [[0, 0], [4.5, 3], [4.8, -2], [7.2, 0]],
      'bodyAngleX': [[0, 0], [4.5, 2], [4.8, -1.5], [7.2, 0]],
      'armAngle': [[0, 0], [4.5, 3], [4.8, -2], [7.2, 0]],
      'handAngle': [[0, 0], [4.5, 5], [4.8, -1], [7.2, 0]],
      'gazeY': [[0, 0], [4.5, -0.4], [4.75, 0.2], [7.2, 0]],
      'gazeX': [[0, 0], [4.8, 0], [5.3, -0.6], [6.1, 0.6], [6.8, 0]],
      'browY': [[0, 0], [4.5, -0.35], [4.75, 0.8], [5.8, 0.3], [7.2, 0]],
      'breath': [
        [0, 0], [1.1, 0.7], [2.6, 0], [3.8, 0.6], [4.5, 0.2],
        [4.8, 1.1], [6.0, 0.2], [7.2, 0]
      ],
    },
  ),
  'stretch': MikoMotionDef(
    id: 'stretch',
    label: 'Stretch',
    dur: 6.2,
    idle: true,
    tracks: {
      'angleZ': [[0, 0], [1.3, -22], [2.3, -21], [3.8, 20], [4.8, 19], [6.2, 0]],
      'angleY': [
        [0, 0], [1.3, 5], [2.3, 7], [3.1, -3], [3.8, 5], [4.8, 6], [6.2, 0]
      ],
      'angleX': [[0, 0], [1.3, -5], [3.8, 5], [6.2, 0]],
      'bodyAngleZ': [[0, 0], [1.3, 4], [3.8, -4], [6.2, 0]],
      'bodyAngleX': [[0, 0], [1.3, -2], [3.8, 2], [6.2, 0]],
      'armAngle': [[0, 0], [1.3, 2], [3.8, -2], [6.2, 0]],
      'eyeOpen': [[0, 1], [0.8, 0.62], [4.9, 0.62], [5.6, 1]],
      'browAngle': [[0, 0], [1.0, -0.3], [4.9, -0.3], [5.8, 0]],
      'breath': [
        [0, 0], [1.3, 1.1], [2.3, 0.9], [3.1, 0.2], [3.8, 1.1],
        [4.8, 0.9], [6.2, 0]
      ],
    },
  ),
  'lean': MikoMotionDef(
    id: 'lean',
    label: 'Peek',
    dur: 4.8,
    idle: true,
    tracks: {
      'bodyAngleX': [[0, 0], [0.9, 6], [3.4, 6], [4.4, 0]],
      'bodyAngleZ': [[0, 0], [0.9, -3], [3.4, -3], [4.4, 0]],
      'angleX': [[0, 0], [0.9, 9], [2.0, 7], [2.6, 10], [3.4, 8], [4.4, 0]],
      'angleY': [[0, 0], [0.9, -6], [3.4, -5], [4.4, 0]],
      'angleZ': [[0, 0], [0.9, 10], [2.2, 12], [3.4, 9], [4.4, 0]],
      'armAngle': [[0, 0], [0.9, -3], [3.4, -3], [4.4, 0]],
      'handAngle': [[0, 0], [0.9, 3], [3.4, 3], [4.4, 0]],
      'gazeY': [[0, 0], [0.6, 0.45], [3.4, 0.4], [4.2, 0]],
      'gazeX': [[0, 0], [1.5, 0], [1.8, -0.3], [2.3, 0.2], [2.8, 0], [4.2, 0]],
      'eyeOpen': [[0, 1], [0.6, 1.1], [3.4, 1.08], [4.2, 1]],
      'browY': [[0, 0], [0.6, 0.45], [3.4, 0.4], [4.2, 0]],
      'browAngle': [[0, 0], [0.6, -0.3], [3.4, -0.3], [4.2, 0]],
      'blush': [[0, 0], [1.2, 0.25], [3.4, 0.25], [4.4, 0]],
      'breath': [[0, 0], [0.8, 0.8], [3.4, 0.6], [4.4, 0], [4.8, 0.2]],
    },
  ),
  'hum': MikoMotionDef(
    id: 'hum',
    label: 'Listen',
    dur: 5.6,
    idle: true,
    tracks: {
      'angleY': [
        [0, 0], [0.45, -5], [0.9, 2], [1.35, -5], [1.8, 2], [2.25, -5],
        [2.7, 2], [3.15, -5], [3.6, 2], [4.05, -4], [4.8, 0]
      ],
      'angleZ': [[0, 0], [0.9, 8], [1.8, -8], [2.7, 8], [3.6, -8], [4.6, 0]],
      'angleX': [[0, 0], [0.9, 4], [1.8, -4], [2.7, 4], [3.6, -4], [4.6, 0]],
      'bodyAngleZ': [[0, 0], [0.9, -3], [1.8, 3], [2.7, -3], [3.6, 3], [4.6, 0]],
      'bodyAngleX': [[0, 0], [1.8, 2], [3.6, -2], [4.8, 0]],
      'handAngle': [[0, 0], [0.9, 3], [1.8, -3], [2.7, 3], [3.6, -3], [4.6, 0]],
      'fingerTap': [
        [0, 0], [0.45, 1], [0.9, 0], [1.35, 1], [1.8, 0], [2.25, 1],
        [2.7, 0], [3.15, 1], [3.6, 0], [5.6, 0]
      ],
      'gazeX': [[0, 0], [0.9, 0.3], [1.8, -0.3], [2.7, 0.3], [3.6, -0.3], [4.6, 0]],
      'eyeOpen': [[0, 1], [0.4, 0.72], [4.6, 0.72], [5.3, 1]],
      'eyeSmile': [[0, 0], [0.4, 0.55], [4.6, 0.55], [5.3, 0]],
      'blush': [[0, 0], [0.8, 0.3], [4.6, 0.3], [5.6, 0]],
      'browY': [[0, 0], [0.5, 0.25], [4.6, 0.25], [5.4, 0]],
      'breath': [
        [0, 0], [0.9, 0.9], [1.8, 0.2], [2.7, 0.9], [3.6, 0.2],
        [4.6, 0.8], [5.6, 0]
      ],
    },
  ),
  'waiting': MikoMotionDef(
    id: 'waiting',
    label: 'Fidget',
    dur: 6.4,
    idle: true,
    tracks: {
      'bodyAngleZ': [[0, 0], [0.9, 5], [2.4, 4], [3.3, -5], [5.2, -4], [6.4, 0]],
      'bodyAngleX': [[0, 0], [0.9, 3], [3.3, -3], [5.2, -2], [6.4, 0]],
      'angleZ': [[0, 0], [1.0, -6], [2.4, -4], [3.4, 6], [5.2, 5], [6.4, 0]],
      'angleX': [[0, 0], [1.2, -8], [2.2, 2], [3.6, 12], [5.0, 10], [6.2, 0]],
      'angleY': [[0, 0], [1.2, -3], [2.2, 2], [3.6, -2], [6.2, 0]],
      'armAngle': [[0, 0], [0.9, 3], [3.3, -3], [5.2, -2], [6.4, 0]],
      'handAngle': [[0, 0], [1.2, 3], [3.4, -3], [6.4, 0]],
      'fingerTap': [
        [0, 0], [4.2, 0], [4.35, 1], [4.5, 0], [4.7, 1], [4.85, 0], [6.4, 0]
      ],
      'gazeX': [
        [0, 0], [0.9, -0.7], [1.9, -0.6], [2.1, 0], [2.7, 0], [2.9, 0.8],
        [5.0, 0.7], [5.4, 0], [6.4, 0]
      ],
      'gazeY': [[0, 0], [0.9, -0.2], [2.1, 0], [2.9, 0.3], [5.4, 0]],
      'eyeOpen': [
        [0, 1], [2.0, 1], [2.2, 1.06], [2.8, 1.05], [3.1, 0.85],
        [5.4, 0.85], [6.2, 1]
      ],
      'browAngle': [
        [0, 0], [0.9, -0.35], [2.0, -0.35], [2.3, 0], [3.1, -0.4],
        [5.4, -0.35], [6.4, 0]
      ],
      'browY': [[0, 0], [2.2, 0.4], [2.8, 0.35], [3.2, 0], [6.4, 0]],
      'breath': [
        [0, 0.3], [0.9, 0.8], [2.0, 0.3], [2.6, 0.9], [3.4, 0.2],
        [4.4, 0.8], [5.6, 0], [6.4, 0.2]
      ],
    },
  ),
  'spaceOut': MikoMotionDef(
    id: 'spaceOut',
    label: 'Daydream',
    dur: 7.4,
    idle: true,
    tracks: {
      'gazeX': [[0, 0], [1.4, -0.55], [4.8, -0.6], [5.6, 0.1], [7.0, 0]],
      'gazeY': [[0, 0], [1.4, 0.6], [4.8, 0.55], [5.6, 0], [7.0, 0]],
      'angleX': [[0, 0], [2.0, -9], [4.8, -10], [6.0, 2], [7.4, 0]],
      'angleY': [[0, 0], [2.0, 7], [4.8, 8], [6.0, -2], [7.4, 0]],
      'angleZ': [[0, 0], [2.0, 9], [4.8, 11], [6.0, 2], [7.4, 0]],
      'bodyAngleZ': [[0, 0], [2.2, 3], [4.8, 3.5], [6.4, 0]],
      'bodyAngleX': [[0, 0], [2.2, -2], [4.8, -2], [6.4, 0]],
      'handAngle': [[0, 0], [2.2, 4], [4.8, 5], [6.4, 0]],
      'armAngle': [[0, 0], [2.2, 2], [4.8, 2], [6.4, 0]],
      'eyeOpen': [
        [0, 1], [1.4, 0.8], [3.0, 0.8], [3.35, 0.56], [3.8, 0.8],
        [4.8, 0.8], [5.6, 1.04], [6.4, 1]
      ],
      'browY': [[0, 0], [1.6, 0.15], [4.8, 0.15], [5.6, 0.35], [6.6, 0]],
      'breath': [
        [0, 0], [1.6, 0.9], [3.4, 0], [5.0, 0.9], [6.2, 0.1], [7.4, 0]
      ],
    },
  ),
};

double sampleMotionTrack(List<List<double>> keys, double t) {
  if (t <= keys.first[0]) return keys.first[1];
  final n = keys.length - 1;
  if (t >= keys[n][0]) return keys[n][1];
  var i = 0;
  while (t > keys[i + 1][0]) {
    i++;
  }
  final t0 = keys[i][0], v0 = keys[i][1];
  final t1 = keys[i + 1][0], v1 = keys[i + 1][1];
  double tan(int j) {
    if (j <= 0 || j >= n) return 0.0;
    return (keys[j + 1][1] - keys[j - 1][1]) /
        math.max(1e-5, keys[j + 1][0] - keys[j - 1][0]);
  }

  final h = math.max(1e-5, t1 - t0);
  final u = (t - t0) / h;
  final m0 = tan(i) * h;
  final m1 = tan(i + 1) * h;
  final u2 = u * u;
  final u3 = u2 * u;
  return (2 * u3 - 3 * u2 + 1) * v0 +
      (u3 - 2 * u2 + u) * m0 +
      (-2 * u3 + 3 * u2) * v1 +
      (u3 - u2) * m1;
}
