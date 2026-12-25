import 'dart:math';

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../motion/body.dart';
import '../motion/exercises.dart';
import 'look.dart';
import 'paper.dart';

/// Which part of the camera's picture the stage shows: the place between the
/// feet, and the height of a person. The defaults fit the prepared clips.
class Framing {
  const Framing({this.x = .375, this.feet = .925, this.tall = 1});

  /// Puts the person in the middle of the stage with the feet on the floor,
  /// wherever they stand in the camera's picture.
  factory Framing.around(Body b, Exercise e, Side s) {
    final tall = b.shoulders.to(b.hips) / _trunk;
    final front = e.view == Pose.front;
    return Framing(
      // Sitting, the knee is in the middle and not the hip.
      x: b.hips.x + (front ? 0 : way(e, s) * -.1 * tall),
      feet: b.hips.y + (front ? .39 : .223) * tall,
      tall: tall,
    );
  }

  static int way(Exercise e, Side s) => s == Side.right ? 1 : -1;
  static const _trunk = 118 * .00212;

  Framing toward(Framing o, double t) => Framing(
    x: x + (o.x - x) * t,
    feet: feet + (o.feet - feet) * t,
    tall: tall + (o.tall - tall) * t,
  );

  final double x;
  final double feet;

  /// 1 when a person fills about four fifths of the picture.
  final double tall;
}

/// The wall and the floor with the paper person on it, and the fan that opens
/// with the limb. Like a mirror: your right arm is on the right.
class StagePainter extends CustomPainter {
  const StagePainter({
    required this.body,
    required this.exercise,
    required this.side,
    required this.goal,
    required this.cloth,
    this.opened = 0,
    this.kept,
    this.flare = 0,
    this.hurtAt,
    this.floor = .12,
    this.frame = const Framing(),
    this.showGoal = true,
    this.ghost = false,
    this.sore,
  });

  final Body? body;
  final Exercise exercise;
  final Side side;
  final int goal;
  final Cloth cloth;

  /// Degrees the limb is open now.
  final double opened;

  /// Degrees of a fan that stays open although the limb goes back.
  final double? kept;
  final double flare;
  final double? hurtAt;

  /// The share of the height that is floor.
  final double floor;
  final bool showGoal;

  /// Nobody is there: only the empty place where somebody should be.
  final bool ghost;

  /// Where it hurts, marked in red.
  final Place? sore;
  final Framing frame;

  /// Where a joint of [b] is on a canvas of [size].
  Offset place(Body b, Joint j, Size size) {
    final ground = _ground(size);
    // One picture height on the screen: as large as the wall allows, with
    // room for the open fan.
    final tall =
        min(
          ground / .9,
          size.width /
              switch (exercise) {
                Exercise.arm => .66,
                Exercise.leg => .72,
                Exercise.knee => .63,
              },
        ) /
        frame.tall;
    final aside = switch (exercise) {
      Exercise.arm => .152,
      Exercise.leg => .06,
      Exercise.knee => .112,
    };
    final s = b[j];
    return Offset(
      size.width / 2 -
          (s.x - frame.x + aside * frame.tall * way(exercise, side)) * tall,
      ground + (s.y - frame.feet) * tall - _lift * tall * .00212,
    );
  }

  double _ground(Size size) => size.height * (1 - floor * .45);

  /// A fan that is longer than the leg needs room below the feet.
  double get _lift => switch (exercise) {
    Exercise.arm => 0,
    Exercise.leg => 24,
    Exercise.knee => 30,
  };

  static int way(Exercise e, Side s) => Framing.way(e, s);

  /// The radius of the open fan for [b] on a canvas of [size].
  double fanRadius(Body b, Size size) {
    Offset at(Joint j) => place(b, j, size);
    final chest = (at(Joint.leftShoulder) + at(Joint.rightShoulder)) / 2;
    final hips = (at(Joint.leftHip) + at(Joint.rightHip)) / 2;
    return radius(exercise, max(.2, (chest - hips).distance / 118));
  }

  static double radius(Exercise e, double unit) =>
      unit *
      switch (e) {
        Exercise.arm => 178,
        Exercise.leg => 196,
        Exercise.knee => 126,
      };

