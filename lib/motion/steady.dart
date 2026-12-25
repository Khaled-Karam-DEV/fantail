import 'dart:math';

/// Takes the trembling out of a measured angle without making it late: strong
/// when the limb is still, light when it moves (the "one euro" filter), after
/// a middle-of-three that drops single wild readings.
class Steady {
  Steady(this.fastest);

  /// No limb turns faster than this, in degrees a second. A reading that says
  /// so is wrong, unless it keeps saying so.
  final double fastest;

  static const _believeAfter = 250; // ms
  static const _still = 1.6; // Hz
  static const _follow = .04; // Hz for each degree a second
  static const _speedCut = 2.0; // Hz

  final _last = <double>[];
  double? _value;
  double _speed = 0;
  int _ms = 0;

  double add(int ms, double raw) {
    final now = _value;
    if (now != null && ms - _ms < _believeAfter) {
      // The very first reading may be the wrong one, so the second is not
      // measured against it.
      if (_last.length > 1 && (raw - now).abs() > fastest * (ms - _ms) / 1000) {
        return now;
      }
    } else if (now != null) {
      reset();
    }
    _last.add(raw);
    if (_last.length > 3) _last.removeAt(0);
    final x = ([..._last]..sort())[(_last.length - 1) ~/ 2];
    final before = _value;
    if (before == null || _last.length < 3) {
      _ms = ms;
      return _value = x;
    }
    final dt = max(1, ms - _ms) / 1000;
    _ms = ms;
    _speed += _part(_speedCut, dt) * ((x - before) / dt - _speed);
    return _value =
        before + _part(_still + _follow * _speed.abs(), dt) * (x - before);
  }

  void reset() {
    _last.clear();
    _value = null;
    _speed = 0;
  }

  static double _part(double hz, double dt) => 1 / (1 + 1 / (2 * pi * hz * dt));
}

/// Which height was really reached. A reading proves nothing alone: the one
/// before it must agree, and both must follow from the readings before them at
/// a speed that a counted movement can have. After a gap or a jump, three
/// readings over [_long] must agree first. So a short burst of wrong pictures
/// changes nothing, on a fast phone too.
class Proof {
  Proof(this.fastest);

  /// Degrees a second.
  final double fastest;

  static const _noise = 8;
  static const _gap = 200; // ms
  static const _long = 130; // ms

  (int, double)? _last; // believed
  final _maybe = <(int, double)>[];

  bool _follows((int, double) a, (int, double) b) =>
      (b.$2 - a.$2).abs() <= fastest * (b.$1 - a.$1) / 1000 + _noise;

  /// The height that this reading proves, if any.
  double? add(int ms, double raw) {
    final now = (ms, raw);
    final last = _last;
    if (_maybe.isEmpty && last != null && ms - last.$1 <= _gap) {
      if (_follows(last, now)) return _believe(last, now);
    }
    if (_maybe.isNotEmpty) {
      if (_follows(_maybe.last, now) && ms - _maybe.last.$1 <= _gap) {
        _maybe.add(now);
        if (_maybe.length < 3 || ms - _maybe.first.$1 < _long) return null;
        // They were right, so what they reached on the way counts too.
        var best = 0.0;
        for (var i = 1; i < _maybe.length; i++) {
          best = max(best, _believe(_maybe[i - 1], _maybe[i]));
        }
        _maybe.clear();
        return best;
      }
      // The odd ones were wrong if this one goes on where it was before them.
      if (last != null && ms - last.$1 <= _gap * 2 && _follows(last, now)) {
        _maybe.clear();
        return _believe(last, now);
      }
    }
    _maybe
      ..clear()
      ..add(now);
    return null;
  }

  double _believe((int, double) a, (int, double) b) {
    _last = b;
    return min(a.$2, b.$2);
  }

  void reset() {
    _last = null;
    _maybe.clear();
  }
}

/// How often pictures come, over the last two seconds. Slow means the usual
/// picture and the average are both late, so a few late ones change nothing.
class Pace {
  int last = -1;

  /// Since the picture before, in milliseconds.
  int step = 1000;
  bool slow = false;

  static const _slow = 150;
  static const _fine = 130;
  static const _span = 2000;

  final _steps = <int>[];
  int _sum = 0;
  int? _since;

  void add(int ms) {
    step = last < 0 ? 1000 : ms - last;
    if (last >= 0 && step < 1000) {
      _steps.add(step);
      _sum += step;
      while (_sum - _steps.first >= _span) {
        _sum -= _steps.removeAt(0);
      }
      if (_sum >= _span) {
        final middle = ([..._steps]..sort())[_steps.length ~/ 2];
        if (min(middle, _sum / _steps.length) > (slow ? _fine : _slow)) {
          _since ??= ms;
          slow = ms - _since! >= 1000;
        } else {
          _since = null;
          slow = false;
        }
      }
    }
    last = ms;
  }
}
