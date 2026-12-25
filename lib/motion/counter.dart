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

/// The exercise is done on a chair, and the person stands.
class NotSitting extends Unseen {
  const NotSitting();
}

/// The body is suddenly somewhere else: another person is in the picture.
class SomebodyElse extends Unseen {
  const SomebodyElse();
}

/// The phone looks too rarely to be sure of anything.
class TooSlow extends Unseen {
  const TooSlow();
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

  /// The limb has to come all the way back before anything counts: it went up
  /// again too early, or it waits just above rest.
  final bool notBack;
}

/// Turns bodies into counted repetitions. A repetition is rest, goal, rest.
/// It works in time and not in pictures, so phones of 8 to 60 pictures a second
/// count the same. Slower than that it says [TooSlow] instead of guessing.
class Counter {
  Counter(this.exercise, this.side, this.goal);

  final Exercise exercise;
  final Side side;
  final int goal;

  static const sureEnough = .22;
  static const _lostAfter = 400;
  static const _foundAfter = 500;
  static const _settledAfter = 3000;
  static const _gap = 1000;
  static const _restFor = 120;
  static const _waitsFor = 1500;

  /// A counted movement keeps the limb away from rest for at least this long.
  static const fastest = 850;

  late final _angle = Steady(exercise.goals.to * 6);
  // Reaching the goal in 0.65 seconds is this fast in the middle.
  late final _proof = Proof(goal * 2.4);
  final _lean = Steady(400);
  final _pace = Pace();
  final _sure = <Joint, double>{};

  Body? _home; // where the person was last
  int _homeSeen = 0; // when any body was last seen well enough to place it
  Body? _other; // a body in another place, not believed yet
  Body? _stranger; // still in that other place, and since when
  int? _badSince;
  int? _goodSince;
  Unseen? _unseen = const Nobody();

  bool _ready = false; // was at rest since the body was found
  int? _readySince; // seen since then, but not at rest yet
  int? _began; // a movement is going on
  int _lastRest = 0;
  int? _restSince;
  double _last = 0;
  int _lastMs = 0;
  double _peak = 0;
  double _top = 0; // also when only one reading said it
  double _mostLean = 0;
  double? _low; // the lowest point after the goal was reached
  (int, double) _still = (0, 0);

  bool get _reached =>
      _began != null && _peak.round() >= exercise.countsFrom(goal);

