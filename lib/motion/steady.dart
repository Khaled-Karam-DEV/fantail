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

  /// False while the newest reading was not believed.
  bool fresh = false;

  double add(int ms, double raw) {
    fresh = false;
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
    fresh = true;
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
