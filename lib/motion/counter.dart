import 'dart:math';

import 'body.dart';
import 'exercises.dart';
import 'steady.dart';

/// What one finished movement was. Only [full] is a repetition.
enum MoveKind { full, short, fast, leaning }

class Move {
  const Move(this.peak, this.ms, this.kind);

  /// The furthest point, in whole degrees.
  final int peak;
  final int ms;
  final MoveKind kind;

  bool get counted => kind == MoveKind.full;
}

/// Why nothing can be counted right now.
sealed class Unseen {
  const Unseen();
}

class Nobody extends Unseen {
  const Nobody();
}

class MissingPart extends Unseen {
  const MissingPart(this.part);
  final Part part;
}

class WrongWay extends Unseen {
  const WrongWay(this.wanted);
  final Pose wanted;
}

/// What the counter knows after one picture.
class Reading {
  const Reading({
    this.unseen,
    this.opened = 0,
    this.reached = false,
    this.finished,
    this.notBack = false,
  });

  final Unseen? unseen;

  /// Degrees away from rest, steadied.
  final double opened;

  /// The goal was reached in the movement that is still going on.
  final bool reached;

  /// The movement that ended with this picture.
  final Move? finished;

  /// Went up again without coming back to rest first.
  final bool notBack;
}

/// Turns bodies into counted repetitions. A repetition is rest, goal, rest.
/// It works in time and not in pictures, so a slow phone counts the same.
class Counter {
  Counter(this.exercise, this.side, this.goal);

  final Exercise exercise;
  final Side side;
  final int goal;

  static const sureEnough = .22;
  static const _lostAfter = 400;
  static const _foundAfter = 500;
  static const _gap = 1000;
  static const _restFor = 120;
  static const fastest = 1000;

  late final _angle = Steady(exercise.goals.to * 6);
  final _lean = Steady(400);
  final _sure = <Joint, double>{};

  Body? _before;
  int? _badSince;
  int? _goodSince;
  Unseen? _unseen = const Nobody();

  bool _ready = false; // was at rest since the body was found
  int? _began; // a movement is going on
  int _lastRest = 0;
  int? _restSince;
  double _peak = 0;
  double _mostLean = 0;
  double _low = 0;
  bool _fell = false;

  bool get _reached =>
      _began != null && _peak.round() >= exercise.countsFrom(goal);

  /// [body] is null when the model found nobody.
  Reading add(int ms, Body? body) {
    final before = _before;
    if (before != null && ms <= before.ms) return Reading(unseen: _unseen);
    if (before != null && ms - before.ms > _gap) _forget();
    final problem = _look(ms, body, before);
    if (body != null) _before = body;

    if (problem != null) {
      _goodSince = null;
      _badSince ??= ms;
      if (ms - _badSince! >= _lostAfter || _unseen != null) {
        _unseen = problem;
        _cancel();
        return Reading(unseen: problem);
      }
      // A blink. Keep the last picture and wait.
      return Reading(opened: _last, reached: _reached);
    }
    _badSince = null;
    _goodSince ??= ms;
    if (_unseen != null) {
      if (ms - _goodSince! < _foundAfter) return Reading(unseen: _unseen);
      _unseen = null;
    }
    return _follow(ms, body!);
  }

  double _last = 0;

  Reading _follow(int ms, Body body) {
    final at = _last = _angle.add(ms, exercise.opened(body, side));
    final lean = _lean.add(ms, exercise.lean(body, side));

    if (at < exercise.rest) {
      _restSince ??= ms;
      if (_began == null) {
        _ready = true;
        _lastRest = ms;
        return Reading(opened: at);
      }
      if (ms - _restSince! < _restFor) {
        return Reading(opened: at, reached: _reached);
      }
      final move = _judge(_restSince! - _began!);
      _began = null;
      _lastRest = ms;
      return Reading(opened: at, finished: move);
    }

    _restSince = null;
    if (!_ready) return Reading(opened: at);
    if (_began == null) {
      _began = _lastRest;
      _peak = _mostLean = 0;
      _fell = false;
      _low = at;
    }
    _peak = max(_peak, at);
    _mostLean = max(_mostLean, lean);

    // Down past the middle and up again, without reaching rest.
    final middle = (exercise.rest + goal) / 2;
    if (_reached && at < middle) {
      _low = _fell ? min(_low, at) : at;
      _fell = true;
    }
    final again = _fell && at > _low + (goal - exercise.rest) * .3;
    return Reading(opened: at, reached: _reached, notBack: again);
  }

  /// Null for a twitch that nobody would call a movement.
  Move? _judge(int ms) {
    final peak = _peak.round();
    if (peak < exercise.rest + (goal - exercise.rest) * .25) return null;
    final kind = _mostLean > exercise.maxLean
        ? MoveKind.leaning
        : peak < exercise.countsFrom(goal)
        ? MoveKind.short
        : ms < fastest
        ? MoveKind.fast
        : MoveKind.full;
    return Move(peak, ms, kind);
  }

  Unseen? _look(int ms, Body? body, Body? before) {
    if (body == null) return const Nobody();
    final dt = before == null ? 1000 : ms - before.ms;
    for (final j in Joint.values) {
      final s = body[j];
      final inside = s.x >= 0 && s.x <= body.wide && s.y >= 0 && s.y <= 1;
      final now = inside ? s.sure : 0.0;
      final old = _sure[j] ?? now;
      _sure[j] = old + (now - old) * min(1, dt / 250);
    }
    Part? missing;
    var seen = 0;
    final needs = exercise.needs(side);
    for (final MapEntry(key: part, value: joints) in needs.entries) {
      if (joints.every((j) => _sure[j]! >= sureEnough)) {
        seen++;
      } else {
        missing = part; // the lowest one: feet are told before knees
      }
    }
    if (seen <= needs.length ~/ 3) return const Nobody();
    if (missing != null) return MissingPart(missing);

    final trunk = body.shoulders.to(body.hips);
    // Somebody else walked in, or the model jumped to another person.
    if (before != null &&
        dt < 300 &&
        before.hips.to(body.hips) > max(.08, trunk)) {
      return const Nobody();
    }
    final wide =
        (body[Joint.leftShoulder].x - body[Joint.rightShoulder].x).abs() /
        max(.01, trunk);
    final wrong = exercise.view == Pose.front ? wide < .3 : wide > .6;
    return wrong ? WrongWay(exercise.view) : null;
  }

  void _cancel() {
    _began = null;
    _restSince = null;
    _ready = false;
    _last = 0;
    _angle.reset();
    _lean.reset();
  }

  void _forget() {
    _cancel();
    _sure.clear();
    _before = null;
    _badSince = _goodSince = null;
    _unseen = const Nobody();
  }
}
