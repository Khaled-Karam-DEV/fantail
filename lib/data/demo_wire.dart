import 'dart:convert';
import 'dart:math';

import '../motion/counter.dart';
import 'models.dart';
import 'wire.dart';

/// An invented clinic that lives on this device. It refuses what the database
/// refuses: test/cases.dart runs against both.
class DemoClinic {
  DemoClinic({DateTime Function()? clock, this.onChange})
    : clock = clock ?? DateTime.now;

  /// Local time stands for the clinic's zone.
  DateTime Function() clock;
  final void Function()? onChange;

  final _physios = <String, ({String name, String clinic})>{};
  final _patients = <String, _Patient>{};
  final _codes = <String, ({String code, DateTime until})>{};
  final _tries = <({String user, DateTime at})>[];
  final _dice = Random.secure();

  /// The door for one [user].
  Wire as(String user, {bool anonymous = false}) =>
      _DemoWire(this, user, anonymous);

  _Patient? _mine(String user) =>
      _patients.values.where((p) => p.user == user).firstOrNull;

  _Patient _ofPhysio(String user, Object? id) {
    final p = _patients[id];
    if (p == null || p.physio != user) throw const Refused(Refusal.notYours);
    return p;
  }

  Object? _answer(String user, bool anonymous, String name, Json a) {
    switch (name) {
      case 'who':
        if (_physios[user] case final f?) {
          return {'role': 'physio', 'name': f.name, 'clinic': f.clinic};
        }
        final p = _mine(user);
        if (p == null) return {'role': 'nobody'};
        final f = _physios[p.physio]!;
        return {
          'role': 'patient',
          'id': p.id,
          'name': p.name,
          'physio': f.name,
          'clinic': f.clinic,
        };

      case 'patient_file':
        final p = _patients[a['p_patient']];
        if (p == null || (p.user != user && p.physio != user)) return null;
        return _file(p, a['p_since']! as String);

      case 'patient_files':
        final mine = _patients.values.where((p) => p.physio == user).toList()
          ..sort(
            (x, y) => x.name.toLowerCase().compareTo(y.name.toLowerCase()),
          );
        return [for (final p in mine) _file(p, a['p_since']! as String)];

      case 'open_clinic':
        if (anonymous) throw const Refused(Refusal.notYours);
        if (_mine(user) != null) throw const Refused(Refusal.isPatient);
        _physios.putIfAbsent(
          user,
          () => (name: _name(a['p_name']), clinic: _name(a['p_clinic'])),
        );

      case 'add_patient':
        if (!_physios.containsKey(user)) throw const Refused(Refusal.notYours);
        final id = a['p_id']! as String;
        final called = _name(a['p_name']);
        if (_patients[id] case final old?) {
          if (old.physio != user) throw const Refused(Refusal.notYours);
          old.name = called;
          return const <String, Object?>{};
        }
        if (_patients.values.where((p) => p.physio == user).length >= 200) {
          throw const Refused(Refusal.full);
        }
        _patients[id] = _Patient(id, user, called);

      case 'new_code':
        final p = _ofPhysio(user, a['p_patient']);
        const letters = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
        final code = [
          for (var i = 0; i < 10; i++) letters[_dice.nextInt(32)],
        ].join();
        final until = clock().add(const Duration(days: 7));
        _codes[p.id] = (code: code, until: until);
        return {'code': code, 'until': until.toIso8601String()};

      case 'use_code':
        _useCode(user, a['p_code']! as String);

      case 'send_plan':
        _sendPlan(user, a);

      case 'finish_session':
        return _finish(user, a['p']! as Json);

      case 'say_hurt':
        final (p, i) = _session(a['p_session'], (p) => p.user == user);
        final said = a['p_hurt']! as Json;
        if (p.sessions[i].hurt case final h?) {
          if (jsonEncode(h.sent) != jsonEncode(said)) {
            throw const Refused(Refusal.different);
          }
        } else {
          p.sessions[i] = p.sessions[i].withHurt(
            _hurt(said, p.sessions[i].items),
          );
        }

      case 'say_where':
        final (p, i) = _session(a['p_session'], (p) => p.user == user);
        final h = p.sessions[i].hurt;
        if (h == null) throw const Refused(Refusal.notYours);
        final place = Place.values
            .where((x) => x.name == a['p_place'])
            .firstOrNull;
        if (h.place != null && h.place != place) {
          throw const Refused(Refusal.different);
        }
        if (place == null) throw const Refused(Refusal.bad);
        p.sessions[i] = p.sessions[i].withHurt(h.at(place));

      case 'saw_hurt':
        final (p, i) = _session(a['p_session'], (p) => p.physio == user);
        if (p.sessions[i].hurt case final h?) {
          p.sessions[i] = p.sessions[i].withHurt(
            Hurt(h.position, h.move, h.degrees, place: h.place, seen: true),
          );
        }

      case 'forget_patient':
        final p = _ofPhysio(user, a['p_patient']);
        _patients.remove(p.id);
        _codes.remove(p.id);

      default:
        throw ArgumentError(name);
    }
    return const <String, Object?>{};
  }

