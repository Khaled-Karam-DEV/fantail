import 'dart:math';

import 'package:flutter/material.dart';

import '../app/weeks.dart';
import '../data/models.dart';
import '../motion/body.dart';
import '../motion/counter.dart';
import '../motion/exercises.dart';
import 'look.dart';
import 'paper.dart';
import 'words.dart';

/// A small fan that stands upright on its pin.
Fan standing(
  Offset pin,
  double radius,
  double sweep,
  Room room, {
  double? hurtAt,
  int blades = 8,
}) => Fan(
  pin: pin,
  radius: radius,
  sweep: sweep,
  start: 180 - sweep / 2,
  room: room,
  blades: blades,
  hurtAt: hurtAt,
);

void _hollow(Canvas canvas, Offset pin, double r, double sweep, Color color) {
  final from = (270 - sweep / 2) * pi / 180;
  canvas.drawPath(
    Path()
      ..moveTo(pin.dx, pin.dy)
      ..arcTo(
        Rect.fromCircle(center: pin, radius: r),
        from,
        sweep * pi / 180,
        false,
      )
      ..close(),
    Paint()..color = color,
  );
}

/// One place for each repetition. The full ones are fans.
class RowPainter extends CustomPainter {
  const RowPainter(this.all, this.full, this.room);

  final int all;
  final int full;
  final Room room;

  static const sweep = 116.0;

  static double heightFor(int all) => all > 12 ? 72 : 48;

  /// The pin and the radius of place [i].
  static (Offset, double) slot(int i, int all, Size size) {
    final rows = all > 12 ? 2 : 1;
    final inRow = (all / rows).ceil();
    final high = size.height / rows;
    final wide = min(high * 1.6, size.width / inRow);
    final r = min(wide * .54, high * .92);
    return (
      Offset(wide * (i % inRow + .5), high * (i ~/ inRow) + high / 2 + r / 2),
      r,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < all; i++) {
      final (pin, r) = slot(i, all, size);
      if (i < full) {
        standing(pin, r, sweep, room).paint(canvas);
      } else {
        _hollow(canvas, pin, r, sweep, const Color(0x2E34143C));
      }
    }
  }

  @override
  bool shouldRepaint(RowPainter o) =>
      o.full != full || o.all != all || o.room != room;
}

/// Seven days, each one a fan.
class WeekFans extends StatelessWidget {
  const WeekFans(this.file, this.monday, {this.size = 40, super.key});

  final PatientFile file;
  final DateTime monday;
  final double size;

