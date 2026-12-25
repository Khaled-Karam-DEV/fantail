import 'dart:math';
import 'dart:typed_data';

import '../motion/body.dart';

/// One picture of the camera as Android gives it (YUV 420), and how it has to
/// be turned to stand upright.
class Shot {
  const Shot({
    required this.wide,
    required this.high,
    required this.y,
    required this.u,
    required this.v,
    required this.yRow,
    required this.uvRow,
    required this.uvStep,
    required this.turn,
  });

  final int wide;
  final int high;
  final Uint8List y;
  final Uint8List u;
  final Uint8List v;
  final int yRow;
  final int uvRow;
  final int uvStep;

  /// Degrees clockwise: 0, 90, 180 or 270.
  final int turn;

  /// Width over height once it stands upright.
  double get shape => turn % 180 == 0 ? wide / high : high / wide;
}

/// The model looks at a square of this many pixels.
const modelSide = 256;

/// Turns [s] upright and fits it into the model's square, with black borders.
Uint8List toModel(Shot s) {
  final out = Uint8List(modelSide * modelSide * 3);
  final flat = s.turn % 180 == 0;
  final w = flat ? s.wide : s.high, h = flat ? s.high : s.wide;
  final step = max(w, h) / modelSide;
  final x0 = (modelSide - w / step) / 2, y0 = (modelSide - h / step) / 2;
  final cos = switch (s.turn) {
    0 => 1,
    180 => -1,
    _ => 0,
  };
  final sin = switch (s.turn) {
    90 => 1,
    270 => -1,
    _ => 0,
  };
  for (var j = 0; j < modelSide; j++) {
    for (var i = 0; i < modelSide; i++) {
      // Where this point is in the upright picture, seen from its middle.
      final px = (i + .5 - x0) * step - w / 2;
      final py = (j + .5 - y0) * step - h / 2;
      if (px.abs() >= w / 2 || py.abs() >= h / 2) continue;
      // And in the picture as the camera lies in the phone.
      final cx = (px * cos + py * sin + s.wide / 2).floor();
      final cy = (py * cos - px * sin + s.high / 2).floor();
      if (cx < 0 || cy < 0 || cx >= s.wide || cy >= s.high) continue;
      final uv = (cy >> 1) * s.uvRow + (cx >> 1) * s.uvStep;
      final y = s.y[cy * s.yRow + cx];
      final u = s.u[uv] - 128, v = s.v[uv] - 128;
      final o = (j * modelSide + i) * 3;
      out[o] = (y + 1.402 * v).round().clamp(0, 255);
      out[o + 1] = (y - .344 * u - .714 * v).round().clamp(0, 255);
      out[o + 2] = (y + 1.772 * u).round().clamp(0, 255);
    }
  }
  return out;
}

/// The model's answer: 17 times y, x and how sure, as shares of the square.
/// [shape] is width over height of the picture inside the square. Null when
/// there is nobody.
Body? fromModel(List<double> a, int ms, double shape) {
  // One picture height, measured in squares.
  final high = shape > 1 ? 1 / shape : 1.0;
  final left = (1 - min(shape, 1.0)) / 2, top = (1 - high) / 2;
  final b = Body(ms, wide: shape, [
    for (var i = 0; i < 17; i++)
      Spot((a[i * 3 + 1] - left) / high, (a[i * 3] - top) / high, a[i * 3 + 2]),
  ]);
  const trunk = [
    Joint.leftShoulder,
    Joint.rightShoulder,
    Joint.leftHip,
    Joint.rightHip,
  ];
  final sure = trunk.fold(0.0, (n, j) => n + b[j].sure) / trunk.length;
  return sure < .15 ? null : b;
}