  String _name(Object? v) {
    final s = (v as String? ?? '').trim();
    if (s.isEmpty || s.runes.length > 60) throw const Refused(Refusal.bad);
    return s;
  }

  static Hurt _hurt(Json j, List<DoneItem> items) {
    if (j
        case {
          'position': final int position,
          'move': final int move,
          'degrees': final int degrees,
        }
        when position >= 1 &&
            position <= items.length &&
            move >= 0 &&
            move <= items[position - 1].moves.length + 1 &&
            degrees >= 0 &&
            degrees <= 180) {
      return Hurt(position, move, degrees);
    }
    throw const Refused(Refusal.bad);
  }

  (_Patient, int) _session(Object? id, bool Function(_Patient) allowed) {
    for (final p in _patients.values.where(allowed)) {
      final i = p.sessions.indexWhere((s) => s.id == id);
      if (i >= 0) return (p, i);
    }
    throw const Refused(Refusal.notYours);
  }

  Json _file(_Patient p, String since) => {
    'id': p.id,
    'name': p.name,
    'connected': p.user != null,
    'today': dayText(clock()),
    'plans': [for (final l in p.plans) l.toJson()],
    'sessions': [
      for (final s in [
        ...p.sessions,
      ]..sort((a, b) => b.finished.compareTo(a.finished)))
        if (dayText(s.day).compareTo(since) >= 0) s.toJson(),
    ],
  };

  void _useCode(String user, String typed) {
    if (_physios.containsKey(user)) throw const Refused(Refusal.isPhysio);
    final now = clock();
    final lately = _tries.where(
      (t) =>
          t.user == user &&
          t.at.isAfter(now.subtract(const Duration(minutes: 15))),
    );
    if (lately.length >= 5) throw const Refused(Refusal.wait);
    final clean = typed
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll('O', '0')
        .replaceAll(RegExp('[IL]'), '1');
    final hit = _codes.entries.where((c) => c.value.code == clean).firstOrNull;
    if (hit == null) {
      _tries.add((user: user, at: now));
      throw const Refused(Refusal.wrong);
    }
    if (hit.value.until.isBefore(now)) throw const Refused(Refusal.expired);
    final old = _mine(user);
    if (old != null && old.id != hit.key) {
      throw const Refused(Refusal.isPatient);
    }
    _patients[hit.key]!.user = user;
    _codes.remove(hit.key);
    _tries.removeWhere((t) => t.user == user);
  }