  @override
  void paint(Canvas canvas, Size size) {
    final room = Room.of(exercise);
    canvas.drawRect(
      Rect.fromLTRB(0, size.height * (1 - floor), size.width, size.height),
      Paint()..color = room.floor,
    );
    final b = body;
    if (b == null) return;
    Offset at(Joint j) => place(b, j, size);
    final chest = (at(Joint.leftShoulder) + at(Joint.rightShoulder)) / 2;
    final hips = (at(Joint.leftHip) + at(Joint.rightHip)) / 2;
    final unit = max(.2, (chest - hips).distance / 118);
    final turn = way(exercise, side);
    final pin = at(exercise.pivot(side));
    final end = at(exercise == Exercise.arm ? side.elbow : side.ankle);
    final limb = tilt(Spot(pin.dx, pin.dy), Spot(end.dx, end.dy)) * turn;
    final start = kept == null ? limb - opened : 0.0;

    Fan fan(double sweep, {double from = 0}) => Fan(
      pin: pin,
      radius: radius(exercise, unit),
      sweep: sweep,
      start: from,
      way: turn,
      room: room,
      flare: flare,
      hurtAt: hurtAt,
      blades: exercise == Exercise.leg ? 8 : 12,
    );
    if (showGoal) fan(1).paintGoal(canvas, goal.toDouble());
    if (exercise == Exercise.knee) _chair(canvas, hips, unit, turn, size);
    if (exercise == Exercise.leg) _hold(canvas, at, unit, turn, size);
    if (!ghost) fan(kept ?? opened, from: start.clamp(-12, 12)).paint(canvas);
    Figure(
      at: at,
      unit: unit,
      cloth: ghost ? Cloth.all(room.goal) : cloth,
      pins: !ghost,
      sideways: exercise.view == Pose.side,
      front: side,
    ).paint(canvas);
    if (sore case final p?) {
      final o = placeOf(b, p, size);
      canvas
        ..drawCircle(o, 17 * unit, Paint()..color = Look.paper)
        ..drawCircle(o, 13 * unit, Paint()..color = Look.red);
    }
  }

  /// Where [p] is on the canvas, on the side that works.
  Offset placeOf(Body b, Place p, Size size) {
    Offset at(Joint j) => place(b, j, size);
    final chest = (at(Joint.leftShoulder) + at(Joint.rightShoulder)) / 2;
    final hips = (at(Joint.leftHip) + at(Joint.rightHip)) / 2;
    return switch (p) {
      Place.neck => chest + (chest - hips) * .16,
      Place.back => Offset.lerp(chest, hips, .62)!,
      Place.shoulder => at(side.shoulder),
      Place.elbow => at(side.elbow),
      Place.wrist => at(side.wrist),
      Place.hip => at(side.hip),
      Place.knee => at(side.knee),
      Place.ankle => at(side.ankle),
    };
  }

  void _chair(Canvas canvas, Offset hips, double u, int turn, Size size) {
    final wood = Paint()..color = Look.wood;
    final ground = _ground(size) + (8 - _lift) * u;
    final seat = hips.dy + 22 * u;
    Rect r(double x0, double y0, double x1, double y1) => Rect.fromPoints(
      Offset(hips.dx + x0 * u * turn, y0),
      Offset(hips.dx + x1 * u * turn, y1),
    );
    canvas
      ..drawRect(r(-34, seat, 62, seat + 11 * u), wood)
      ..drawRect(r(-34, seat - 112 * u, -24, ground), wood)
      ..drawRect(r(50, seat, 60, ground), wood)
      ..drawRect(r(-34, seat - 112 * u, -22, seat - 74 * u), wood);
  }

  /// The back of a chair to hold on to, at the other hand.
  void _hold(
    Canvas canvas,
    Offset Function(Joint) at,
    double u,
    int turn,
    Size size,
  ) {
    final wood = Paint()..color = Look.wood;
    final other = side == Side.right ? Side.left : Side.right;
    final hand = at(other.wrist);
    final ground = _ground(size) + (8 - _lift) * u;
    final x = hand.dx - 10 * u * turn;
    Rect r(double x0, double y0, double x1, double y1) => Rect.fromPoints(
      Offset(x + x0 * u * turn, y0),
      Offset(x + x1 * u * turn, y1),
    );
    canvas
      ..drawRect(r(-26, hand.dy + 6 * u, 26, hand.dy + 18 * u), wood)
      ..drawRect(r(-26, hand.dy + 6 * u, -18, ground), wood)
      ..drawRect(r(18, hand.dy + 6 * u, 26, ground), wood)
      ..drawRect(r(-26, hand.dy + 34 * u, 26, hand.dy + 42 * u), wood)
      ..drawRect(r(-26, hand.dy + 84 * u, 26, hand.dy + 94 * u), wood);
  }

  @override
  bool shouldRepaint(StagePainter old) => true;
}
