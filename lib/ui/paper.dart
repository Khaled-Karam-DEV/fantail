import 'dart:math';

import 'package:flutter/material.dart';

import '../motion/body.dart';
import 'look.dart';

/// [length] away from [from], in degrees where 0 is straight down and
/// positive turns to the right of the screen.
Offset swing(Offset from, double degrees, double length) {
  final a = degrees * pi / 180;
  return from + Offset(sin(a), cos(a)) * length;
}

/// A folding fan, pinned at [pin].
class Fan {
  const Fan({
    required this.pin,
    required this.radius,
    required this.sweep,
    required this.room,
    this.start = 0,
    this.way = 1,
    this.blades = 12,
    this.flare = 0,
    this.hurtAt,
  });

  final Offset pin;
  final double radius;

  /// How far it is open, in degrees.
  final double sweep;
  final Room room;

  /// Where the first stick is.
  final double start;

  /// 1 opens to the right of the screen, -1 to the left.
  final int way;
  final int blades;

  /// 0 to 1, the moment the paper snaps tight.
  final double flare;

  /// Where it hurt, in degrees. That blade is red.
  final double? hurtAt;

  void paint(Canvas canvas) {
    // Closed it is a single stick. A path without any width is not drawn on
    // every phone, so it never gets thinner than this.
    final open = max(sweep, 2.5);
    final one = open / blades;
    final outer = radius * (1 + flare * .05);
    final inner = radius * .36;
    final tip = radius * .035;
    final red = hurtAt == null
        ? -1
        : ((hurtAt! / open) * blades).ceil().clamp(1, blades) - 1;
    Offset at(double deg, double r) => swing(pin, (start + deg) * way, r);
    final brush = Paint()..isAntiAlias = true;
    void shape(List<Offset> o, Color c) =>
        canvas.drawPath(Path()..addPolygon(o, true), brush..color = c);

    for (var i = 0; i < blades; i++) {
      final a = i * one, m = a + one / 2, b = a + one;
      final hurt = i == red;
      canvas.drawLine(
        pin,
        at(m, inner + tip),
        Paint()
          ..color = hurt ? Look.redDark : Look.wood
          ..strokeWidth = max(1, radius * .013),
      );
      // Each strip of the paper has a lit and a shaded half: that is the pleat.
      void strip(double from, double to, Color lit, Color dark) {
        final r0 = inner + (outer - inner) * from;
        final r1 = inner + (outer - inner) * to;
        shape([
          at(a - .15, r0),
          at(a - .15, r1),
          at(m, r1 + tip),
          at(m, r0 + tip),
        ], lit);
        shape([
          at(m - .15, r0 + tip),
          at(m - .15, r1 + tip),
          at(b, r1),
          at(b, r0),
        ], dark);
      }

      Color shade(Color c) => Color.lerp(c, Look.ink, .14)!;
      if (hurt) {
        strip(0, 1, Look.red, Look.redDark);
      } else {
        strip(0, 1, Look.paper, Look.paperShade);
        strip(.6, .84, room.band, shade(room.band));
        strip(.9, 1, room.edge, shade(room.edge));
      }
    }
  }

  /// The place the fan has to reach, drawn on the wall behind it.
  void paintGoal(Canvas canvas, double goal) {
    final r = radius * 1.04;
    final from = (90 - (start + (way > 0 ? goal : 0)) * way) * pi / 180;
    canvas.drawPath(
      Path()
        ..moveTo(pin.dx, pin.dy)
        ..arcTo(
          Rect.fromCircle(center: pin, radius: r),
          from,
          goal * pi / 180,
          false,
        )
        ..close(),
      Paint()..color = room.goal,
    );
  }
}

/// What a paper person wears.
class Cloth {
  const Cloth({
    required this.skin,
    required this.hair,
    this.top = Look.ink,
    this.legs = Look.teal,
    this.shoes = Look.ink,
    this.bun = false,
  });

  final Color skin;
  final Color hair;
  final Color top;
  final Color legs;
  final Color shoes;
  final bool bun;