  /// [body] is null when the model found nobody.
  Reading add(int ms, Body? body) {
    if (ms <= _pace.last) return Reading(unseen: _unseen);
    if (ms - _pace.last > _gap) _forget();
    _pace.add(ms);
    if (_pace.slow) return _stop(ms, const TooSlow());

    final problem = _look(ms, body);
    if (problem != null) {
      _goodSince = null;
      _badSince ??= ms;
      if (ms - _badSince! >= _lostAfter ||
          _unseen != null ||
          problem is SomebodyElse) {
        return _stop(ms, problem);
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

  Reading _stop(int ms, Unseen why) {
    _unseen = why;
    _cancel();
    return Reading(unseen: why);
  }

  double _wayTo(double share) =>
      exercise.rest + (exercise.countsFrom(goal) - exercise.rest) * share;

  Reading _follow(int ms, Body body) {
    final raw = exercise.opened(body, side);
    final before = _last, beforeMs = _lastMs;
    final at = _last = _angle.add(ms, raw);
    _lastMs = ms;
    final proved = _proof.add(ms, raw);
    final lean = _lean.add(ms, exercise.lean(body, side));
    if ((at - _still.$2).abs() > max(2, goal * .06)) _still = (ms, at);
    final waits = ms - _still.$1 > _waitsFor;

    if (at < exercise.rest) {
      _restSince ??= ms;
      _readySince = null;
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
    if (!_ready) {
      _readySince ??= ms;
      return Reading(opened: at, notBack: ms - _readySince! > _waitsFor);
    }
    if (_began == null) {
      _began = _lastRest;
      _peak = _top = _mostLean = 0;
      _low = null;
    } else if (_peak < _wayTo(.25) &&
        (at - before) * 1000 < (10 + goal * .4) * (ms - beforeMs)) {
      // Only waiting near rest. The movement starts when the limb really goes.
      _began = beforeMs;
    }
    _peak = max(_peak, proved ?? 0);
    _top = max(_top, raw);
    _mostLean = max(_mostLean, lean);

    // Came down past the middle, and then stays there or goes up again.
    final middle = _wayTo(.5);
    if (_reached && at < middle) _low = min(_low ?? at, at);
    final again = _low != null && at > _low! + max(10, (goal - _low!) * .3);
    return Reading(
      opened: at,
      reached: _reached,
      notBack: again || (waits && at < middle && _peak > middle),
    );
  }

  /// Null for a twitch that nobody would call a movement.
  Move? _judge(int ms) {
    final peak = _peak.round();
    if (max(_peak, _top) < _wayTo(.25)) return null;
    final far = peak >= exercise.countsFrom(goal);
    // Swung so fast that the readings do not follow each other.
    final swung = !far && _top >= exercise.countsFrom(goal) && ms < 1500;
    final kind = _mostLean > exercise.maxLean
        ? MoveKind.leaning
        : swung || far && ms < fastest
        ? MoveKind.fast
        : far
        ? MoveKind.full
        : MoveKind.short;
    return Move(peak, ms, kind);
  }

  /// What stands in the way of counting.
  Unseen? _look(int ms, Body? body) {
    // Nobody at all for a while: whoever comes next is welcome, wherever they
    // stand. A lost picture or two must not let a helper in.
    if (ms - _homeSeen > _gap) _home = _other = _stranger = null;
    if (body == null) return const Nobody();
    for (final j in Joint.values) {
      final s = body[j];
      final inside = s.x >= 0 && s.x <= body.wide && s.y >= 0 && s.y <= 1;
      final now = inside ? s.sure : 0.0;
      final old = _sure[j] ?? now;
      _sure[j] = old + (now - old) * min(1, _pace.step / 250);
    }
    // The place is followed also while a foot is hidden or the person stands
    // up, so that somebody who moves is not taken for somebody else.
    final placed = [
      Joint.leftHip,
      Joint.rightHip,
      Joint.leftShoulder,
      Joint.rightShoulder,
    ].every((j) => _sure[j]! >= sureEnough);
    if (placed) {
      _homeSeen = ms;
      if (_elsewhere(ms, body) case final problem?) return problem;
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
    final wide =
        (body[Joint.leftShoulder].x - body[Joint.rightShoulder].x).abs() /
        max(.01, trunk);
    final wrong = exercise.view == Pose.front ? wide < .3 : wide > .6;
    if (wrong) return WrongWay(exercise.view);
    return exercise.sits(body, side) ? null : const NotSitting();
  }

  /// People do not jump from one place to another between two pictures. One
  /// such picture is a mistake. Two are another person, and nothing counts
  /// until the first one is back, or the new one has stood still for long.
  Unseen? _elsewhere(int ms, Body body) {
    bool near(Body o) =>
        o.hips.to(body.hips) <= max(.05, o.shoulders.to(o.hips) * .5);
    final home = _home;
    if (home == null || near(home)) {
      _home = body;
      _other = _stranger = null;
      return null;
    }
    final other = _other;
    _other = body;
    if (other == null || !near(other)) {
      _stranger = null;
      return _unseen ?? const Nobody();
    }
    final stands = _stranger ??= other;
    if (!near(stands) || exercise.opened(body, side) > exercise.rest) {
      _stranger = body;
    } else if (ms - stands.ms > _settledAfter) {
      _home = body;
      _other = _stranger = null;
      return null;
    }
    return const SomebodyElse();
  }

  void _cancel() {
    _began = null;
    _restSince = null;
    _ready = false;
    _readySince = null;
    _last = 0;
    _angle.reset();
    _proof.reset();
    _lean.reset();
  }

  void _forget() {
    _cancel();
    _sure.clear();
    _home = _other = _stranger = null;
    _badSince = _goodSince = null;
    _unseen = const Nobody();
  }
}
