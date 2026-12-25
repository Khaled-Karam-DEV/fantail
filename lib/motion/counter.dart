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
  static const _gap = 1000;
  static const _restFor = 120;

  /// How long the limb must be held at a height before it is believed: longer
  /// than two wrong readings in a row.
  static const _holdFor = 130;
  static const _holdReadings = 3;
  static const _slowest = 135; // ms from picture to picture
  static const _hint = 1500;
  static const fastest = 1000;

  late final _angle = Steady(exercise.goals.to * 6);
  final _lean = Steady(400);
  final _sure = <Joint, double>{};

  Body? _before;
  int? _badSince;
  int? _goodSince;
  Unseen? _unseen = const Nobody();

  bool _ready = false; // was at rest since the body was found
  int? _readySince; // seen since then, but not at rest yet
  int? _began; // a movement is going on
  int _lastRest = 0;
  final _recent = <(int, double)>[];
  double _pace = 66;
  int? _restSince;
  double _peak = 0;
  double _top = 0; // also when it was not held
  double _mostLean = 0;
  double _low = 0;
  int? _fellAt;

  bool get _reached =>
      _began != null && _peak.round() >= exercise.countsFrom(goal);

  /// [body] is null when the model found nobody.
  Reading add(int ms, Body? body) {
    final before = _before;
    if (before != null && ms <= before.ms) return Reading(unseen: _unseen);
    if (before != null && ms - before.ms > _gap) _forget();
    if (before != null) {
      _pace += (min(ms - before.ms, 300) - _pace) * .1;
    }
    final (problem, :atOnce) = _look(ms, body, before);
    if (body != null) _before = body;

    if (problem != null) {
      _goodSince = null;
      _badSince ??= ms;
      if (ms - _badSince! >= _lostAfter || atOnce || _unseen != null) {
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

  double _wayTo(double share) =>
      exercise.rest + (exercise.countsFrom(goal) - exercise.rest) * share;

  Reading _follow(int ms, Body body) {
    final before = _last;
    final raw = exercise.opened(body, side);
    final at = _last = _angle.add(ms, raw);
    final lean = _lean.add(ms, exercise.lean(body, side));
    final held = _angle.fresh ? _hold(ms, raw) : 0.0;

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
      return Reading(opened: at, notBack: ms - _readySince! > _hint);
    }
    if (_began == null) {
      _began = _lastRest;
      _peak = _top = _mostLean = 0;
      _fellAt = null;
    } else if (_peak < _wayTo(.25) &&
        (at - before) * 1000 < (10 + goal * .4) * (ms - _beforeMs)) {
      // Only waiting near rest. The movement starts when the limb really goes.
      _began = _beforeMs;
    }
    _beforeMs = ms;
    _peak = max(_peak, held);
    _top = max(_top, raw);
    _mostLean = max(_mostLean, lean);

    // Came down past the middle, and then waits there, or goes up again.
    var notBack = false;
    if (at < _wayTo(.5) && _peak > _wayTo(.5)) {
      _low = _fellAt == null ? at : min(_low, at);
      _fellAt ??= ms;
      notBack = ms - _fellAt! > _hint;
    } else if (_reached && _fellAt != null) {
      notBack = at > _low + max(10, (goal - _low) * .3);
    }
    return Reading(opened: at, reached: _reached, notBack: notBack);
  }

  int _beforeMs = 0;

  /// The height that the last few readings agree on, or 0 when there are not
  /// enough of them yet.
  double _hold(int ms, double at) {
    if (_recent.isNotEmpty && ms - _recent.last.$1 > 200) _recent.clear();
    _recent.add((ms, at));
    while (_recent.length > _holdReadings && ms - _recent[1].$1 >= _holdFor) {
      _recent.removeAt(0);
    }
    if (_recent.length < _holdReadings || ms - _recent.first.$1 < _holdFor) {
      return 0;
    }
    return _recent.map((r) => r.$2).reduce(min);
  }

  /// Null for a twitch that nobody would call a movement.
  Move? _judge(int ms) {
    final peak = _peak.round();
    if (max(_peak, _top) < _wayTo(.25)) return null;
    final kind = _mostLean > exercise.maxLean
        ? MoveKind.leaning
        : ms < fastest && _top >= exercise.countsFrom(goal)
        ? MoveKind.fast
        : peak < exercise.countsFrom(goal)
        ? MoveKind.short
        : MoveKind.full;
    return Move(peak, ms, kind);
  }

  /// What stands in the way of counting. Some things end a movement [atOnce],
  /// the others may be a blink.
  (Unseen?, {bool atOnce}) _look(int ms, Body? body, Body? before) {
    if (_pace > _slowest) return (const TooSlow(), atOnce: true);
    if (body == null) return (const Nobody(), atOnce: false);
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
    if (seen <= needs.length ~/ 3) return (const Nobody(), atOnce: false);
    if (missing != null) return (MissingPart(missing), atOnce: false);

    final trunk = body.shoulders.to(body.hips);
    // Somebody else walked in, or the model jumped to another person.
    if (before != null &&
        dt < _gap &&
        before.hips.to(body.hips) > max(.08, trunk)) {
      return (const Nobody(), atOnce: true);
    }
    final wide =
        (body[Joint.leftShoulder].x - body[Joint.rightShoulder].x).abs() /
        max(.01, trunk);
    final wrong = exercise.view == Pose.front ? wide < .3 : wide > .6;
    if (wrong) return (WrongWay(exercise.view), atOnce: false);
    if (!exercise.sits(body, side)) return (const NotSitting(), atOnce: true);
    return (null, atOnce: false);
  }

  void _cancel() {
    _began = null;
    _restSince = null;
    _ready = false;
    _readySince = null;
    _recent.clear();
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
