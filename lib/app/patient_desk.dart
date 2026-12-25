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

  late final outbox = Outbox(
    clinic,
    _store,
    onChange: _sent,
    onArrived: _arrived,
    makeRoom: () => _keep('file', null),
  );

  PatientFile? _file;

  /// The clinic has them, but the copy here is older.
  final _fresh = <String, Session>{};

  /// Which question to the clinic was the last, and which one is answered.
  int _asked = 0, _answered = 0;

  /// Finished, but the full phone could not write it into the outbox. Its
  /// movements are still on the disk as a session that was cut off.
  String? _left;

  /// The newest answer did not arrive. What is shown is an older copy.
  bool stale = false;

  /// This phone was replaced, or the patient was forgotten.
  bool out = false;
  Doing? doing;
  bool _closed = false;

  Future<void> open() async {
    // Each piece alone: one that can't be read must not hold up the others.
    try {
      final copy = await _store.read('file');
      if (copy is Map) _file = PatientFile.read(copy.cast());
    } on Object {
      // The clinic sends a new one.
    }
    try {
      await outbox.open();
    } on Object {
      // Written by another version of the app.
    }
    // A session that was cut off counts as far as it went.
    try {
      final cut = await _store.read('doing');
      if (cut is Map) {
        final d = Doing.read(cut.cast());
        if (!d.empty || d.over) await _post(d, d.last);
        _left = outbox.unsafe ? d.id : null;
      }
    } on Object {
      // As above.
    }
    if (_left == null) await _keep('doing', null);
    _changed();
    unawaited(outbox.send());
    await refresh();
  }

  Future<void> refresh() async {
    final turn = ++_asked;
    // What arrives from here on may be missing in the answer.
    final before = {..._fresh};
    try {
      final f = await clinic.file(me.id);
      // A slow answer must not cover a newer one.
      if (_closed || turn < _answered) return;
      _answered = turn;
      _file = f;
      stale = out = false;
      for (final s in f.sessions) {
        if (identical(_fresh[s.id], before[s.id])) _fresh.remove(s.id);
      }
      await _keep('file', _copy!.toJson());
    } on NoAnswer {
      if (turn < _answered) return;
      stale = true;
    } on Refused {
      if (_closed || turn < _answered) return;
      _answered = turn;
      out = true;
      // Nothing of a closed file stays here. What the clinic never got is in
      // the outbox, with its own plan.
      _file = null;
      _fresh.clear();
      await _keep('file', null);
    }
    _changed();
  }

  /// Not written is not lost: it is still in the memory.
  Future<void> _keep(String key, Object? value) async {
    try {
      await _store.write(key, value);
    } on Object {
      // A full phone. The outbox says so when something waits.
    }
  }

  void _arrived(Letter l) {
    if (l.body != null) {
      if (_left == l.session) {
        _left = null;
        unawaited(_keep('doing', null));
      }
      _fresh[l.session] = _local(l);
    } else {
      final s = _copy?.sessions.where((s) => s.id == l.session).firstOrNull;
      if (s == null) return;
      final hurt = l.hurt ?? s.hurt;
      if (hurt == null) return;
      _fresh[l.session] = s.withHurt(hurt.at(l.place ?? s.hurt?.place));
    }
    if (_copy case final c?) unawaited(_keep('file', c.toJson()));
  }

  /// The clinic's copy, with what has arrived there since.
  PatientFile? get _copy {
    final f = _file;
    if (f == null || _fresh.isEmpty) return f;
    return f.withSessions([
      for (final s in _fresh.values.toList().reversed)
        if (!f.sessions.any((o) => o.id == s.id)) s,
      for (final s in f.sessions) _fresh[s.id] ?? s,
    ]);
  }

  /// The clinic's copy, with what still waits on this phone.
  PatientFile? get file {
    final f = _copy;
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
      odd: f.odd,
      planOdd: f.planOdd,
      sessions: [
        for (final l in outbox.waiting.reversed)
          if (l.body != null && !known.contains(l.session)) _local(l),
        for (final s in f.sessions)
          if (outbox.hurtOf(s.id) case final h? when s.hurt == null)
            s.withHurt(h.at(outbox.placeOf(s.id)))
          else
            s,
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
    final h = b['hurt'] == null ? null : Hurt.read((b['hurt']! as Map).cast());
    final hurt = h ?? outbox.hurtOf(l.session);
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
      hurt: hurt?.at(outbox.placeOf(l.session)),
    );
  }

  /// The file can be closed while a page of it is open.
  bool get canStart => !out && _file?.plan != null && !_file!.planOdd;

  void start() {
    if (doing != null && !doing!.over) return;
    // The next one is written over what is left of the last one.
    unawaited(outbox.keep());
    _left = null;
    doing = Doing(_file!.plan!, clock());
  }

  Future<void> add(Move m) async {
    doing!.add(m, clock());
    _changed();
    await _keep('doing', doing!.toJson());
  }

  void next() {
    if (!doing!.lastItem) doing!.index++;
    _changed();
  }

  /// Ends the session. An empty one without pain is not a session.
  Future<void> finish({Hurt? hurt}) async {
    final d = doing;
    if (d == null || d.over) return;
    if (d.empty && hurt == null) {
      doing = null;
      _changed();
      return;
    }
    d.finish(clock(), hurt: hurt);
    await _post(d, clock());
    if (outbox.trip(d.id) != Trip.arrived && outbox.unsafe) {
      _left = d.id;
    } else {
      await _keep('doing', null);
    }
    _changed();
  }

  /// It hurt after all, when [d] was already over.
  Future<void> hurtAfter(Doing d, Hurt hurt) {
    if (d.over) return outbox.add(Letter.hurt(d.id, hurt));
    // Nothing was done, so nothing was sent.
    doing = d;
    return finish(hurt: hurt);
  }

  /// Written first as it is sent: if the phone dies then, the same content is
  /// sent again, and the clinic knows it.
  Future<void> _post(Doing d, DateTime end) => outbox.add(
    Letter.session(d.finish(end), d.plan),
    first: () => _store.write('doing', d.toJson()),
  );

  Future<void> sayWhere(String session, Place place) =>
      outbox.add(Letter.place(session, place));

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