  /// Cut out of one colour.
  const Cloth.all(Color c)
    : skin = c,
      hair = c,
      top = c,
      legs = c,
      shoes = c,
      bun = false;

  /// The person in front of the camera. Plain paper: we guess nothing.
  static const you = Cloth(skin: Look.paperShade, hair: Look.wood);

  /// Rosa, the invented patient of the demo.
  static const rosa = Cloth(
    skin: Color(0xFFB8754B),
    hair: Color(0xFFF3EDE6),
    bun: true,
  );
}

/// A person cut from card, with brass pins for joints. [at] gives the place of
/// each joint on the screen.
class Figure {
  const Figure({
    required this.at,
    required this.unit,
    required this.cloth,
    required this.sideways,
    this.front = Side.right,
    this.pins = true,
  });

  final Offset Function(Joint) at;

  /// The size of one hundredth of the trunk, more or less.
  final double unit;
  final Cloth cloth;

  /// Seen from the side, sitting.
  final bool sideways;

  /// The side that is nearer to us, or that moves.
  final Side front;

  final bool pins;

  void paint(Canvas canvas) {
    final back = front == Side.left ? Side.right : Side.left;
    final chest = (at(Joint.leftShoulder) + at(Joint.rightShoulder)) / 2;
    final hips = (at(Joint.leftHip) + at(Joint.rightHip)) / 2;
    _leg(canvas, back, sideways);
    if (sideways) _arm(canvas, back, true);
    _leg(canvas, front, false);
    if (!sideways) _arm(canvas, back, false);

    final up = (chest - hips) / max(1, (chest - hips).distance);
    final head = chest + up * 56 * unit;
    _limb(
      canvas,
      chest + up * 4 * unit,
      chest + up * 32 * unit,
      9,
      9,
      _shade(cloth.skin, Look.ink, .14),
    );
    _trunk(canvas, chest, hips, up);
    _head(canvas, head, up);
    _arm(canvas, front, false);
    if (!pins) return;
    for (final s in Side.values) {
      if (sideways && s == back) continue;
      for (final j in [s.shoulder, s.elbow, s.hip, s.knee]) {
        _pin(canvas, at(j));
      }
    }
  }

  void _trunk(Canvas canvas, Offset chest, Offset hips, Offset up) {
    final path = Path();
    if (sideways) {
      _limb(canvas, chest, hips, 23, 22, cloth.top);
      return;
    }
    final l = at(front.shoulder), r = at(_other.shoulder);
    final a = at(front.hip), b = at(_other.hip);
    final out = (l - r) / max(1, (l - r).distance) * unit;
    final hip = (a - b) / max(1, (a - b).distance) * unit;
    final u = up * unit;
    path
      ..moveTo(l.dx + out.dx * 13 - u.dx * 2, l.dy + out.dy * 13 - u.dy * 2)
      ..quadraticBezierTo(
        l.dx + out.dx * 11 + u.dx * 13,
        l.dy + out.dy * 11 + u.dy * 13,
        l.dx - out.dx * 12 + u.dx * 15,
        l.dy - out.dy * 12 + u.dy * 15,
      )
      ..lineTo(r.dx + out.dx * 12 + u.dx * 15, r.dy + out.dy * 12 + u.dy * 15)
      ..quadraticBezierTo(
        r.dx - out.dx * 11 + u.dx * 13,
        r.dy - out.dy * 11 + u.dy * 13,
        r.dx - out.dx * 13 - u.dx * 2,
        r.dy - out.dy * 13 - u.dy * 2,
      )
      ..lineTo(b.dx - hip.dx * 19 - u.dx * 9, b.dy - hip.dy * 19 - u.dy * 9)
      ..lineTo(a.dx + hip.dx * 19 - u.dx * 9, a.dy + hip.dy * 19 - u.dy * 9)
      ..close();
    canvas.drawPath(path, Paint()..color = cloth.top);
  }

  Side get _other => front == Side.left ? Side.right : Side.left;

