import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/clinic.dart';
import '../data/models.dart';
import '../data/wire.dart';
import '../motion/counter.dart';
import 'doing.dart';
import 'outbox.dart';
import 'store.dart';

/// Everything the patient's screens show and do. Works without signal: it
/// shows the last copy, and what is finished waits in the [outbox].
class PatientDesk extends ChangeNotifier {
  PatientDesk(this.clinic, this._store, this.me, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;

  final Clinic clinic;
  final Store _store;
  final PatientMe me;
  final DateTime Function() clock;

  late final outbox = Outbox(clinic, _store, onChange: _sent);

  PatientFile? _file;

  /// The newest answer did not arrive. What is shown is an older copy.
  bool stale = false;

  /// This phone was replaced, or the patient was forgotten.
  bool out = false;
  Doing? doing;
  bool _closed = false;

  Future<void> open() async {
    final copy = await _store.read('file');
    if (copy is Map) _file = PatientFile.read(copy.cast());
    await outbox.open();
    // A session that was cut off counts as far as it went.
    final cut = await _store.read('doing');
    if (cut is Map) {
      final d = Doing.read(cut.cast());
      if (!d.empty || d.over) await _post(d, d.last);
      await _store.write('doing', null);
    }
    _changed();
    unawaited(outbox.send());
    await refresh();
  }

  Future<void> refresh() async {
    try {
      final f = await clinic.file(me.id);
      if (_closed) return;
      _file = f;
      stale = out = false;
      await _store.write('file', f.toJson());
    } on NoAnswer {
      stale = true;
    } on Refused {
      out = true;
    }
    _changed();
  }

  /// The clinic's copy, with what still waits on this phone.
  PatientFile? get file {
    final f = _file;
    if (f == null) return null;
    final known = {for (final s in f.sessions) s.id};
    final day = dayOf(clock());
    return PatientFile(
      id: f.id,
      name: f.name,
      connected: f.connected,
      // The copy may be from yesterday.
      today: day.isAfter(f.today) ? day : f.today,
      plans: f.plans,
      sessions: [
        for (final l in outbox.waiting.reversed)
          if (l.body != null && !known.contains(l.session)) _local(l),
        ...f.sessions,
      ],
    );
  }

  Session _local(Letter l) {
    final b = l.body!;
    final items = [
      for (final (i, m) in (b['items']! as List<Object?>).indexed)
        DoneItem(l.plan!.items[i], [
          for (final x in m! as List<Object?>) readMove(x),
        ]),
    ];
    final h = b['hurt'] as Map?;
    final end = DateTime.parse(b['finished']! as String);
    return Session(
      id: l.session,
      plan: l.plan!.id,
      day: dayOf(end.toLocal()),
      ending: h != null
          ? Ending.hurt
          : items.every((i) => i.counted >= i.asked.repetitions)
          ? Ending.done
          : Ending.left,
      started: DateTime.parse(b['started']! as String),
      finished: end,
      items: items,
      hurt: h == null
          ? null
          : Hurt(
              h['position']! as int,
              h['degrees']! as int,
              place: outbox.placeOf(l.session),
            ),
    );
  }

  void start() {
    if (doing != null && !doing!.over) return;
    doing = Doing(_file!.plan!, clock());
    _changed();
  }

  Future<void> add(Move m) async {
    doing!.add(m, clock());
    _changed();
    await _store.write('doing', doing!.toJson());
  }

  void next() {
    if (!doing!.lastItem) doing!.index++;
    _changed();
  }

  /// Ends the session. An empty one without pain is not a session.
  Future<void> finish({int? hurtAt}) async {
    final d = doing;
    if (d == null || d.over) return;
    if (d.empty && hurtAt == null) {
      doing = null;
      _changed();
      return;
    }
    d.finish(clock(), hurtAt: hurtAt);
    // Written first as it is sent: if the phone dies now, the same content is
    // sent again, and the clinic knows it.
    await _store.write('doing', d.toJson());
    await _post(d, clock());
    await _store.write('doing', null);
    _changed();
  }

  Future<void> _post(Doing d, DateTime end) =>
      outbox.add(Letter.session(d.finish(end), d.plan));

  Future<void> sayWhere(String session, Place place) =>
      outbox.add(Letter.place(session, place));

  /// Whether the clinic has this session.
  bool arrived(String session) => outbox.sessionLetter(session) == null;

  void _sent() {
    _changed();
    if (outbox.waiting.isEmpty && !_closed) unawaited(refresh());
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    outbox.close();
    super.dispose();
  }
}
