import 'dart:math';

import 'package:fantail/motion/body.dart';
import 'package:fantail/motion/clips.dart';
import 'package:fantail/motion/counter.dart';
import 'package:fantail/motion/exercises.dart';
import 'package:flutter_test/flutter_test.dart';

/// Plays [clips] at [fps] and returns every finished movement.
List<Move> play(
  Exercise e,
  List<Clip> clips, {
  int fps = 15,
  Side side = Side.right,
  int? goal,
  int seed = 7,
  Body? Function(Body)? change,
}) {
  final g = goal ?? e.goals.usual;
  final person = Performer(e, side, g, seed: seed);
  [Clip.rest, ...clips, Clip.rest].forEach(person.add);
  final total = [
    Clip.rest,
    ...clips,
    Clip.rest,
  ].fold(0.0, (s, c) => s + c.seconds);
  final counter = Counter(e, side, g);
  final moves = <Move>[];
  for (var ms = 0; ms < (total + 1) * 1000; ms += 1000 ~/ fps) {
    final b = person.at(ms);
    final m = counter.add(ms, change == null ? b : change(b)).finished;
    if (m != null) moves.add(m);
  }
  return moves;
}

int full(List<Move> m) => m.where((x) => x.counted).length;
List<Clip> times(int n, Clip c) => List.filled(n, c);