  void _head(Canvas canvas, Offset head, Offset up) {
    canvas
      ..save()
      ..translate(head.dx, head.dy)
      ..rotate(atan2(up.dx, -up.dy))
      ..scale(unit);
    if (cloth.bun) {
      canvas.drawCircle(
        const Offset(2, -37),
        10.5,
        Paint()..color = cloth.hair,
      );
    }
    canvas
      ..drawOval(
        Rect.fromCenter(center: Offset.zero, width: 46, height: 56),
        Paint()..color = cloth.skin,
      )
      ..drawPath(
        Path()
          ..moveTo(-25, 3)
          ..quadraticBezierTo(-30, -34, 0, -34)
          ..quadraticBezierTo(30, -34, 25, 3)
          ..quadraticBezierTo(19, -13, 4, -16)
          ..quadraticBezierTo(-18, -15, -25, 3)
          ..close(),
        Paint()..color = cloth.hair,
      )
      ..restore();
  }

  void _arm(Canvas canvas, Side s, bool dim) {
    Color c(Color x) => dim ? _shade(x, Look.ink, .25) : x;
    final e = at(s.elbow), w = at(s.wrist);
    final along = (w - e) / max(1, (w - e).distance);
    _limb(canvas, e, w, 10, 7, c(cloth.skin));
    canvas.drawCircle(
      w + along * 8 * unit,
      9 * unit,
      Paint()..color = c(cloth.skin),
    );
    _limb(
      canvas,
      at(s.shoulder),
      e,
      14,
      11,
      _shade(cloth.top, Look.paper, dim ? .05 : .13),
    );
  }

  void _leg(Canvas canvas, Side s, bool dim) {
    Color c(Color x) => dim ? _shade(x, Look.ink, .3) : x;
    final k = at(s.knee), a = at(s.ankle);
    final down = (a - k) / max(1, (a - k).distance);
    // Toes point away from the body, or forward when seen from the side.
    final toes = sideways
        ? Offset(down.dy, -down.dx) * (k.dx >= at(s.hip).dx ? 1.0 : -1.0)
        : Offset(a.dx >= at(_mate(s).ankle).dx ? 1 : -1, 0);
    final heel = a + down * 10 * unit;
    canvas.drawPath(
      Path()..addPolygon([
        a - toes * 9 * unit - down * 4 * unit,
        a + toes * 8 * unit - down * 6 * unit,
        heel + toes * (sideways ? 30 : 23) * unit,
        heel - toes * 10 * unit,
      ], true),
      Paint()..color = c(cloth.shoes),
    );
    _limb(canvas, k, a, 13, 9, c(_shade(cloth.legs, Look.ink, .14)));
    _limb(canvas, at(s.hip), k, 18, 14, c(cloth.legs));
  }

  /// A cut-out hole has no shades.
  Color _shade(Color c, Color to, double t) => pins ? Color.lerp(c, to, t)! : c;

  static Side _mate(Side s) => s == Side.left ? Side.right : Side.left;

  /// A strip of card with round ends, wider at [a] than at [b].
  void _limb(
    Canvas canvas,
    Offset a,
    Offset b,
    double wideA,
    double wideB,
    Color color,
  ) {
    final d = b - a;
    final n = d.distance < .01
        ? const Offset(1, 0)
        : Offset(-d.dy, d.dx) / d.distance;
    final ra = wideA * unit, rb = wideB * unit;
    final brush = Paint()..color = color;
    canvas
      ..drawPath(
        Path()
          ..addPolygon([a + n * ra, a - n * ra, b - n * rb, b + n * rb], true),
        brush,
      )
      ..drawCircle(a, ra, brush)
      ..drawCircle(b, rb, brush);
  }

  void _pin(Canvas canvas, Offset p) {
    canvas
      ..drawCircle(p, 4.3 * unit, Paint()..color = Look.brass)
      ..drawCircle(
        p - Offset(1.1, 1.3) * unit,
        1.5 * unit,
        Paint()..color = const Color(0xB3FFFFFF),
      );
  }
}