  static String words(DayMark m) => switch (m) {
    DayMark.free => 'nothing asked',
    DayMark.coming => 'still to do',
    DayMark.missed => 'not done',
    DayMark.left => 'partly done',
    DayMark.done => 'done',
    DayMark.hurt => 'it hurt',
  };

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 0; i < 7; i++)
        Expanded(child: _day(addDays(monday, i), i + 1)),
    ],
  );

  Widget _day(DateTime day, int weekday) {
    final mark = file.mark(day);
    final now = day == file.today;
    return Semantics(
      label: '${dayLong(weekday)}, ${words(mark)}',
      excludeSemantics: true,
      child: Column(
        children: [
          CustomPaint(size: Size(size, size * .8), painter: _DayPainter(mark)),
          const SizedBox(height: 4),
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Text(
              dayShort(weekday),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
              style: Look.small.copyWith(
                fontSize: 14,
                color: now ? Look.ink : Look.inkSoft,
                fontWeight: now ? FontWeight.w700 : FontWeight.w500,
                fontVariations: [FontVariation.weight(now ? 700 : 500)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayPainter extends CustomPainter {
  const _DayPainter(this.mark);
  final DayMark mark;

  @override
  void paint(Canvas canvas, Size size) {
    final pin = Offset(size.width / 2, size.height * .96);
    final r = min(size.height * .92, size.width * .54);
    void fan(double sweep, {double? hurt}) => standing(
      pin,
      r,
      sweep,
      Room.arm,
      hurtAt: hurt,
      blades: sweep > 60 ? 8 : 4,
    ).paint(canvas);
    switch (mark) {
      case DayMark.free:
        canvas.drawCircle(
          pin - const Offset(0, 4),
          3,
          Paint()..color = Look.strawDeep,
        );
      case DayMark.coming:
        _hollow(canvas, pin, r, 116, Look.strawDeep);
      case DayMark.missed:
        // Still folded.
        _hollow(canvas, pin, r, 116, Look.strawDeep);
        canvas.drawLine(
          pin,
          pin - Offset(0, r),
          Paint()
            ..color = Look.wood
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round,
        );
      case DayMark.left:
        _hollow(canvas, pin, r, 116, Look.strawDeep);
        fan(48);
      case DayMark.done:
        fan(116);
      case DayMark.hurt:
        fan(116, hurt: 80);
    }
  }

  @override
  bool shouldRepaint(_DayPainter o) => o.mark != mark;
}

/// How far one exercise went, week by week: the fan is as open as the limb.
class ReachFans extends StatelessWidget {
  const ReachFans(this.file, this.exercise, this.side, {super.key});

  final PatientFile file;
  final Exercise exercise;
  final Side side;

  @override
  Widget build(BuildContext context) {
    final monday = mondayOf(file.today);
    final weeks = [for (var i = 5; i >= 0; i--) addDays(monday, -7 * i)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(exercise.title, style: Look.head.copyWith(fontSize: 20)),
        Text(sideWords(exercise, side), style: Look.small),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [for (final w in weeks) Expanded(child: _week(w, monday))],
        ),
      ],
    );
  }

  Widget _week(DateTime w, DateTime now) {
    final b = file.best(exercise, side, w);
    final name = w == now ? 'Now' : dateWords(w);
    final text = b == null ? '' : '${five(b.best)}°';
    return Semantics(
      label: b == null
          ? 'Week of ${dateWords(w)}, nothing'
          : 'Week of ${dateWords(w)}, up to ${five(b.best)} degrees, '
                'goal ${b.goal}',
      excludeSemantics: true,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Column(
          children: [
            Text(
              text,
              style: Look.small.copyWith(color: Look.ink, fontSize: 17),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 58,
              width: double.infinity,
              child: CustomPaint(
                painter: _ReachPainter(b, Room.of(exercise), exercise),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              name,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
              style: Look.small.copyWith(fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReachPainter extends CustomPainter {
  const _ReachPainter(this.best, this.room, this.exercise);
  final ({int best, int goal})? best;
  final Room room;
  final Exercise exercise;

  @override
  void paint(Canvas canvas, Size size) {
    // Like the limb: from hanging down to the side, so growth can be seen.
    final r = min(size.height / 1.75, size.width * .8);
    final pin = Offset(size.width / 2 - r * .45, size.height * .52);
    final b = best;
    if (b == null) {
      canvas.drawCircle(pin, 3, Paint()..color = Look.paperShade);
      return;
    }
    final fan = Fan(
      pin: pin,
      radius: r,
      sweep: b.best.toDouble(),
      room: room,
      blades: exercise == Exercise.leg ? 5 : 9,
    );
    canvas.drawPath(
      Path()
        ..moveTo(pin.dx, pin.dy)
        ..arcTo(
          Rect.fromCircle(center: pin, radius: r),
          (90 - b.goal) * pi / 180,
          b.goal * pi / 180,
          false,
        )
        ..close(),
      Paint()..color = Look.paperShade,
    );
    fan.paint(canvas);
  }

  @override
  bool shouldRepaint(_ReachPainter o) => o.best != best || o.room != room;
}

/// Every movement of one exercise in one session, in order.
class MoveFans extends StatelessWidget {
  const MoveFans(this.item, {this.hurt, super.key});

  final DoneItem item;

  /// The pain, if it was in this exercise.
  final Hurt? hurt;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 4,
    runSpacing: 8,
    children: [
      for (final (i, m) in item.moves.indexed)
        if (hurt?.move == i + 1)
          _one(m.peak, 'hurt', true, m.peak.toDouble())
        else
          _one(
            m.peak,
            m.counted ? '${five(m.peak)}°' : _short(m.kind),
            m.counted,
            null,
          ),
      // It was not finished, or not even begun.
      if (hurt case final h? when h.move == 0 || h.move > item.moves.length)
        _one(max(h.degrees, 12), 'hurt', true, h.degrees.toDouble()),
    ],
  );

  static String _short(MoveKind k) => switch (k) {
    MoveKind.full => '',
    MoveKind.short => 'low',
    MoveKind.fast => 'fast',
    MoveKind.leaning => 'leaning',
  };

  Widget _one(int peak, String words, bool strong, double? hurt) => SizedBox(
    width: 56,
    child: Column(
      children: [
        Opacity(
          opacity: strong ? 1 : .45,
          child: CustomPaint(
            size: const Size(52, 52),
            painter: _MovePainter(item.asked, peak, hurt),
          ),
        ),
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: Text(
            words,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: Look.small.copyWith(
              fontSize: 14,
              color: hurt == null ? Look.inkSoft : Look.red,
            ),
          ),
        ),
      ],
    ),
  );
}

class _MovePainter extends CustomPainter {
  const _MovePainter(this.asked, this.peak, this.hurt);
  final PlanItem asked;
  final int peak;
  final double? hurt;

  @override
  void paint(Canvas canvas, Size size) => Fan(
    pin: Offset(size.width * .3, size.height * .5),
    radius: size.height * .48,
    sweep: peak.toDouble(),
    room: Room.of(asked.exercise),
    blades: asked.exercise == Exercise.leg ? 4 : 7,
    hurtAt: hurt == null ? null : max(hurt!, 10),
  ).paint(canvas);

  @override
  bool shouldRepaint(_MovePainter o) => o.peak != peak || o.hurt != hurt;
}
