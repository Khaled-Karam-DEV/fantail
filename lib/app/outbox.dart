import 'dart:async';

import '../data/clinic.dart';
import '../data/models.dart';
import '../data/wire.dart';
import 'store.dart';

/// Something that still has to reach the clinic.
class Letter {
  Letter.session(Json session, this.plan)
    : session = session['id']! as String,
      body = session,
      hurt = null,
      place = null;
  Letter.hurt(this.session, Hurt this.hurt)
    : body = null,
      plan = null,
      place = null;
  Letter.place(this.session, Place this.place)
    : body = null,
      plan = null,
      hurt = null;

  Letter.read(Json j)
    : session = j['session']! as String,
      body = (j['body'] as Map?)?.cast(),
      plan = j['plan'] == null ? null : Plan.read((j['plan']! as Map).cast()),
      hurt = j['hurt'] == null ? null : Hurt.read((j['hurt']! as Map).cast()),
      place = j['place'] == null
          ? null
          : Place.values.byName(j['place']! as String),
      refused = j['refused'] == null
          ? null
          : Refusal.of(j['refused']! as String);

  final String session;

  /// The finished session itself, or null when only a pain or its place is new.
  final Json? body;

  /// The plan it was done with, to show it before it has arrived.
  final Plan? plan;

  /// Said after the session was finished.
  final Hurt? hurt;
  final Place? place;

  /// Not written down yet, so it must not go out.
  bool _fresh = false;

  bool _sameAs(Letter o) =>
      o.session == session &&
      (o.body == null) == (body == null) &&
      (o.hurt == null) == (hurt == null) &&
      (o.place == null) == (place == null);

  /// The clinic said no. It stays on this phone and is not sent again.
  Refusal? refused;

  Json toJson() => {
    'session': session,
    'body': body,
    'plan': plan?.toJson(),
    'hurt': hurt?.toJson(),
    'place': place?.name,
    'refused': refused?.code,
  };
}

/// How far a session has come.
enum Trip { sending, waiting, arrived, refused }

/// Sends finished sessions, oldest first. A letter leaves only when the clinic
/// has it. No answer means: again later, with exactly the same content.
class Outbox {
  Outbox(
    this._clinic,
    this._store, {
    this.onChange,
    this.onArrived,
    this.makeRoom,
  });

  final Clinic _clinic;
  final Store _store;
  final void Function()? onChange;
  final void Function(Letter l)? onArrived;

  /// Throws away what can be fetched again, when the phone is full.
  final Future<void> Function()? makeRoom;

  static const every = Duration(seconds: 30);
  static const _key = 'outbox';

  final _letters = <Letter>[];

  /// Written by another version of the app. Kept, in case it comes back.
  final _unread = <Object?>[];
  final _arrived = <String>{};

  /// The last try got no answer.
  bool _silent = false;

  /// Writing failed, for example on a full phone: what waits is only in the
  /// memory, and gone when the app is closed.
  bool unsafe = false;
  Timer? _again;
  Future<void>? _sending;
  bool _closed = false;

  /// Oldest first.
  List<Letter> get waiting => [
    for (final l in _letters)
      if (l.refused == null) l,
  ];
  List<Letter> get refused => [
    for (final l in _letters)
      if (l.refused != null) l,
  ];
  int get sessionsWaiting => waiting.where((l) => l.body != null).length;

  /// Whether the clinic has this session and its pain. Only its yes counts.
  Trip trip(String id) {
    final own = _letters.where((l) => l.session == id && l.place == null);
    if (own.any((l) => l.refused != null)) return Trip.refused;
    if (own.isEmpty && _arrived.contains(id)) return Trip.arrived;
    return _silent || unsafe ? Trip.waiting : Trip.sending;
  }

  Hurt? hurtOf(String id) => _letters
      .where((l) => l.hurt != null && l.session == id)
      .firstOrNull
      ?.hurt;
  Place? placeOf(String id) => _letters
      .where((l) => l.place != null && l.session == id)
      .firstOrNull
      ?.place;

