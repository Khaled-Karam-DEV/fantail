import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:fantail/app/demo.dart';
import 'package:fantail/app/doing.dart';
import 'package:fantail/app/patient_desk.dart';
import 'package:fantail/app/store.dart';
import 'package:fantail/app/weeks.dart';
import 'package:fantail/data/clinic.dart';
import 'package:fantail/data/models.dart';
import 'package:fantail/data/wire.dart';
import 'package:fantail/motion/counter.dart';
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
  final asked = <String>[];

  @override
  Future<Object?> call(String name, Json args) async {
    asked.add(name);
    if (!up) throw const NoAnswer();
    final a = await wire.call(name, args);
    if (loseAnswers) throw const NoAnswer();
    return a;
  }
}

class _Raw implements Wire {
  _Raw(this.world, this.who);
  final DemoWorld world;
  final String who;
  @override
  Future<Object?> call(String name, Json args) =>
      world.clinic.as(who, anonymous: true).call(name, args);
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
    await d.finish(hurtAt: 61);
    await d.sayWhere(d.doing!.id, Place.knee);
    expect(await kept(), isEmpty);
    expect(d.outbox.sessionsWaiting, 1);
    final shown = d.file!.sessions.single;
    expect(shown.ending, Ending.hurt);
    expect(shown.hurt!.place, Place.knee);
    expect(d.arrived(shown.id), isFalse);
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
    expect(later.arrived(s.id), isTrue);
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
    await Future.wait([d.finish(hurtAt: 30), d.finish(hurtAt: 90), d.finish()]);
    await settle();
    expect((await kept()).single.hurt!.degrees, 30);
  });

  test('nothing done and no pain is no session, pain alone is one', () async {
    final d = await desk();
    d.start();
    await d.finish();
    expect(d.doing, isNull);
    d.start();
    await d.finish(hurtAt: 0);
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

  test('broken pieces on the device are an empty start, not a crash', () async {
    store.data['file'] = '{nonsense';
    final d = await desk();
    expect(d.file, isNotNull);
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
      hurt: e == Ending.hurt ? const Hurt(1, 50) : null,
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
