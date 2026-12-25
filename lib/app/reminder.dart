import 'package:flutter/foundation.dart';

import '../data/models.dart';
import 'patient_desk.dart';
import 'store.dart';
import 'weeks.dart';

/// The phone's own notifications. They need no signal.
abstract interface class Bell {
  /// Asks the person. False: they said no, or this device can't.
  Future<bool> allow();

  /// Replaces everything that was planned before.
  Future<void> ring(List<DateTime> times, String title, String text);
}

/// Reminds on the days of the plan, at the time the patient chose.
class Reminder extends ChangeNotifier {
  Reminder(this._desk, this._store, this._bell) {
    _desk.addListener(_plan);
  }

  final PatientDesk _desk;
  final Store _store;
  final Bell? _bell;

  static const _key = 'reminder';

  /// Minutes after midnight, or null when it is off.
  int? minutes;
  bool refused = false;

  /// On the web there is nothing that could ring.
  bool get possible => _bell != null;

  /// Null: nobody knows what the phone still has from before.
  List<DateTime>? _planned;
  Future<void>? _planning;
  bool _again = false;
  bool _closed = false;

  Future<void> open() async {
    final kept = await _store.read(_key);
    if (kept is int) minutes = kept;
    await _plan();
  }

  Future<void> choose(int? at) async {
    if (at != null) {
      refused = !(await _bell?.allow() ?? false);
      if (refused) {
        notifyListeners();
        return;
      }
    }
    minutes = at;
    await _store.write(_key, at);
    notifyListeners();
    await _plan();
  }

  /// Again after each change: a new plan has other days, and today may be done.
  /// One planning after the other, and the last one with what is true then.
  Future<void> _plan() {
    _again = true;
    return _planning ??= () async {
      while (_again && !_closed) {
        _again = false;
        await _planOnce();
      }
    }().whenComplete(() => _planning = null);
  }

  Future<void> _planOnce() async {
    final bell = _bell;
    if (bell == null) return;
    final file = _desk.file;
    // An old plan must not ring for one that this version can't read.
    final plan = _desk.canStart ? file?.plan : null;
    final at = minutes;
    final times = plan == null || at == null
        ? const <DateTime>[]
        : reminders(
            plan,
            at,
            _desk.clock(),
            doneToday: file!.on(dayOf(_desk.clock())).isNotEmpty,
          );
    if (listEquals(times, _planned)) return;
    _planned = times;
    try {
      await bell.ring(
        times,
        'Time for your exercises',
        '${plan?.items.length ?? 0} from ${_desk.me.physioFirst}. '
            'You need about five minutes',
      );
    } on Object {
      // Not planned, so the next change tries again.
      _planned = null;
    }
  }

  @override
  void dispose() {
    _closed = true;
    _desk.removeListener(_plan);
    super.dispose();
  }
}