  void _sendPlan(String user, Json a) {
    final p = _ofPhysio(user, a['p_patient']);
    final id = a['p_id']! as String;
    final days = {...(a['p_weekdays']! as List).cast<int>()}.toList()..sort();
    final note = (a['p_note']! as String).trim();
    final raw = a['p_items']! as List;
    if (p.plans.where((l) => l.id == id).firstOrNull case final old?) {
      final was = [old.weekdays, old.note, old.toJson()['items']];
      if (jsonEncode(was) == jsonEncode([days, note, raw])) return;
      throw const Refused(Refusal.different);
    }
    if (p.plans.length != a['p_base']) throw const Refused(Refusal.changed);
    if (days.isEmpty ||
        days.first < 1 ||
        days.last > 7 ||
        note.runes.length > 200 ||
        raw.isEmpty ||
        raw.length > 6) {
      throw const Refused(Refusal.bad);
    }
    final items = listOf(raw, PlanItem.read);
    for (final i in items) {
      if (i.repetitions < 1 ||
          i.repetitions > 30 ||
          i.goal < i.exercise.goals.from ||
          i.goal > i.exercise.goals.to) {
        throw const Refused(Refusal.bad);
      }
    }
    p.plans.add(
      Plan(
        id: id,
        version: p.plans.length + 1,
        weekdays: days,
        note: note,
        day: dayOf(clock()),
        items: items,
      ),
    );
    p.sentAt[id] = clock();
  }

  Json _finish(String user, Json j) {
    final p = _mine(user);
    if (p == null) throw const Refused(Refusal.notYours);
    final plan = p.plans.where((l) => l.id == j['plan']).firstOrNull;
    if (plan == null) throw const Refused(Refusal.notYours);

    const bad = Refused(Refusal.bad);
    final raw = j['items'];
    if (raw is! List || raw.length != plan.items.length) throw bad;
    final items = <DoneItem>[];
    for (final (n, moves) in raw.indexed) {
      final asked = plan.items[n];
      if (moves is! List || moves.length > 300) throw bad;
      for (final m in moves) {
        if (m case [
          final int peak,
          final int ms,
          final String kind,
        ] when peak >= 0 && peak <= 180 && ms >= 0 && ms <= 3600000) {
          if (!MoveKind.values.any((k) => k.name == kind)) throw bad;
          if (kind == MoveKind.full.name &&
              (peak < asked.exercise.countsFrom(asked.goal) ||
                  ms < Counter.fastest)) {
            throw bad;
          }
        } else {
          throw bad;
        }
      }
      final done = DoneItem(asked, [for (final m in moves) readMove(m)]);
      if (done.counted > asked.repetitions) throw bad;
      items.add(done);
    }
    final started = DateTime.tryParse(j['started']! as String);
    final finished = DateTime.tryParse(j['finished']! as String);
    if (started == null || finished == null || finished.isBefore(started)) {
      throw bad;
    }
    Hurt? hurt;
    if (j['hurt'] case final Map<Object?, Object?> h) {
      hurt = _hurt(h.cast(), items);
    }
    if (hurt == null && items.every((i) => i.moves.isEmpty)) throw bad;
    if (started.isBefore(DateTime.utc(1970)) ||
        !finished.isBefore(DateTime.utc(2200))) {
      throw bad;
    }

    final id = j['id']! as String;
    final print = jsonEncode(j);
    for (final other in _patients.values) {
      if (other.prints[id] case final old?) {
        if (other == p && old == print) return {'kept': 'already'};
        throw const Refused(Refusal.different);
      }
    }
    final now = clock();
    final dayAgo = now.subtract(const Duration(hours: 24));
    final lately = p.received.values.where((t) => t.isAfter(dayAgo)).length;
    if (lately >= (hurt == null ? 30 : 60)) throw const Refused(Refusal.later);
    p.received[id] = now;
    var at = finished.isAfter(now) ? now : finished;
    if (p.sentAt[plan.id] case final sent? when at.isBefore(sent)) at = sent;
    p.prints[id] = print;
    p.sessions.add(
      Session(
        id: id,
        plan: plan.id,
        day: dayOf(clock().isUtc ? at.toUtc() : at.toLocal()),
        ending: hurt != null
            ? Ending.hurt
            : items.every((i) => i.counted == i.asked.repetitions)
            ? Ending.done
            : Ending.left,
        started: started,
        finished: finished,
        items: items,
        hurt: hurt,
      ),
    );
    return {'kept': 'new'};
  }

