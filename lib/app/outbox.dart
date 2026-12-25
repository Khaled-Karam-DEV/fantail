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
      place = null;
  Letter.place(this.session, Place this.place) : body = null, plan = null;

  Letter.read(Json j)
    : session = j['session']! as String,
      body = (j['body'] as Map?)?.cast(),
      plan = j['plan'] == null ? null : Plan.read((j['plan']! as Map).cast()),
      place = j['place'] == null
          ? null
          : Place.values.byName(j['place']! as String),
      refused = j['refused'] == null
          ? null
          : Refusal.of(j['refused']! as String);

  final String session;

  /// The finished session itself, or null when only the [place] is new.
  final Json? body;

  /// The plan it was done with, to show it before it has arrived.
  final Plan? plan;
  final Place? place;

  /// The clinic said no. It stays on this phone and is not sent again.
  Refusal? refused;

  Json toJson() => {
    'session': session,
    'body': body,
    'plan': plan?.toJson(),
    'place': place?.name,
    'refused': refused?.code,
  };
}

/// Sends finished sessions, oldest first. A letter leaves only when the clinic
/// has it. No answer means: again later, with exactly the same content.
class Outbox {
  Outbox(this._clinic, this._store, {this.onChange});

  final Clinic _clinic;
  final Store _store;
  final void Function()? onChange;

  static const every = Duration(seconds: 30);
  static const _key = 'outbox';

  final _letters = <Letter>[];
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

  Letter? sessionLetter(String id) =>
      _letters.where((l) => l.body != null && l.session == id).firstOrNull;
  Place? placeOf(String id) => _letters
      .where((l) => l.place != null && l.session == id)
      .firstOrNull
      ?.place;

  Future<void> open() async {
    final json = await _store.read(_key);
    if (json is List) _letters.insertAll(0, listOf(json, Letter.read));
  }

  /// Returns when it is safely written on this phone, not when it is sent.
  Future<void> add(Letter l) async {
    final twice = _letters.any(
      (o) =>
          o.session == l.session &&
          (l.body != null ? o.body != null : o.place != null),
    );
    if (!twice) _letters.add(l);
    await _save();
    onChange?.call();
    unawaited(send());
  }

  /// Safe to call at any time and as often as you like.
  Future<void> send() => _sending ??= _run().whenComplete(() {
    _sending = null;
    _again?.cancel();
    if (!_closed && waiting.isNotEmpty) _again = Timer(every, send);
  });

  Future<void> _run() async {
    while (!_closed && waiting.isNotEmpty) {
      final l = waiting.first;
      try {
        if (l.body case final body?) {
          await _clinic.finish(body);
        } else {
          await _clinic.sayWhere(l.session, l.place!);
        }
        _letters.remove(l);
      } on Refused catch (e) {
        l.refused = e.why;
      } on NoAnswer {
        return;
      }
      await _save();
      if (!_closed) onChange?.call();
    }
  }

  Future<void> _save() =>
      _store.write(_key, [for (final l in _letters) l.toJson()]);

  void close() {
    _closed = true;
    _again?.cancel();
  }
}
