import 'dart:math';

import 'body.dart';

enum Pose { front, side }

/// Everything that makes one exercise different from another. The counter
/// knows no exercise by name. The database holds the same limits in
/// `exercise_rules`; a test compares the two.
enum Exercise {
  arm(
    view: Pose.front,
    goals: (from: 45, to: 170, usual: 120),
    tolerance: 5,
    rest: 25,
    maxLean: 20,
  ),
  leg(
    view: Pose.front,
    goals: (from: 20, to: 50, usual: 30),
    tolerance: 3,
    rest: 10,
    maxLean: 25,
  ),
  knee(
    view: Pose.side,
    goals: (from: 45, to: 90, usual: 75),
    tolerance: 5,
    rest: 25,
    maxLean: 35,
  );

  const Exercise({
    required this.view,
    required this.goals,
    required this.tolerance,
    required this.rest,
    required this.maxLean,
  });

  /// How the person stands to the camera.
  final Pose view;

  /// The goals a physio may set, in degrees. The lowest one stays well away
  /// from [rest], so that a drifting limb cannot count.
  final ({int from, int to, int usual}) goals;

  /// A movement counts from the goal minus this many degrees.
  final int tolerance;

  /// Under this many degrees the limb is back at rest.
  final int rest;

  /// The body may lean this far while moving.
  final int maxLean;

  int countsFrom(int goal) => goal - tolerance;

  /// Where the fan is pinned.
  Joint pivot(Side s) => switch (this) {
    arm => s.shoulder,
    leg => s.hip,
    knee => s.knee,
  };

  /// How far the limb has moved away from rest, in degrees.
  double opened(Body b, Side s) => switch (this) {
    arm => angleAt(b[s.shoulder], b[s.hip], b[s.elbow]),
    leg => _legOut(b, s),
    knee => max(0, angleAt(b[s.knee], b[s.hip], b[s.ankle]) - 90),
  };

  /// How far the body leans, whichever way.
  double lean(Body b, Side s) => switch (view) {
    Pose.front => tilt(b.shoulders, b.hips).abs(),
    Pose.side => tilt(b[s.shoulder], b[s.hip]).abs(),
  };

  /// On a chair the thigh lies. Without this, standing up straightens the knee
  /// and would count as a repetition.
  bool sits(Body b, Side s) =>
      view == Pose.front || tilt(b[s.hip], b[s.knee]).abs() > 50;

  /// The leg against the line of the body, so that leaning over does not help.
  static double _legOut(Body b, Side s) {
    final out = tilt(b[s.hip], b[s.ankle]) - tilt(b.shoulders, b.hips);
    // The person's right side is on the left of a picture that is not mirrored.
    return max(0, s == Side.right ? -out : out);
  }

  /// The parts that must be seen, and the points that prove each one.
  Map<Part, List<Joint>> needs(Side s) => view == Pose.front
      ? const {
          Part.head: [Joint.nose],
          Part.shoulders: [Joint.leftShoulder, Joint.rightShoulder],
          Part.arms: [Joint.leftElbow, Joint.rightElbow],
          Part.hips: [Joint.leftHip, Joint.rightHip],
          Part.knees: [Joint.leftKnee, Joint.rightKnee],
          Part.feet: [Joint.leftAnkle, Joint.rightAnkle],
        }
      : {
          Part.head: [s.ear],
          Part.shoulders: [s.shoulder],
          Part.hips: [s.hip],
          Part.knees: [s.knee],
          Part.feet: [s.ankle],
        };
}

enum Part { head, shoulders, arms, hips, knees, feet }