  // Kept on the device ------------------------------------------------------

  Json toJson() => {
    'physios': [
      for (final MapEntry(:key, :value) in _physios.entries)
        {'user': key, 'name': value.name, 'clinic': value.clinic},
    ],
    'patients': [for (final p in _patients.values) p.toJson()],
    'codes': [
      for (final MapEntry(:key, :value) in _codes.entries)
        {
          'patient': key,
          'code': value.code,
          'until': value.until.toIso8601String(),
        },
    ],
  };

  void load(Json j) {
    _physios.clear();
    _patients.clear();
    _codes.clear();
    for (final f in listOf(j['physios'], (x) => x)) {
      _physios[f['user']! as String] = (
        name: f['name']! as String,
        clinic: f['clinic']! as String,
      );
    }
    for (final p in listOf(j['patients'], _Patient.read)) {
      _patients[p.id] = p;
    }
    for (final c in listOf(j['codes'], (x) => x)) {
      _codes[c['patient']! as String] = (
        code: c['code']! as String,
        until: DateTime.parse(c['until']! as String),
      );
    }
  }
}

class _DemoWire implements Wire {
  _DemoWire(this._clinic, this._user, this._anonymous);

  final DemoClinic _clinic;
  final String _user;
  final bool _anonymous;

  @override
  Future<Object?> call(String name, Json args) async {
    try {
      // Through text and back, like over a network: nothing is shared.
      final answer = _clinic._answer(
        _user,
        _anonymous,
        name,
        (jsonDecode(jsonEncode(args)) as Map).cast(),
      );
      return jsonDecode(jsonEncode(answer));
    } on Refused catch (e) {
      return {'refused': e.why.code};
    } finally {
      // Reading must not call this: whoever listens reads again.
      if (!const {'who', 'patient_file', 'patient_files'}.contains(name)) {
        _clinic.onChange?.call();
      }
    }
  }
}

class _Patient {
  _Patient(this.id, this.physio, this.name);

  factory _Patient.read(Json j) =>
      _Patient(j['id']! as String, j['physio']! as String, j['name']! as String)
        ..user = j['user'] as String?
        ..plans.addAll(listOf(j['plans'], Plan.read))
        ..sessions.addAll(listOf(j['sessions'], Session.read))
        ..prints.addAll((j['prints']! as Map).cast())
        ..sentAt.addAll({
          for (final MapEntry(:key, :value) in (j['sentAt']! as Map).entries)
            key as String: DateTime.parse(value as String),
        })
        ..received.addAll({
          for (final MapEntry(:key, :value)
              in (j['received'] as Map? ?? const {}).entries)
            key as String: DateTime.parse(value as String),
        });

  final String id;
  final String physio;
  String name;
  String? user;
  final plans = <Plan>[];
  final sentAt = <String, DateTime>{};
  final sessions = <Session>[];
  final received = <String, DateTime>{};

  /// What was sent for each session, to tell "again" from "different".
  final prints = <String, String>{};

  Json toJson() => {
    'id': id,
    'physio': physio,
    'name': name,
    'user': user,
    'plans': [for (final p in plans) p.toJson()],
    'sentAt': {
      for (final MapEntry(:key, :value) in sentAt.entries)
        key: value.toIso8601String(),
    },
    'sessions': [for (final s in sessions) s.toJson()],
    'prints': prints,
    'received': {
      for (final MapEntry(:key, :value) in received.entries)
        key: value.toIso8601String(),
    },
  };
}
