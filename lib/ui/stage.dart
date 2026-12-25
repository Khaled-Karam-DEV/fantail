import 'dart:math';

import 'package:flutter/material.dart';

import '../motion/body.dart';
import '../motion/exercises.dart';
import 'look.dart';
import 'paper.dart';

/// Which part of the camera's picture the stage shows: the place between the
/// feet, and the height of a person. The defaults fit the prepared clips.
class Framing {
  const Framing({this.x = .375, this.feet = .925, this.tall = 1});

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
  final Framing frame;

  /// Where a joint of [b] is on a canvas of [size].
  Offset place(Body b, Joint j, Size size) {
    final ground = size.height * (1 - floor * .45);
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
      ground + (s.y - frame.feet) * tall,
    );
  }

  static int way(Exercise e, Side s) => s == Side.right ? 1 : -1;

  static double radius(Exercise e, double unit) =>
      unit *
      switch (e) {
        Exercise.arm => 178,
        Exercise.leg => 196,
        Exercise.knee => 150,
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
    fan(kept ?? opened, from: start.clamp(-12, 12)).paint(canvas);
    Figure(
      at: at,
      unit: unit,
      cloth: cloth,
      sideways: exercise.view == Pose.side,
      front: side,
    ).paint(canvas);
  }

  void _chair(Canvas canvas, Offset hips, double u, int turn, Size size) {
    final wood = Paint()..color = Look.wood;
    final ground = size.height * (1 - floor * .45) + 8 * u;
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
    final ground = size.height * (1 - floor * .45) + 8 * u;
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
