import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:fantail/app/demo.dart';
import 'package:fantail/app/doing.dart';
import 'package:fantail/app/outbox.dart';
import 'package:fantail/app/patient_desk.dart';
import 'package:fantail/app/physio_desk.dart';
import 'package:fantail/app/reminder.dart';
import 'package:fantail/app/store.dart';
import 'package:fantail/app/weeks.dart';
import 'package:fantail/data/clinic.dart';
import 'package:fantail/data/models.dart';
import 'package:fantail/data/wire.dart';
import 'package:fantail/motion/counter.dart';
import 'package:fantail/ui/words.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cases.dart' hide addPatient;
import 'demo_test.dart' show DemoWorld;

const good = Move(121, 2400, MoveKind.full);
const kneeGood = Move(76, 2400, MoveKind.full);

/// A connection that can be lost before or after the clinic hears.
class Line implements Wire {
  Line(this.wire);
  final Wire wire;
  bool up = true;
  bool loseAnswers = false;

  /// Only this gets through.
  String? only;
  final asked = <String>[];

  /// The next answer about the patient comes when this is done.
  Completer<void>? late;

  @override
  Future<Object?> call(String name, Json args) async {
    asked.add(name);
    if (!up || only != null && only != name) throw const NoAnswer();
    final a = await wire.call(name, args);
    if (loseAnswers) throw const NoAnswer();
    if (late case final l? when name.startsWith('patient_file')) {
      late = null;
      await l.future;
      if (!up) throw const NoAnswer();
    }
    return a;
  }
}

/// A phone without room.
class Full extends MemoryStore {
  bool full = false;

  /// Full, but this one piece is large enough to make room.
  String? inTheWay;

  /// Writing takes until this is done.
  Completer<void>? slow;
  @override
  Future<void> writeText(String key, String? value) async {
    await slow?.future;
    // Throwing something away always works.
    if (value == null && key == inTheWay) full = false;
    if (full && value != null) throw StateError('no space left');
    return super.writeText(key, value);
  }
}

/// Like the real one: it clears first, and each reminder takes a moment.
class SlowBell implements Bell {
  final rings = <DateTime>[];

  /// The phone says no this once.
  bool fails = false;
  @override
  Future<bool> allow() async => true;
  @override
  Future<void> ring(List<DateTime> times, String title, String text) async {
    rings.clear();
    if (fails) {
      fails = false;
      throw StateError('no');
    }
    for (final t in times) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      rings.add(t);
    }
  }
}

class _Noon extends DemoWorld {
  _Noon(this.now);
  @override
  final DateTime now;
}

class _Raw implements Wire {
  _Raw(this.world, this.who);
  final DemoWorld world;
  final String who;
  @override
  Future<Object?> call(String name, Json args) =>
      world.clinic.as(who, anonymous: true).call(name, args);
}

/// Says no, but late.
class _Gone implements Wire {
  _Gone(this.wire);
  final Wire wire;
  final say = Completer<void>();
  bool _said = false;

  /// Only the first time.
  @override
  Future<Object?> call(String name, Json args) async {
    if (_said) return wire.call(name, args);
    _said = true;
    await say.future;
    throw const Refused(Refusal.notYours);
  }
}

/// Changes the physio's list on its way.
class _Changed implements Wire {
  _Changed(this.wire);
  final Wire wire;
  late void Function(List<Object?> files) change;
  @override
  Future<Object?> call(String name, Json args) async {
    final a = await wire.call(name, args);
    if (name == 'patient_files') change(a! as List);
    return a;
  }
}