  Future<void> open() async {
    final json = await _store.read(_key);
    if (json is! List) return;
    final read = <Letter>[];
    for (final j in json) {
      try {
        read.add(Letter.read((j as Map).cast()));
      } on Object {
        _unread.add(j);
      }
    }
    _letters.insertAll(0, read);
    for (final l in _letters) {
      // Another phone had taken over. This one may have a new code by now.
      if (l.refused == Refusal.notYours) l.refused = null;
    }
  }

  /// Returns when it is safely written on this phone, not when it is sent.
  /// It is in the queue at once, and goes out after [first] is done.
  Future<void> add(Letter l, {Future<void> Function()? first}) async {
    if (!_letters.any(l._sameAs)) _letters.add(l.._fresh = true);
    onChange?.call();
    try {
      await first?.call();
    } on Object {
      // The queue is written next, and says if that fails too.
    }
    await _save();
    l._fresh = false;
    onChange?.call();
    // The one on its way may have stopped before this letter was ready.
    unawaited(_sending?.then((_) => send()) ?? send());
  }

  /// Safe to call at any time and as often as you like.
  Future<void> send() => _sending ??= _run().whenComplete(() {
    _sending = null;
    _again?.cancel();
    if (!_closed && waiting.isNotEmpty) _again = Timer(every, send);
  });

  Future<void> _run() async {
    // Sessions the clinic takes later. What belongs to them waits as well, and
    // everything else goes on: a pain must not stand behind them.
    final held = <String>{};
    while (!_closed) {
      final l = waiting.where((l) => !held.contains(l.session)).firstOrNull;
      if (l == null || l._fresh) break;
      try {
        if (l.body case final body?) {
          await _clinic.finish(body);
          _arrived.add(l.session);
        } else if (l.hurt case final hurt?) {
          await _clinic.sayHurt(l.session, hurt);
        } else {
          await _clinic.sayWhere(l.session, l.place!);
        }
        _silent = false;
        onArrived?.call(l);
        _letters.remove(l);
      } on Refused catch (e) {
        if (e.why == Refusal.later) {
          final pain = waiting
              .where((p) => p.hurt != null && p.session == l.session)
              .firstOrNull;
          if (l.body?['hurt'] != null || pain == null || pain._fresh) {
            held.add(l.session);
            continue;
          }
          // The clinic has nothing of this session yet, and takes more of them
          // when it hurt. So the pain goes inside, and does not wait a day.
          final i = _letters.indexOf(l);
          _letters[i] = Letter.session({
            ...l.body!,
            'hurt': pain.hurt!.sent,
          }, l.plan);
          _letters.remove(pain);
        } else if (e.why == Refusal.different && l.body?['hurt'] != null) {
          // An earlier try without the pain got there after all, too late to
          // answer. The clinic lacks only the pain.
          onArrived?.call(Letter.session({...l.body!, 'hurt': null}, l.plan));
          _letters[_letters.indexOf(l)] = Letter.hurt(
            l.session,
            Hurt.read((l.body!['hurt']! as Map).cast()),
          );
          _arrived.add(l.session);
        } else {
          l.refused = e.why;
        }
      } on NoAnswer {
        _silent = true;
        if (!_closed) onChange?.call();
        return;
      }
      await _save();
      if (!_closed) onChange?.call();
    }
    if (held.isEmpty) return;
    _silent = true;
    if (!_closed) onChange?.call();
  }

  /// Tries once more to write what is only in the memory.
  Future<void> keep() async {
    if (unsafe) await _save();
  }

  Future<void> _save() async {
    Future<void> write() =>
        _store.write(_key, [..._unread, for (final l in _letters) l.toJson()]);
    try {
      await write().onError((_, _) async {
        await makeRoom?.call();
        await write();
      });
      unsafe = false;
    } on Object {
      unsafe = _letters.isNotEmpty;
    }
  }

  void close() {
    _closed = true;
    _again?.cancel();
  }
}
