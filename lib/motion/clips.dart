import 'dart:math';

import 'body.dart';
import 'exercises.dart';

/// Prepared movement for the demo and the tests. No camera, no person: each
/// clip is a short list of (seconds, how far, lean, how much of the body is in
/// the picture). How far is a share of the goal.
enum Clip {
  good([(0, 0), (1.3, 1.04), (1.7, 1.05), (3, 0), (3.5, 0)]),
  half([(0, 0), (.9, .56), (1.1, .57), (2, 0), (2.6, 0)]),
  fast([(0, 0), (.3, 1.06), (.62, 0), (1.3, 0)]),
  slow([(0, 0), (4.5, 1.05), (6, 1.05), (10.5, 0), (11, 0)]),
  shaky([(0, 0), (1.6, 1.03), (2.6, 1.05), (4.2, 0), (4.8, 0)], shake: 5),
  leaning([(0, 0), (1.3, 1.04), (1.7, 1.05), (3, 0), (3.5, 0)], lean: 32),
  away([(0, 0), (4.2, 0)], leaves: true),
  rest([(0, 0), (1, 0)]);

  const Clip(this.keys, {this.shake = 1.0, this.lean = 0, this.leaves = false});

  final List<(double, double)> keys;

  /// Trembling, in degrees.
  final double shake;
  final double lean;

  /// Walks up to the phone and back, so the feet leave the picture.
  final bool leaves;

  double get seconds => keys.last.$1;

  /// How far at [t] seconds, as a share of the goal.
  double at(double t) {
    for (var i = 1; i < keys.length; i++) {
      if (t > keys[i].$1) continue;
      final (t0, a) = keys[i - 1];
      final (t1, b) = keys[i];
      return a + (b - a) * _ease((t - t0) / (t1 - t0));
    }
    return keys.last.$2;
  }

  static double _ease(double x) => (1 - cos(pi * x.clamp(0, 1))) / 2;
}

/// The invented patient of the demo: performs clips one after another.
class Performer {
  Performer(this.exercise, this.side, this.goal, {int seed = 7})
    : _dice = Random(seed);

  final Exercise exercise;
  final Side side;
  final int goal;
  final Random _dice;
  final _queue = <Clip>[];
  final _tremble = <Joint, (double, double)>{};

  Clip _now = Clip.rest;
  double _began = 0;

  Clip get now => _now;
  bool get idle => _queue.isEmpty && _now == Clip.rest;

  void add(Clip c) => _queue.add(c);

  /// This one next, whatever was planned.
  void askFor(Clip c) => _queue
    ..clear()
    ..add(c);

  Body at(int ms) {
    final t = ms / 1000;
    while (t - _began >= _now.seconds) {
      _began += _now.seconds;
      if (_queue.isEmpty) {
        _now = Clip.rest;
        if (t - _began > 1) _began = t;
      } else {
        _now = _queue.removeAt(0);
      }
    }
    final into = t - _began;
    final share = _now.at(into);
    final shake = _now.shake * sin(t * 2 * pi * 5.3) * min(1, share * 3);
    final near = _now.leaves ? sin(pi * into / _now.seconds) : 0.0;
    return pose(
      ms,
      exercise,
      side,
      max(0, goal * share + shake),
      lean: _now.lean * min(1, share),
      zoom: 1 + near * .9,
      tremble: _wobble,
    );
  }

  /// A camera never sees the same point twice in the same place.
  (double, double) _wobble(Joint j) {
    final (x, y) = _tremble[j] ?? (0.0, 0.0);
    double next(double v) => v * .7 + (_dice.nextDouble() - .5) * .003;
    return _tremble[j] = (next(x), next(y));
  }
}

/// A body doing [exercise] with the limb [degrees] away from rest.
Body pose(
  int ms,
  Exercise exercise,
  Side side,
  double degrees, {
  double lean = 0,
  double zoom = 1,
  double sure = .9,
  (double, double) Function(Joint)? tremble,
}) {
  final k = .00212 * zoom;
  final sign = side == Side.right ? -1.0 : 1.0; // not mirrored
  final spots = List.filled(Joint.values.length, const Spot(0, 0));
  // Down is 0 degrees, and positive is to the right of the picture.
  Spot go(Spot from, double deg, double length) => Spot(
    from.x + sin(deg * pi / 180) * length * k,
    from.y + cos(deg * pi / 180) * length * k,
  );
  void put(Joint j, Spot s) {
    final (dx, dy) = tremble?.call(j) ?? (0.0, 0.0);
    spots[j.index] = Spot(s.x + dx, s.y + dy, sure);
  }

  final front = exercise.view == Pose.front;
  final hips = Spot(front ? .375 : .375 - sign * .1, front ? .535 : .56);
  final tip = front ? -lean * sign : lean * sign;
  final chest = go(hips, 180 + tip, 118);
  final head = go(chest, 180 + tip, 54);
  put(Joint.nose, front ? head : go(head, 90 * sign, 20));
  put(Joint.leftEye, go(head, 135, 12));
  put(Joint.rightEye, go(head, 225, 12));

  if (front) {
    for (final s in Side.values) {
      final out = s == Side.right ? -1.0 : 1.0;
      final works = s == side;
      final arm = works && exercise == Exercise.arm ? degrees : 6.0;
      final leg = works && exercise == Exercise.leg ? degrees : 2.0;
      final shoulder = go(chest, 90 * out, 40);
      final hip = go(hips, 90 * out, 22);
      // The arm is measured against the line from the shoulder to the hip.
      final base = tilt(shoulder, hip) * out;
      final up = (exercise == Exercise.arm && works ? base + arm : arm) * out;
      final elbow = go(shoulder, up, 62);
      final knee = go(hip, (leg - tip * out) * out, 84);
      put(s.ear, go(head, 90 * out, 22));
      put(s.shoulder, shoulder);
      put(s.elbow, elbow);
      put(s.wrist, go(elbow, up - 2 * out, 56));
      put(s.hip, hip);
      put(s.knee, knee);
      put(s.ankle, go(knee, (leg - tip * out) * out, 82));
    }
  } else {
    for (final s in Side.values) {
      final works = s == side;
      final depth = works ? 0.0 : 5.0;
      final shoulder = go(chest, 90 * sign, depth);
      final hip = go(hips, 90 * sign, depth);
      final elbow = go(shoulder, 14 * sign, 58);
      final knee = go(hip, 90 * sign, 90);
      put(s.ear, go(head, 90 * sign, 2));
      put(s.shoulder, shoulder);
      put(s.elbow, elbow);
      put(s.wrist, go(elbow, 66 * sign, 52));
      put(s.hip, hip);
      put(s.knee, knee);
      put(s.ankle, go(knee, (works ? degrees : 0) * sign, 86));
    }
  }
  return Body(ms, spots);
}