void main() {
  late DemoWorld w;
  late ({Clinic ines, Clinic rosa, String id, String plan}) u;
  late Line line;
  late MemoryStore store;
  final open = <PatientDesk>{};
  void close(PatientDesk d) {
    if (open.remove(d)) d.dispose();
  }

  tearDown(() => [...open].forEach(close));

  setUp(() async {
    w = DemoWorld();
    u = await usual(w);
    line = Line(_Raw(w, 'rosa'));
    store = MemoryStore();
  });

  Future<PatientDesk> desk() async {
    final c = Clinic(line);
    final me = await u.rosa.whoAmI() as PatientMe;
    final d = PatientDesk(c, store, me);
    open.add(d);
    await d.open();
    return d;
  }

  Future<List<Session>> kept() async => (await u.ines.file(u.id)).sessions;
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 5));

  Future<void> doAll(PatientDesk d) async {
    d.start();
    await d.add(good);
    await d.add(good);
    d.next();
    await d.add(kneeGood);
  }

  test('a session is written down after every movement', () async {
    final d = await desk();
    d.start();
    await d.add(good);
    final saved = Doing.read((jsonDecode(store.data['doing']!) as Map).cast());
    expect(saved.counted(0), 1);
  });

  test('a phone that dies in the middle keeps what was counted', () async {
    final d = await desk();
    d.start();
    await d.add(good);
    close(d);
    await desk();
    await settle();
    final s = (await kept()).single;
    expect(s.ending, Ending.left);
    expect(s.items.first.counted, 1);
    expect(store.data.containsKey('doing'), isFalse);
  });

  test(
    'a phone that dies while sending does not send something else',
    () async {
      final d = await desk();
      line.loseAnswers = true;
      await doAll(d);
      // The moment between "written as it is sent" and "in the queue".
      d.doing!.finish(DateTime.now());
      await store.write('doing', d.doing!.toJson());
      await u.rosa.finish(d.doing!.sent!);
      close(d);
      line.loseAnswers = false;
      final again = await desk();
      await settle();
      expect(await kept(), hasLength(1));
      expect(again.outbox.refused, isEmpty);
      expect(again.outbox.waiting, isEmpty);
    },
  );

  test('a phone given to somebody else shows nothing from before', () async {
    PatientDesk of(String id, String name) {
      final d = PatientDesk(
        Clinic(line),
        OwnStore(store, id),
        PatientMe(id: id, name: name, physio: 'I', clinic: 'M'),
      );
      open.add(d);
      return d;
    }

    line.up = false;
    await store.write('${u.id}.file', (await u.rosa.file(u.id)).toJson());
    final rosa = of(u.id, 'Rosa');
    await rosa.open();
    await doAll(rosa);
    await rosa.finish();
    close(rosa);
    final other = of('somebody', 'Else');
    await other.open();
    expect(other.file, isNull);
    expect(other.outbox.waiting, isEmpty);
    close(other);
    // Back again: nothing of the first one was lost.
    line.up = true;
    final again = of(u.id, 'Rosa');
    await again.open();
    await settle();
    expect(await kept(), hasLength(1));
  });

  test('without signal it waits, is shown, and arrives once', () async {
    final d = await desk();
    line.up = false;
    await doAll(d);
    await d.finish(hurt: const Hurt(1, 1, 61));
    await d.sayWhere(d.doing!.id, Place.knee);
    expect(await kept(), isEmpty);
    expect(d.outbox.sessionsWaiting, 1);
    final shown = d.file!.sessions.single;
    expect(shown.ending, Ending.hurt);
    expect(shown.hurt!.place, Place.knee);
    expect(d.outbox.trip(shown.id), Trip.waiting);
    // Also after the app was closed.
    close(d);
    final later = await desk();
    expect(later.stale, isTrue);
    expect(later.file!.sessions, hasLength(1));
    line.up = true;
    await later.outbox.send();
    await settle();
    final s = (await kept()).single;
    expect(s.hurt!.place, Place.knee);
    expect(s.hurt!.degrees, 61);
    expect(later.outbox.trip(s.id), Trip.arrived);
    expect(later.file!.sessions, hasLength(1));
  });

  test('a lost answer is asked again with the same content', () async {
    final d = await desk();
    line.loseAnswers = true;
    await doAll(d);
    await d.finish();
    await d.outbox.send();
    await d.outbox.send();
    expect(d.outbox.sessionsWaiting, 1);
    expect(await kept(), hasLength(1));
    line.loseAnswers = false;
    await d.outbox.send();
    await settle();
    expect(d.outbox.waiting, isEmpty);
    expect(await kept(), hasLength(1));
  });

  test('a no stays on the phone and does not stop the others', () async {
    final d = await desk();
    line.up = false;
    await doAll(d);
    d.doing!.moves[0].clear();
    d.doing!.moves[0].add(const Move(60, 2400, MoveKind.full)); // not true
    await d.finish();
    await doAll(d);
    await d.finish();
    line.up = true;
    await d.outbox.send();
    await settle();
    expect(d.outbox.refused.single.refused, Refusal.bad);
    expect(await kept(), hasLength(1));
    close(d);
    expect((await desk()).outbox.refused, hasLength(1));
  });

  test('it tries again by itself while something waits', () {
    fakeAsync((a) {
      () async {
        w = DemoWorld();
        u = await usual(w);
        line = Line(_Raw(w, 'rosa'));
        store = MemoryStore();
        final d = await desk();
        line.up = false;
        await doAll(d);
        await d.finish();
      }();
      a.flushMicrotasks();
      final d = open.single;
      expect(d.outbox.sessionsWaiting, 1);
      line.up = true;
      a.elapse(const Duration(seconds: 31));
      expect(d.outbox.waiting, isEmpty);
      close(d);
      expect(a.pendingTimers, isEmpty);
    });
  });

  test('ending twice, and pain after the end, change nothing', () async {
    final d = await desk();
    await doAll(d);
    await Future.wait([
      d.finish(hurt: const Hurt(1, 1, 30)),
      d.finish(hurt: const Hurt(1, 1, 90)),
      d.finish(),
    ]);
    await settle();
    expect((await kept()).single.hurt!.degrees, 30);
  });

  test('nothing done and no pain is no session, pain alone is one', () async {
    final d = await desk();
    d.start();
    await d.finish();
    expect(d.doing, isNull);
    d.start();
    await d.finish(hurt: const Hurt(1, 1, 0));
    await settle();
    expect((await kept()).single.ending, Ending.hurt);
  });

  test('a clock that is set back does not lose the session', () async {
    var now = DateTime.now();
    final me = await u.rosa.whoAmI() as PatientMe;
    final d = PatientDesk(Clinic(line), store, me, clock: () => now);
    addTearDown(d.dispose);
    await d.open();
    d.start();
    now = now.subtract(const Duration(hours: 1));
    await d.add(good);
    await d.finish();
    await settle();
    expect(await kept(), hasLength(1));
  });

  test('a replaced phone says so', () async {
    final d = await desk();
    await w
        .as('new', anonymous: true)
        .useCode((await u.ines.newCode(u.id)).code);
    await d.refresh();
    expect(d.out, isTrue);
  });

  test('of a closed file only what was never sent stays here', () async {
    var d = await desk();
    expect(store.data['file'], isNotNull);
    await u.ines.forgetPatient(u.id);
    await d.refresh();
    expect(d.out, isTrue);
    expect(d.file, isNull);
    expect(store.data['file'], isNull);
    close(d);

    u = await usual(w = DemoWorld());
    line = Line(_Raw(w, 'rosa'));
    d = await desk();
    line.up = false;
    await doAll(d);
    await d.finish();
    await u.ines.forgetPatient(u.id);
    line.up = true;
    await d.outbox.send();
    await d.refresh();
    expect(d.out, isTrue);
    expect(store.data['outbox'], contains(d.doing!.id));
    // One refused letter does not keep the rest of the file here.
    expect(d.outbox.refused, isNotEmpty);
    expect(d.file, isNull);
    expect(store.data['file'], isNull);
  });

  test('a late no to a closed desk leaves the copy of the new one', () async {
    final d = await desk();
    final gone = _Gone(line);
    final old = PatientDesk(
      Clinic(gone),
      store,
      await u.rosa.whoAmI() as PatientMe,
    );
    final asked = old.refresh();
    old.dispose();
    gone.say.complete();
    await asked;
    expect(d.file, isNotNull);
    expect(store.data['file'], isNotNull);
  });

  test('of two answers the one to the newer question counts', () async {
    final me = await u.rosa.whoAmI() as PatientMe;
    final gone = _Gone(line);
    final d = PatientDesk(Clinic(gone), store, me);
    open.add(d);
    final old = d.refresh();
    await d.refresh();
    gone.say.complete();
    await old;
    expect((d.out, d.file == null), (false, false));

    // And the other way round: a late copy does not open a closed file again.
    final wait = line.late = Completer();
    final late = d.refresh();
    await settle();
    await u.ines.forgetPatient(u.id);
    await d.refresh();
    wait.complete();
    await late;
    expect((d.out, d.file == null), (true, true));
  });

  test('a session that got there without its pain gets the pain', () async {
    final d = await desk();
    line.up = false;
    await doAll(d);
    await d.finish(hurt: const Hurt(1, 2, 84));
    // The same session from an earlier try, before the pain was said.
    await u.rosa.finish({...d.doing!.sent!, 'hurt': null});
    line.up = true;
    // The signal goes again before the pain is through.
    line.only = 'finish_session';
    await d.outbox.send();
    final shown = d.file!.sessions.firstWhere((s) => s.id == d.doing!.id);
    expect(shown.hurt, isNotNull);
    expect(d.outbox.trip(shown.id), Trip.waiting);
    // The copy of what the clinic has does not say that it has the pain.
    final copy = PatientFile.read(
      (jsonDecode(store.data['file']!) as Map).cast(),
    ).sessions.firstWhere((s) => s.id == shown.id);
    expect(copy.hurt, isNull);
    line.only = null;
    await d.outbox.send();
    await settle();
    expect(d.outbox.refused, isEmpty);
    expect(d.outbox.trip(d.doing!.id), Trip.arrived);
    expect((await u.ines.file(u.id)).newHurts.single.id, d.doing!.id);
  });

  test('pain said after a session that waits goes out with it', () async {
    for (var i = 0; i < 30; i++) {
      await u.rosa.finish(sent(u.plan));
    }
    final d = await desk();
    await doAll(d);
    await d.finish();
    await d.outbox.send();
    expect(d.outbox.trip(d.doing!.id), Trip.waiting);
    await d.hurtAfter(d.doing!, const Hurt(1, 2, 84));
    await d.sayWhere(d.doing!.id, Place.shoulder);
    await d.outbox.send();
    await settle();
    expect(d.outbox.waiting, isEmpty);
    expect(d.outbox.refused, isEmpty);
    final got = (await u.ines.file(u.id)).newHurts.single;
    expect((got.id, got.hurt!.place), (d.doing!.id, Place.shoulder));
  });

  test('a plan this version can’t read is not replaced by an old one', () {
    final j = u.rosa;
    return j.file(u.id).then((f) {
      final json = f.toJson();
      final odd = PatientFile.read({
        ...json,
        'plans': [
          ...json['plans']! as List<Object?>,
          {'id': 'x', 'kind': 'new'},
        ],
      });
      expect((odd.planOdd, odd.odd), (true, 1));
      // The copy on the phone remembers it without signal.
      expect(PatientFile.read(odd.toJson()).planOdd, isTrue);
      expect(PatientFile.read(json).planOdd, isFalse);
    });
  });

  test('more than 300 movements of one exercise are not written', () async {
    final d = await desk();
    d.start();
    for (var i = 0; i < 301; i++) {
      await d.add(const Move(60, 1200, MoveKind.short));
    }
    await d.finish();
    expect((await kept()).single.items.first.moves, hasLength(300));
  });

  test('what the clinic takes later waits, and pain goes past it', () async {
    for (var i = 0; i < 30; i++) {
      await u.rosa.finish(sent(u.plan));
    }
    final d = await desk();
    await doAll(d);
    await d.finish();
    await d.outbox.send();
    expect(d.outbox.trip(d.doing!.id), Trip.waiting);
    await doAll(d);
    await d.finish(hurt: const Hurt(1, 1, 84));
    await d.outbox.send();
    expect(d.outbox.sessionsWaiting, 1);
    expect((await u.ines.file(u.id)).newHurts, hasLength(1));
    await w.later(const Duration(hours: 25));
    await d.outbox.send();
    expect(d.outbox.waiting, isEmpty);
    expect(await kept(), hasLength(32));
  });

  test('broken pieces on the device are an empty start, not a crash', () async {
    store.data['file'] = '{nonsense';
    final d = await desk();
    expect(d.file, isNotNull);
  });

  test('pain after the end is added, also without signal', () async {
    final d = await desk();
    line.up = false;
    await doAll(d);
    final over = d.doing!;
    final ending = d.finish();
    // Pressed before the phone has written the session down.
    await d.hurtAfter(over, const Hurt(1, 2, 118));
    await ending;
    await d.sayWhere(over.id, Place.shoulder);
    expect(d.file!.sessions.single.hurt!.place, Place.shoulder);
    expect(d.outbox.trip(over.id), Trip.waiting);
    await settle();
    line.up = true;
    await d.outbox.send();
    await settle();
    expect(d.outbox.trip(over.id), Trip.arrived);
    final s = (await kept()).single;
    expect(s.ending, Ending.done);
    expect((s.hurt!.move, s.hurt!.degrees), (2, 118));
    expect(s.hurt!.place, Place.shoulder);
  });

  test('pain when nothing was done is a session of its own', () async {
    final d = await desk();
    d.start();
    final over = d.doing!;
    await d.finish();
    await d.hurtAfter(over, const Hurt(1, 0, 0));
    await settle();
    expect((await kept()).single.ending, Ending.hurt);
  });

  test('"can see it" is said only after the clinic’s yes', () async {
    final d = await desk();
    final said = <Trip>[];
    d.addListener(() {
      if (d.doing case final x? when x.over) said.add(d.outbox.trip(x.id));
    });
    line.up = false;
    await doAll(d);
    await d.finish();
    expect(said, isNotEmpty);
    expect(said, isNot(contains(Trip.arrived)));
    await settle();
    expect(d.outbox.trip(d.doing!.id), Trip.waiting);
    line.up = true;
    await d.outbox.send();
    expect(d.outbox.trip(d.doing!.id), Trip.arrived);
  });

  test('a full phone still sends, and says what it can’t keep', () async {
    final full = store = Full();
    final d = await desk();
    await doAll(d);
    full.full = true;
    line.up = false;
    await d.finish(hurt: const Hurt(1, 1, 84));
    final id = d.doing!.id;
    expect(d.outbox.unsafe, isTrue);
    expect(
      tripWords(d.outbox, id, 'Ines', pain: true),
      contains('too full to keep it'),
    );
    await settle();
    line.up = true;
    await d.outbox.send();
    await settle();
    expect((await kept()).single.hurt!.degrees, 84);
    expect(d.outbox.unsafe, isFalse);
  });

  test('closed on a full phone, the movements are still there', () async {
    final full = store = Full();
    final d = await desk();
    await doAll(d);
    full.full = true;
    line.up = false;
    await d.finish();
    close(d);
    // Still full at the next start, and closed once more.
    close(await desk());
    full.full = false;
    line.up = true;
    final again = await desk();
    await settle();
    expect((await kept()).single.id, d.doing!.id);
    expect(await store.read('doing'), isNull);
    expect(again.outbox.waiting, isEmpty);
  });

  test('what a full phone kept goes away when the clinic has it', () async {
    final full = store = Full();
    final d = await desk();
    await doAll(d);
    full.full = true;
    line.up = false;
    await d.finish();
    full.full = false;
    expect(await store.read('doing'), isNotNull);
    line.up = true;
    await d.outbox.send();
    await settle();
    expect(await store.read('doing'), isNull);
    // The next session is not touched by it.
    d.start();
    await d.add(good);
    await settle();
    expect(await store.read('doing'), isNotNull);
  });

  test('a full phone makes room for pain', () async {
    final full = store = Full();
    final d = await desk();
    await doAll(d);
    full
      ..full = true
      ..inTheWay = 'file';
    line.up = false;
    await d.finish(hurt: const Hurt(1, 1, 84));
    expect(d.outbox.unsafe, isFalse);
    close(d);
    line.up = true;
    await desk();
    await settle();
    expect((await kept()).single.hurt!.degrees, 84);
  });

  test('a new session after a full phone', () async {
    final full = store = Full();
    final d = await desk();
    await doAll(d);
    full.full = true;
    line.up = false;
    await d.finish();
    final first = d.doing!.id;
    // The phone has room again.
    full.full = false;
    d.start();
    await settle();
    expect('${await store.read('outbox')}', contains(first));
    // The old one arrives while the new one is going on.
    await d.add(good);
    line.up = true;
    await d.outbox.send();
    await settle();
    expect(await kept(), hasLength(1));
    expect((await store.read('doing') as Map)['id'], d.doing!.id);
  });

  test('silence after a newer answer means nothing', () async {
    final d = await desk();
    final slow = line.late = Completer();
    final old = d.refresh();
    await settle();
    await d.refresh();
    line.up = false;
    slow.complete();
    await old;
    expect(d.stale, isFalse);
  });

  test('a letter that can’t be read does not hide the others', () async {
    final d = await desk();
    line.up = false;
    await doAll(d);
    await d.finish();
    close(d);
    const strange = {'session': 7};
    final box = await store.read('outbox') as List;
    await store.write('outbox', [strange, ...box]);
    line.up = true;
    await desk();
    await settle();
    expect(await kept(), hasLength(1));
    expect(await store.read('outbox'), [strange]);
  });

  test('a slow answer does not cover a newer one', () async {
    final d = await desk();
    await doAll(d);
    await d.finish();
    await settle();
    final slow = line.late = Completer();
    final old = d.refresh();
    await settle();
    await d.hurtAfter(d.doing!, const Hurt(1, 1, 84));
    await settle();
    expect(d.file!.sessions.single.hurt?.degrees, 84);
    slow.complete();
    await old;
    expect(d.file!.sessions.single.hurt?.degrees, 84);
  });

  test('an answer from before does not take away what came after', () async {
    final d = await desk();
    await doAll(d);
    await d.finish();
    await settle();
    final slow = line.late = Completer();
    final old = d.refresh();
    await settle();
    line.only = 'say_hurt';
    await d.hurtAfter(d.doing!, const Hurt(1, 1, 84));
    await settle();
    slow.complete();
    await old;
    expect(d.file!.sessions.single.hurt?.degrees, 84);
  });

  test('a pain that waits is not called received', () async {
    final d = await desk();
    await doAll(d);
    await d.finish();
    await settle();
    expect(d.outbox.trip(d.doing!.id), Trip.arrived);
    line.up = false;
    await d.hurtAfter(d.doing!, const Hurt(1, 1, 84));
    await settle();
    expect(d.outbox.trip(d.doing!.id), Trip.waiting);
  });

  test('nothing goes out before it is written down', () async {
    final slow = store = Full();
    final d = await desk();
    await doAll(d);
    slow.slow = Completer();
    final ending = d.finish();
    await d.outbox.send();
    await settle();
    expect(await kept(), isEmpty);
    expect(d.outbox.trip(d.doing!.id), Trip.sending);
    expect(d.outbox.trip('nobody knows it'), isNot(Trip.arrived));
    slow.slow!.complete();
    await ending;
    await settle();
    expect(await kept(), hasLength(1));
  });

  test('a refused session is not called waiting', () async {
    final d = await desk();
    await doAll(d);
    d.doing!.moves[0]
      ..clear()
      ..add(const Move(60, 2400, MoveKind.full)); // not true
    await d.finish();
    await settle();
    expect(
      tripWords(d.outbox, d.doing!.id, 'Ines'),
      contains('could not be sent'),
    );
  });

  test('after a new code the old phone sends what it kept', () async {
    final d = await desk();
    line.up = false;
    await doAll(d);
    await d.finish(hurt: const Hurt(1, 1, 84));
    await w
        .as('new', anonymous: true)
        .useCode((await u.ines.newCode(u.id)).code);
    line.up = true;
    await d.outbox.send();
    expect(d.outbox.refused.single.refused, Refusal.notYours);
    close(d);
    await u.rosa.useCode((await u.ines.newCode(u.id)).code);
    await desk();
    await settle();
    expect((await kept()).single.hurt!.degrees, 84);
  });

  test('what has arrived stays on the screen without signal', () async {
    final d = await desk();
    await doAll(d);
    line.only = 'finish_session';
    await d.finish();
    await settle();
    expect(d.stale, isTrue);
    expect(d.outbox.waiting, isEmpty);
    expect(d.file!.sessions, hasLength(1));
    // Also after the app was closed.
    close(d);
    final later = await desk();
    expect(later.file!.sessions, hasLength(1));
    line.only = null;
    await later.refresh();
    expect(later.file!.sessions, hasLength(1));
  });

  test('a piece that can’t be read does not hold up the others', () async {
    final d = await desk();
    line.up = false;
    await doAll(d);
    await d.finish();
    close(d);
    await store.write('file', {'id': 7});
    await store.write('doing', {'plan': 'x'});
    line.up = true;
    await desk();
    await settle();
    expect(await kept(), hasLength(1));
  });

  group('reminders', () {
    Future<(Reminder, SlowBell)> bell(PatientDesk d) async {
      final b = SlowBell();
      final r = Reminder(d, store, b);
      addTearDown(r.dispose);
      await r.open();
      return (r, b);
    }

    test('switched off while they are being planned are off', () async {
      final (r, b) = await bell(await desk());
      final on = r.choose(1140);
      await Future<void>.delayed(const Duration(milliseconds: 8));
      await r.choose(null);
      await on;
      await settle();
      expect(b.rings, isEmpty);
    });

    test('that could not be planned are tried again', () async {
      final d = await desk();
      final bell = SlowBell();
      final r = Reminder(d, store, bell);
      await r.open();
      await settle();
      bell.fails = true;
      await r.choose(9 * 60);
      await settle();
      final first = bell.rings.length;
      await d.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(first, 0);
      expect(bell.rings, isNotEmpty);
      r.dispose();
    });

    test('from before are cleared when there is none', () async {
      final d = await desk();
      final b = SlowBell()..rings.add(DateTime(2027));
      final r = Reminder(d, store, b);
      addTearDown(r.dispose);
      await r.open();
      expect(b.rings, isEmpty);
    });

    test('not today when today is done, and never on a replaced phone', () {
      final noon = DateTime.now().copyWith(hour: 12);
      return fakeAsync((a) {
        store = MemoryStore();
        late PatientDesk d;
        late SlowBell b;
        () async {
          final world = _Noon(noon);
          final all = await usual(world, weekdays: [1, 2, 3, 4, 5, 6, 7]);
          line = Line(_Raw(world, 'rosa'));
          d = PatientDesk(
            Clinic(line),
            store,
            await all.rosa.whoAmI() as PatientMe,
            clock: () => noon,
          );
          open.add(d);
          await d.open();
          final (r, slow) = await bell(d);
          b = slow;
          await r.choose(23 * 60);
        }();
        a.elapse(const Duration(seconds: 1));
        bool today() => b.rings.any((t) => t.day == noon.day);
        expect(today(), isTrue);
        unawaited(doAll(d).then((_) => d.finish()));
        a.elapse(const Duration(seconds: 1));
        expect(b.rings, isNotEmpty);
        expect(today(), isFalse);
        d.out = true;
        d.next();
        a.elapse(const Duration(seconds: 1));
        expect(b.rings, isEmpty);
        close(d);
      }, initialTime: noon);
    });
  });

  test('the physio’s list is not covered by an older answer', () async {
    final slow = Line(w.clinic.as('ines'));
    final p = PhysioDesk(Clinic(slow), await u.ines.whoAmI() as PhysioMe);
    await p.refresh();
    final wait = slow.late = Completer();
    final old = p.refresh();
    await settle();
    await p.change((c) => c.addPatient(newId(), 'Noor'));
    expect(p.files, hasLength(2));
    wait.complete();
    await old;
    expect(p.files, hasLength(2));
    p.dispose();
  });

  test('one odd session does not hide the others', () async {
    await u.rosa.finish(sent(u.plan, hurt: const Hurt(1, 1, 84).sent));
    await u.rosa.finish(sent(u.plan));
    final odd = _Changed(w.clinic.as('ines'));
    final p = PhysioDesk(Clinic(odd), await u.ines.whoAmI() as PhysioMe);
    addTearDown(p.dispose);
    odd.change = (files) =>
        (((files[0]! as Map)['sessions']! as List)[0]! as Map)['started'] =
            '0044-03-15T00:00:00+00:00 BC';
    await p.refresh();
    expect(p.files!.single.sessions, hasLength(1));
    expect(p.files!.single.odd, 1);
    // Not even something that is no list at all leads to an endless wait.
    odd.change = (files) => files[0] = 'x';
    await p.refresh();
    expect(p.failed, isTrue);
  });

  test('silence after a newer answer does not worry the physio', () async {
    final slow = Line(w.clinic.as('ines'));
    final p = PhysioDesk(Clinic(slow), await u.ines.whoAmI() as PhysioMe);
    addTearDown(p.dispose);
    final wait = slow.late = Completer();
    final old = p.refresh();
    await settle();
    await p.refresh();
    slow.up = false;
    wait.complete();
    await old;
    expect(p.failed, isFalse);
  });

  test('new pain is on top of the physio’s list', () async {
    final other = newId();
    await u.ines.addPatient(other, 'Aaron');
    final me = await u.ines.whoAmI() as PhysioMe;
    final d = PhysioDesk(u.ines, me);
    addTearDown(d.dispose);
    await d.refresh();
    expect(d.sorted.first.name, 'Aaron');
    await u.rosa.finish(sent(u.plan, hurt: const Hurt(1, 1, 84).sent));
    await d.refresh();
    expect(d.sorted.first.id, u.id);
  });

  test('degrees are rounded to five', () {
    expect(
      [
        for (final d in [82, 83, 87, 88, 0]) five(d),
      ],
      [80, 85, 85, 90, 0],
    );
  });

  group('weeks', () {
    final monday = DateTime.utc(2026, 12, 7);
    Plan plan(int v, DateTime day, List<int> days) => Plan(
      id: '$v',
      version: v,
      weekdays: days,
      note: '',
      day: day,
      items: const [arm],
    );
    Session s(DateTime day, Ending e) => Session(
      id: newId(),
      plan: '1',
      day: day,
      ending: e,
      started: day,
      finished: day,
      items: const [
        DoneItem(arm, [
          good,
          Move(150, 2000, MoveKind.leaning),
          Move(124, 2000, MoveKind.full),
        ]),
      ],
      hurt: e == Ending.hurt ? const Hurt(1, 1, 50) : null,
    );
    final f = PatientFile(
      id: 'x',
      name: 'X',
      connected: true,
      today: addDays(monday, 4),
      plans: [
        plan(1, addDays(monday, -7), [1, 2, 3, 5]),
        plan(2, addDays(monday, 3), [1, 5, 6]),
      ],
      sessions: [
        s(addDays(monday, 2), Ending.hurt),
        s(addDays(monday, 1), Ending.left),
        s(monday, Ending.done),
        s(monday, Ending.done),
      ],
    );

    test('two sessions on one day are one day', () {
      // Mon, Tue, Wed by the first plan, Fri and Sat by the second.
      expect(f.week(monday), (done: 1, asked: 5));
    });
    test('each day has its mark', () {
      expect(
        [for (var i = 0; i < 7; i++) f.mark(addDays(monday, i))],
        [
          DayMark.done,
          DayMark.left,
          DayMark.hurt,
          DayMark.free,
          DayMark.coming,
          DayMark.coming,
          DayMark.free,
        ],
      );
      expect(f.mark(addDays(monday, -7)), DayMark.missed);
      expect(f.mark(addDays(monday, -8)), DayMark.free);
    });
    test('the furthest honest movement of the week', () {
      expect(f.best(arm.exercise, arm.side, monday)!.best, 124);
      expect(f.best(knee.exercise, knee.side, monday), isNull);
    });
    test('reminders: plan days, four weeks, not when today is done', () {
      final now = DateTime(2026, 12, 7, 12); // a Monday
      final p = plan(1, monday, [1, 4]);
      final late = reminders(p, 18 * 60, now, doneToday: false);
      expect(late, hasLength(8));
      expect(late.first, DateTime(2026, 12, 7, 18));
      expect(
        reminders(p, 18 * 60, now, doneToday: true).first,
        DateTime(2026, 12, 10, 18),
      );
      expect(
        reminders(p, 9 * 60, now, doneToday: false).first,
        DateTime(2026, 12, 10, 9),
      );
    });
  });

  group('the demo', () {
    test('is a believable clinic on any day of the week', () async {
      for (var i = 0; i < 7; i++) {
        final now = DateTime(2026, 12, 7 + i, 14, 30);
        final demo = await Demo.open(MemoryStore(), clock: () => now);
        final files = await demo.physioSide.files(DateTime.utc(2000));
        expect(files, hasLength(5));
        PatientFile of(String n) =>
            files.firstWhere((f) => f.name.startsWith(n));
        final rosa = of('Rosa');
        expect(rosa.on(rosa.today), isEmpty);
        expect(rosa.asked(rosa.today), isTrue);
        expect(rosa.sessions.length, greaterThan(12));
        expect(of('Tobias').newHurts, hasLength(1));
        expect(of('Margit').newHurts, isEmpty);
        expect(of('Dev').connected, isFalse);
        final bests = [
          for (var k = -5; k <= -1; k++)
            rosa
                .best(
                  arm.exercise,
                  arm.side,
                  addDays(mondayOf(rosa.today), k * 7),
                )!
                .best,
        ];
        expect(bests.last - bests.first, greaterThan(40), reason: '$bests');
      }
    });
    test('is still there after closing, and can start again', () async {
      final s = MemoryStore();
      final demo = await Demo.open(s);
      await demo.physioSide.addPatient(newId(), 'New one');
      await Future<void>.delayed(Duration.zero);
      final again = await Demo.open(s);
      expect(await again.physioSide.files(DateTime.utc(2000)), hasLength(6));
      await again.startAgain();
      final third = await Demo.open(s);
      expect(await third.physioSide.files(DateTime.utc(2000)), hasLength(5));
    });
  });
}
