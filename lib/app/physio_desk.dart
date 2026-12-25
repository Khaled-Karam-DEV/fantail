import 'package:flutter/foundation.dart';

import '../data/clinic.dart';
import '../data/models.dart';
import 'weeks.dart';

/// The physio's patients. Needs a connection: a plan or a code that has not
/// arrived would be a promise nobody keeps.
class PhysioDesk extends ChangeNotifier {
  PhysioDesk(this.clinic, this.me);

  final Clinic clinic;
  final PhysioMe me;

  /// Null until the first answer.
  List<PatientFile>? files;
  bool failed = false;
  bool _closed = false;

  /// Which question was the last, and which one is answered.
  int _asked = 0, _answered = 0;

  Future<void> refresh() async {
    final turn = ++_asked;
    try {
      final now = DateTime.now();
      final since = addDays(mondayOf(dayOf(now)), -7 * 11);
      final got = await clinic.files(since);
      // A slow answer must not cover a newer one.
      if (_closed || turn < _answered) return;
      _answered = turn;
      files = got;
      failed = false;
    } on Object {
      // Silence, or an answer nobody can read. Both are better told than shown
      // as "Loading" for ever.
      if (turn < _answered) return;
      failed = true;
    }
    if (!_closed) notifyListeners();
  }

  PatientFile? file(String id) => files?.where((f) => f.id == id).firstOrNull;

  /// New pain first, then by name.
  List<PatientFile> get sorted => [...?files]
    ..sort((a, b) {
      int rank(PatientFile f) => f.newHurts.isNotEmpty ? 0 : 1;
      final r = rank(a) - rank(b);
      return r != 0 ? r : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

  /// Does [work] and then shows what is true now, also after a refusal.
  Future<T> change<T>(Future<T> Function(Clinic) work) async {
    try {
      return await work(clinic);
    } finally {
      await refresh();
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