void main() {
  for (final e in Exercise.values) {
    for (final side in Side.values) {
      group('${e.name}, ${side.name}', () {
        test('ten good movements are ten repetitions', () {
          final m = play(e, times(10, Clip.good), side: side);
          expect(full(m), 10);
          expect(m, hasLength(10));
        });
        test('half movements are seen and never counted', () {
          final m = play(e, times(6, Clip.half), side: side);
          expect(full(m), 0);
          expect(m.map((x) => x.kind), everyElement(MoveKind.short));
          expect(m, hasLength(6));
        });
        test('too fast is not counted', () {
          final m = play(e, times(5, Clip.fast), side: side, fps: 30);
          expect(full(m), 0);
          expect(m, isNotEmpty);
        });
        test('slow counts once each', () {
          expect(full(play(e, times(3, Clip.slow), side: side)), 3);
        });
        test('shaking counts once each', () {
          for (var seed = 0; seed < 8; seed++) {
            final m = play(e, times(5, Clip.shaky), side: side, seed: seed);
            expect(full(m), 5, reason: 'seed $seed');
          }
        });
        test('a mix is told apart, in order', () {
          final m = play(e, [
            Clip.good,
            Clip.half,
            Clip.good,
            Clip.slow,
            Clip.half,
          ], side: side);
          expect(m.map((x) => x.kind.name), [
            'full',
            'short',
            'full',
            'full',
            'short',
          ]);
        });
        test('the peak is within 4 degrees of the truth', () {
          final goal = e.goals.usual;
          for (final m in play(e, times(5, Clip.good), side: side)) {
            expect(
              (m.peak - goal * 1.05).abs(),
              lessThan(4),
              reason: '${m.peak}',
            );
          }
        });
        test('every speed of phone counts the same', () {
          for (final fps in [8, 12, 24, 30, 60]) {
            expect(
              full(play(e, times(4, Clip.good), side: side, fps: fps)),
              4,
              reason: '$fps fps',
            );
          }
        });
      });
    }

    test(
      '${e.name}: walking away in the middle cancels, and it goes on after',
      () {
        final m = play(e, [Clip.good, Clip.away, Clip.good]);
        expect(full(m), 2);
      },
    );
    test('${e.name}: one wild reading does not make a repetition', () {
      final dice = Random(3);
      final m = play(
        e,
        times(8, Clip.rest),
        change: (b) {
          if (dice.nextInt(12) != 0) return b;
          return pose(b.ms, e, Side.right, e.goals.to.toDouble());
        },
      );
      expect(m, isEmpty);
    });
  }

  test('leaning over is not a repetition', () {
    for (final e in [Exercise.arm, Exercise.leg]) {
      final m = play(e, times(3, Clip.leaning));
      expect(full(m), 0, reason: e.name);
      expect(m.map((x) => x.kind), contains(MoveKind.leaning));
    }
  });

  test('lifting the other limb counts nothing', () {
    for (final e in Exercise.values) {
      final other = Performer(e, Side.left, e.goals.usual)
        ..add(Clip.good)
        ..add(Clip.good);
      final c = Counter(e, Side.right, e.goals.usual);
      for (var ms = 0; ms < 8000; ms += 50) {
        expect(c.add(ms, other.at(ms)).finished, isNull);
      }
    }
  });

  test('up, halfway down and up again is one repetition, and it says so', () {
    final c = Counter(Exercise.arm, Side.right, 120);
    final moves = <Move>[];
    var told = false;
    const keys = [0.0, 0, 124, 60, 124, 60, 124, 0, 0];
    for (var ms = 0; ms < 8000; ms += 50) {
      final i = ms ~/ 1000;
      final d = i + 1 >= keys.length
          ? 0.0
          : keys[i] + (keys[i + 1] - keys[i]) * (ms % 1000) / 1000;
      final r = c.add(ms, pose(ms, Exercise.arm, Side.right, d));
      told |= r.notBack;
      if (r.finished case final m?) moves.add(m);
    }
    expect(full(moves), 1);
    expect(moves, hasLength(1));
    expect(told, isTrue);
  });

  group('when the body is not seen', () {
    Reading after(
      Body? Function(int ms) at, {
      int ms = 2000,
      Exercise e = Exercise.arm,
    }) {
      final c = Counter(e, Side.right, e.goals.usual);
      var r = const Reading();
      for (var t = 0; t <= ms; t += 66) {
        r = c.add(t, at(t));
      }
      return r;
    }

    Body hide(Body b, List<Joint> joints) => Body(b.ms, [
      for (final j in Joint.values)
        joints.contains(j) ? Spot(b[j].x, b[j].y, .05) : b[j],
    ]);
    Body stand(int ms) => pose(ms, Exercise.arm, Side.right, 5);

    test('nobody', () => expect(after((_) => null).unseen, isA<Nobody>()));
    test('whole body', () => expect(after(stand).unseen, isNull));
    for (final (joints, part) in [
      ([Joint.leftAnkle, Joint.rightAnkle], Part.feet),
      ([Joint.rightAnkle], Part.feet),
      ([Joint.leftKnee], Part.knees),
      ([Joint.nose], Part.head),
      ([Joint.leftElbow], Part.arms),
    ]) {
      test('missing ${part.name} ($joints)', () {
        final u = after((t) => hide(stand(t), joints)).unseen;
        expect((u! as MissingPart).part, part);
      });
    }
    test(
      'feet outside the picture count as not seen, however sure the model is',
      () {
        final u = after(
          (t) => pose(t, Exercise.arm, Side.right, 5, zoom: 1.5),
        ).unseen;
        expect(u, isA<MissingPart>());
      },
    );
    test('turned the wrong way', () {
      expect(
        after((t) => pose(t, Exercise.knee, Side.right, 5)).unseen,
        isA<WrongWay>(),
      );
      expect(after(stand, e: Exercise.knee).unseen, isA<WrongWay>());
    });
    test('nothing is counted while a foot is hidden', () {
      final m = play(
        Exercise.arm,
        times(4, Clip.good),
        change: (b) => hide(b, [Joint.leftAnkle]),
      );
      expect(m, isEmpty);
    });
    test('a blink of a quarter second loses nothing', () {
      final m = play(
        Exercise.arm,
        times(4, Clip.good),
        change: (b) => b.ms % 1700 < 250 ? hide(b, [Joint.leftAnkle]) : b,
      );
      expect(full(m), 4);
    });
    test('a frozen phone cancels the movement it froze in', () {
      final c = Counter(Exercise.arm, Side.right, 120);
      final p = Performer(Exercise.arm, Side.right, 120)
        ..add(Clip.rest)
        ..add(Clip.good);
      final got = <Move>[];
      for (var ms = 0; ms < 7000; ms += 50) {
        if (ms > 2000 && ms < 3400) continue;
        final m = c.add(ms, p.at(ms)).finished;
        if (m != null) got.add(m);
      }
      expect(got, isEmpty);
    });
    test('a second person walking through does not count', () {
      final m = play(
        Exercise.arm,
        times(4, Clip.rest),
        change: (b) {
          if (b.ms % 1000 < 300) return b;
          final o = pose(b.ms, Exercise.arm, Side.right, 130);
          return Body(b.ms, [
            for (final s in o.spots) Spot(s.x + .4, s.y, s.sure),
          ], wide: 1.6);
        },
      );
      expect(full(m), 0);
    });
  });
}
