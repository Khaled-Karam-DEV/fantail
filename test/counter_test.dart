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
    test('somebody else who steps in cannot add a repetition', () {
      for (final visit in [700, 1700, 3000]) {
        final helper = Performer(Exercise.arm, Side.right, 120)..add(Clip.good);
        final c = Counter(Exercise.arm, Side.right, 120);
        for (var ms = 0; ms < 8000; ms += 66) {
          final here = ms > 2000 && ms < 2000 + visit;
          final b = here
              ? helper.at(ms - 2000 + 400)
              : pose(ms, Exercise.arm, Side.right, 6);
          final body = Body(ms, [
            for (final s in b.spots) Spot(s.x + (here ? .4 : 0), s.y, s.sure),
          ], wide: 1.6);
          expect(c.add(ms, body).finished, isNull, reason: '$visit ms, at $ms');
        }
      }
    });
  });

  group('what an audit found', () {
    /// Follows [keys] (seconds, degrees) in a straight line between them.
    List<Move> follow(
      Exercise e,
      int goal,
      List<(double, double)> keys, {
      int every = 66,
      void Function(Reading)? look,
      Body? Function(int ms, double degrees)? body,
    }) {
      final c = Counter(e, Side.right, goal);
      final got = <Move>[];
      for (var ms = 0; ms < keys.last.$1 * 1000; ms += every) {
        final i = keys.indexWhere((k) => k.$1 * 1000 > ms);
        final (t0, a) = keys[i - 1];
        final (t1, b) = keys[i];
        final d = a + (b - a) * (ms / 1000 - t0) / (t1 - t0);
        final r = c.add(
          ms,
          body == null ? pose(ms, e, Side.right, d) : body(ms, d),
        );
        look?.call(r);
        if (r.finished case final m?) got.add(m);
      }
      return got;
    }

    test('standing up from the chair is not a straight knee', () {
      for (final lean in [0.0, 20.0, 30.0]) {
        var told = false;
        final m = follow(
          Exercise.knee,
          75,
          [(0, 0), (1.5, 0), (2.6, 90), (4, 90), (5, 0), (8, 0)],
          look: (r) => told |= r.unseen is NotSitting,
          body: (ms, d) {
            // The thigh turns from lying to upright, the shin stays upright.
            final b = pose(ms, Exercise.knee, Side.right, 0, lean: lean);
            final knee = b[Joint.rightKnee], hip = b[Joint.rightHip];
            final long = knee.to(hip), a = d * pi / 180;
            final dx = knee.x - cos(a) * long * (knee.x - hip.x).sign - hip.x;
            final dy = knee.y - sin(a) * long - hip.y;
            return Body(ms, [
              for (final j in Joint.values)
                j == Joint.rightKnee || j == Joint.rightAnkle
                    ? b[j]
                    : Spot(b[j].x + dx, b[j].y + dy, .9),
            ]);
          },
        );
        expect(m, isEmpty, reason: 'leaning $lean');
        expect(told, isTrue);
      }
    });

    test('wrong readings do not turn a half movement into a full one', () {
      for (final every in [33, 66, 125]) {
        for (final wild in [1, 2]) {
          for (final blink in [false, true]) {
            for (var from = 1200; from < 3400; from += 70) {
              var seen = 0;
              final m = follow(
                Exercise.arm,
                120,
                [(0, 5), (1.2, 5), (2.2, 68), (3.4, 5), (5, 5)],
                every: every,
                body: (ms, d) {
                  if (blink && ms >= from - 300 && ms < from) return null;
                  final off = ms >= from && seen < wild;
                  if (off) seen++;
                  return pose(ms, Exercise.arm, Side.right, off ? 150 : d);
                },
              );
              expect(
                full(m),
                0,
                reason: '$wild wild at $from, every $every ms, blink $blink',
              );
            }
          }
        }
      }
    });

    test('waiting above rest does not make a flick slow', () {
      final m = follow(Exercise.arm, 120, [
        (0, 5),
        (1.2, 5),
        (1.5, 29),
        (3.5, 29),
        (3.8, 124),
        (4.05, 5),
        (6, 5),
      ], every: 33);
      expect(m.map((x) => x.kind), [MoveKind.fast]);
    });

    test('a limb that drifts around rest counts nothing, at any goal', () {
      for (final e in Exercise.values) {
        final low = e.rest - 6.0, high = e.rest + 4.0;
        final m = follow(e, e.goals.from, [
          (0, 0),
          (1, low),
          for (var i = 0; i < 6; i++) ...[
            (2.0 + i * 4, high),
            (4.0 + i * 4, low),
          ],
          (30, 0),
        ]);
        expect(full(m), 0, reason: e.name);
      }
    });

    test('a limb that waits just above rest is told to come back', () {
      for (final (e, wait) in [(Exercise.arm, 28.0), (Exercise.leg, 13.0)]) {
        final goal = e.goals.usual;
        var told = false;
        follow(e, goal, [
          (0, 0),
          (1, 0),
          (2, goal + 5),
          (3, wait),
          (6, wait),
          (7, wait),
        ], look: (r) => told |= r.notBack);
        expect(told, isTrue, reason: '${e.name}, after a movement');
        told = false;
        follow(e, goal, [
          (0, wait),
          (4, wait),
          (5, wait),
        ], look: (r) => told |= r.notBack);
        expect(told, isTrue, reason: '${e.name}, from the start');
      }
    });

    test('a slow phone says so, an empty room does not', () {
      for (final (every, slow) in [
        (16, false),
        (33, false),
        (125, false),
        (200, true),
        (250, true),
      ]) {
        final c = Counter(Exercise.arm, Side.right, 120);
        final empty = Counter(Exercise.arm, Side.right, 120);
        final said = <bool>[], room = <Unseen?>{};
        for (var ms = 0; ms < 6000; ms += every) {
          said.add(
            c.add(ms, pose(ms, Exercise.arm, Side.right, 5)).unseen is TooSlow,
          );
          if (!slow) room.add(empty.add(ms, null).unseen);
        }
        expect(said.contains(true), slow, reason: 'every $every ms');
        if (!slow) expect(room, everyElement(isA<Nobody>()));
      }
    });

    /// [n] smooth movements with camera noise, up to [reach] degrees.
    List<Move> smooth(
      Exercise e,
      int goal,
      double reach, {
      required double seconds,
      required int Function(Random) every,
      int n = 60,
      double shake = 0,
      double pause = 1,
      Body? Function(Body, Random)? spoil,
      void Function(Reading)? look,
    }) {
      final dice = Random(5);
      final c = Counter(e, Side.right, goal);
      final got = <Move>[];
      final one = seconds + pause;
      for (var ms = 0; ms < (n * one + 2) * 1000; ms += every(dice)) {
        final t = ms / 1000 - 1.5;
        final into = t < 0 || t > n * one ? 0.0 : min(t % one, seconds);
        final up = (1 - cos(2 * pi * into / seconds)) / 2;
        final trembling = shake * sin(ms / 1000 * 2 * pi * 5.3) * up;
        final Body b = pose(
          ms,
          e,
          Side.right,
          max(0, reach * up + 2 + trembling),
          tremble: (_) => (
            (dice.nextDouble() - .5) * .004,
            (dice.nextDouble() - .5) * .004,
          ),
        );
        final r = c.add(ms, spoil == null ? b : spoil(b, dice));
        look?.call(r);
        if (r.finished case final m?) got.add(m);
      }
      return got;
    }

    test('honest repetitions count on every phone, also with uneven '
        'pictures', () {
      for (final e in Exercise.values) {
        final goal = e.goals.usual;
        for (final (name, every) in <(String, int Function(Random))>[
          ('8 a second', (_) => 125),
          ('10', (_) => 100),
          ('15', (_) => 66),
          ('30', (_) => 33),
          ('60', (_) => 16),
          ('uneven 8', (d) => 70 + d.nextInt(111)),
          ('uneven 20', (d) => 20 + d.nextInt(61)),
        ]) {
          for (final (seconds, reach) in [
            (1.6, 1.05),
            (2.0, 1.03),
            (6.0, 1.0),
          ]) {
            final m = smooth(
              e,
              goal,
              goal * reach,
              seconds: seconds,
              every: every,
              n: 40,
            );
            expect(
              full(m),
              greaterThanOrEqualTo(39),
              reason:
                  '${e.name} in $seconds s to $reach, $name: '
                  '${m.map((x) => '${x.kind.name} ${x.peak}').toSet()}',
            );
          }
          final low = smooth(
            e,
            goal,
            goal * .8 - 2,
            seconds: 2,
            every: every,
            n: 40,
          );
          expect(full(low), 0, reason: '${e.name}, too low, $name');
        }
      }
    });

    test('trembling, slow and blinking movements count, without hints', () {
      for (final e in Exercise.values) {
        for (final (name, seconds, shake, blink) in [
          ('trembling', 3.0, 5.0, 0),
          ('slow', 10.0, 1.0, 0),
          ('slow and trembling', 10.0, 4.0, 0),
          ('blinking', 3.0, 0.0, 250),
        ]) {
          var hints = 0;
          final m = smooth(
            e,
            e.goals.usual,
            e.goals.usual * 1.06,
            seconds: seconds,
            shake: shake,
            every: (_) => 66,
            n: 15,
            spoil: (b, _) => b.ms % 1900 < blink ? null : b,
            look: (r) => hints += r.notBack ? 1 : 0,
          );
          expect(full(m), greaterThanOrEqualTo(14), reason: '${e.name}, $name');
          expect(hints, 0, reason: '${e.name}, $name');
        }
      }
    });

    test('one wrong picture does not end a repetition', () {
      for (final e in Exercise.values) {
        var n = 0;
        final m = smooth(
          e,
          e.goals.usual,
          e.goals.usual * 1.05,
          seconds: 3,
          every: (_) => 66,
          n: 20,
          spoil: (b, _) => ++n % 23 != 0
              ? b
              : Body(b.ms, [
                  for (final j in Joint.values)
                    n % 2 == 0 && j.name.endsWith('Knee')
                        ? Spot(b[j].x - .15, b[j].y + .1, .9)
                        : n % 2 == 1
                        ? Spot(b[j].x + .2, b[j].y, .9)
                        : b[j],
                ]),
        );
        expect(full(m), greaterThanOrEqualTo(19), reason: e.name);
      }
    });

    test('a helper who waits and then moves is not the patient', () {
      for (final away in [.15, .24, .4]) {
        for (final (wait, lost) in [
          (500, 0),
          (1500, 0),
          (1500, 66),
          (1500, 400),
        ]) {
          final c = Counter(Exercise.arm, Side.right, 120);
          final helper = Performer(Exercise.arm, Side.right, 120);
          var told = false, after = 0;
          for (var ms = 0; ms < 16000; ms += 66) {
            final here = ms > 2000 && ms < 7000;
            if (here && ms > 2000 + wait && helper.idle) helper.add(Clip.good);
            final b = here
                ? helper.at(ms)
                : pose(
                    ms,
                    Exercise.arm,
                    Side.right,
                    ms < 9000 ? 6 : 62 - 62 * cos((ms - 9000) / 1500 * pi),
                  );
            final gone = ms > 3300 && ms <= 3300 + lost;
            final r = c.add(
              ms,
              gone
                  ? null
                  : Body(ms, [
                      for (final s in b.spots)
                        Spot(s.x + (here ? away : 0), s.y, s.sure),
                    ], wide: 1.6),
            );
            told |= r.unseen is SomebodyElse;
            if (ms < 9000) expect(r.finished, isNull, reason: '$away, $ms');
            if (r.finished?.counted ?? false) after++;
          }
          expect(told, isTrue, reason: '$away');
          expect(after, greaterThanOrEqualTo(2), reason: 'the patient is back');
        }
      }
    });

    test('moving the chair or stepping aside is still the same person', () {
      final c = Counter(Exercise.arm, Side.right, 120);
      for (var ms = 0; ms < 6000; ms += 66) {
        final x = (ms / 1000 - 1).clamp(0, 2) * .15;
        final b = pose(ms, Exercise.arm, Side.right, 5);
        final r = c.add(
          ms,
          Body(ms, [
            for (final s in b.spots) Spot(s.x + x, s.y, .9),
          ], wide: 1.6),
        );
        if (ms > 700) expect(r.unseen, isNull, reason: '$ms');
      }
    });

    test('going to the phone and back is still the same person', () {
      final c = Counter(Exercise.arm, Side.right, 120);
      var got = 0;
      for (var ms = 0; ms < 14000; ms += 66) {
        // Two seconds there, one second close up, two seconds back and aside.
        final t = ms / 1000;
        final near = t < 1 || t > 6
            ? 0.0
            : t < 3
            ? (t - 1) / 2
            : t < 4
            ? 1.0
            : (6 - t) / 2;
        final aside = ((t - 4) / 2).clamp(0, 1) * .2;
        final up = t < 7 ? 6.0 : 62 - 62 * cos((t - 7) * 2 * pi / 2.2);
        final b = pose(ms, Exercise.arm, Side.right, up, zoom: 1 + near * .9);
        final r = c.add(
          ms,
          Body(ms, [
            for (final s in b.spots) Spot(s.x + aside, s.y, .9),
          ], wide: 1.6),
        );
        expect(r.unseen, isNot(isA<SomebodyElse>()), reason: '$ms');
        if (r.finished?.counted ?? false) got++;
      }
      expect(got, 3);
    });

    test('a late picture now and then loses nothing', () {
      for (final (name, every) in <(String, int Function(Random))>[
        ('one of 300 ms in 15', (d) => d.nextInt(15) == 0 ? 300 : 66),
        ('one of 700 ms in 60', (d) => d.nextInt(60) == 0 ? 700 : 66),
      ]) {
        var slow = false;
        final m = smooth(
          Exercise.arm,
          120,
          126,
          seconds: 3,
          every: every,
          n: 40,
          look: (r) => slow |= r.unseen is TooSlow,
        );
        expect(slow, isFalse, reason: name);
        expect(full(m), greaterThanOrEqualTo(37), reason: name);
      }
    });

    test('a burst of wrong pictures is judged by its length, not their '
        'number', () {
      for (final e in Exercise.values) {
        final goal = e.goals.usual, half = goal * .57, far = goal * 1.25;
        for (final every in [16, 33]) {
          for (final burst in [50, 100]) {
            for (var from = 1200; from < 3400; from += 70) {
              final m = follow(
                e,
                goal,
                [(0, 2), (1.2, 2), (2.2, half), (3.4, 2), (5, 2)],
                every: every,
                body: (ms, d) => pose(
                  ms,
                  e,
                  Side.right,
                  ms >= from && ms < from + burst ? far : d,
                ),
              );
              expect(
                full(m),
                0,
                reason: '${e.name}, $burst ms at $from, every $every',
              );
            }
          }
        }
      }
    });

    test('half rising from the chair does not count', () {
      for (final goal in [45, 50, 60]) {
        final m = follow(
          Exercise.knee,
          goal,
          [(0, 0), (1.5, 0), (2.5, 1), (3.5, 1), (4.5, 0), (7, 0)],
          body: (ms, d) {
            // The hips go up while the feet stay in front.
            final b = pose(ms, Exercise.knee, Side.right, 8 * d);
            final dy = -d * .15;
            return Body(ms, [
              for (final j in Joint.values)
                j.name.endsWith('Knee')
                    ? Spot(b[j].x, b[j].y + dy * .2, .9)
                    : j.name.endsWith('Ankle')
                    ? b[j]
                    : Spot(b[j].x, b[j].y + dy, .9),
            ]);
          },
        );
        expect(full(m), 0, reason: 'goal $goal');
      }
    });
  });
}
