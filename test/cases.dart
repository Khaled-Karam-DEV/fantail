import 'package:fantail/data/clinic.dart';
import 'package:fantail/data/models.dart';
import 'package:fantail/data/wire.dart';
import 'package:fantail/motion/body.dart';
import 'package:fantail/motion/exercises.dart';
import 'package:flutter_test/flutter_test.dart';

/// A fresh, empty clinic to try things on.
abstract interface class World {
  /// The door for one signed-in person. The same name is the same person.
  Clinic as(String who, {bool anonymous = false});

  /// Lets time pass for everything that is there.
  Future<void> later(Duration d);

  /// What a right clock shows there.
  DateTime get now;
}

const arm = PlanItem(Exercise.arm, Side.right, 2, 120);
const knee = PlanItem(Exercise.knee, Side.left, 1, 75);

List<Object> full(int peak, [int ms = 2400]) => [peak, ms, 'full'];

/// What a phone sends for [plan].
Json sent(
  String plan, {
  String? id,
  List<List<Object>>? items,
  Json? hurt,
  DateTime? started,
  DateTime? finished,
}) => {
  'id': id ?? newId(),
  'plan': plan,
  'started': (started ?? DateTime.now().toUtc()).toIso8601String(),
  'finished': (finished ?? started ?? DateTime.now().toUtc()).toIso8601String(),
  'items':
      items ??
      [
        [full(121), full(118)],
        [full(76)],
      ],
  'hurt': hurt,
};

Matcher refuses(Refusal why) =>
    throwsA(isA<Refused>().having((r) => r.why, 'why', why));

Future<String> addPatient(Clinic physio, [String name = 'Rosa']) async {
  final id = newId();
  await physio.addPatient(id, name);
  return id;
}

Future<String> sendPlan(
  Clinic physio,
  String patient, {
  int base = 0,
  List<PlanItem> items = const [arm, knee],
  List<int> weekdays = const [1, 3, 5],
  String note = '',
}) async {
  final id = newId();
  await physio.sendPlan(
    patient,
    id: id,
    base: base,
    weekdays: weekdays,
    note: note,
    items: items,
  );
  return id;
}

/// Ines with Rosa, connected and with a plan.
Future<({Clinic ines, Clinic rosa, String id, String plan})> usual(
  World w, {
  List<int> weekdays = const [1, 3, 5],
}) async {
  final ines = w.as('ines');
  await ines.openClinic('Ines Calloway', 'Millrace Physio', 'UTC');
  final id = await addPatient(ines);
  final rosa = w.as('rosa', anonymous: true);
  await rosa.useCode((await ines.newCode(id)).code);
  return (
    ines: ines,
    rosa: rosa,
    id: id,
    plan: await sendPlan(ines, id, weekdays: weekdays),
  );
}

/// The demo and the database must answer every one of these the same way.
void cases(Future<World> Function() fresh) {
  late World w;
  setUp(() async => w = await fresh());

  test('who somebody is', () async {
    final u = await usual(w);
    expect(await w.as('nobody').whoAmI(), isA<Stranger>());
    expect(
      await u.ines.whoAmI(),
      isA<PhysioMe>().having((p) => p.clinic, 'clinic', 'Millrace Physio'),
    );
    expect(
      await u.rosa.whoAmI(),
      isA<PatientMe>()
          .having((p) => p.id, 'id', u.id)
          .having((p) => p.physio, 'physio', 'Ines Calloway'),
    );
  });

  group('codes', () {
    test('work once, however they are typed', () async {
      final u = await usual(w);
      final code = (await u.ines.newCode(u.id)).code;
      expect(code, matches(RegExp(r'^[0-9A-HJKMNP-TV-Z]{10}$')));
      final typed =
          ' ${code.substring(0, 5).toLowerCase()}-'
          '${code.substring(5).replaceAll('0', 'o').replaceAll('1', 'l')} ';
      final phone = w.as('new phone', anonymous: true);
      await phone.useCode(typed);
      expect(await phone.whoAmI(), isA<PatientMe>());
      expect(
        () => w.as('other', anonymous: true).useCode(code),
        refuses(Refusal.wrong),
      );
    });
    test('a newer code replaces the older one', () async {
      final u = await usual(w);
      final old = (await u.ines.newCode(u.id)).code;
      await u.ines.newCode(u.id);
      await expectLater(
        w.as('x', anonymous: true).useCode(old),
        refuses(Refusal.wrong),
      );
    });
    test('are too old after seven days', () async {
      final u = await usual(w);
      final code = (await u.ines.newCode(u.id)).code;
      await w.later(const Duration(days: 6, hours: 23));
      final late = (await u.ines.newCode(await addPatient(u.ines))).code;
      await w.later(const Duration(hours: 2));
      await expectLater(
        w.as('x', anonymous: true).useCode(code),
        refuses(Refusal.expired),
      );
      await w.as('y', anonymous: true).useCode(late);
    });
    test('five wrong ones: wait a quarter of an hour', () async {
      final u = await usual(w);
      final code = (await u.ines.newCode(u.id)).code;
      final x = w.as('x', anonymous: true);
      for (var i = 0; i < 5; i++) {
        await expectLater(x.useCode('WRONG0000$i'), refuses(Refusal.wrong));
      }
      await expectLater(x.useCode(code), refuses(Refusal.wait));
      await w.later(const Duration(minutes: 16));
      await x.useCode(code);
    });
    test('a new phone takes over, and the old one is out', () async {
      final u = await usual(w);
      final old = sent(u.plan);
      final phone = w.as('new phone', anonymous: true);
      await phone.useCode((await u.ines.newCode(u.id)).code);
      expect(await u.rosa.whoAmI(), isA<Stranger>());
      await expectLater(u.rosa.finish(old), refuses(Refusal.notYours));
      await expectLater(u.rosa.file(u.id), refuses(Refusal.notYours));
      await phone.finish(sent(u.plan));
    });
    test('a patient does not open a clinic', () async {
      final u = await usual(w);
      final tom = w.as('tom');
      await tom.useCode((await u.ines.newCode(u.id)).code);
      await expectLater(
        tom.openClinic('Tom', 'Toms', 'UTC'),
        refuses(Refusal.isPatient),
      );
    });
    test('a physio keeps their own place', () async {
      final u = await usual(w);
      final code = (await u.ines.newCode(u.id)).code;
      await expectLater(u.ines.useCode(code), refuses(Refusal.isPhysio));
      expect(await u.rosa.whoAmI(), isA<PatientMe>());
    });
    test('a phone belongs to one patient', () async {
      final u = await usual(w);
      final other = await addPatient(u.ines, 'Tobias');
      final code = (await u.ines.newCode(other)).code;
      await expectLater(u.rosa.useCode(code), refuses(Refusal.isPatient));
    });
  });

  group('plans', () {
    test('a change is a new version, and the old one stays', () async {
      final u = await usual(w);
      await sendPlan(
        u.ines,
        u.id,
        base: 1,
        items: [knee],
        weekdays: [7, 2, 2],
        note: ' Slowly ',
      );
      final f = await u.rosa.file(u.id);
      expect(f.plans.map((p) => p.version), [1, 2]);
      expect(f.plans.first.items, hasLength(2));
      expect(f.plan!.weekdays, [2, 7]);
      expect(f.plan!.note, 'Slowly');
      expect(f.plan!.items.single.goal, 75);
    });
    test('a form opened before a change is refused', () async {
      final u = await usual(w);
      await expectLater(sendPlan(u.ines, u.id), refuses(Refusal.changed));
      expect((await u.ines.file(u.id)).plans, hasLength(1));
    });
    test('the same id with another goal is not taken for sent', () async {
      final u = await usual(w);
      final id = newId();
      Future<void> send(PlanItem item) => u.ines.sendPlan(
        u.id,
        id: id,
        base: 1,
        weekdays: [1],
        note: '',
        items: [item],
      );
      await send(const PlanItem(Exercise.arm, Side.right, 5, 150));
      await expectLater(
        send(const PlanItem(Exercise.arm, Side.right, 5, 60)),
        refuses(Refusal.different),
      );
      expect((await u.ines.file(u.id)).plan!.items.single.goal, 150);
    });
    test('two hundred patients, and not one more', () async {
      final u = await usual(w);
      for (var i = 1; i < 200; i++) {
        await u.ines.addPatient(newId(), 'Patient $i');
      }
      await expectLater(
        u.ines.addPatient(newId(), 'One more'),
        refuses(Refusal.full),
      );
      expect(await u.ines.files(DateTime.utc(2000)), hasLength(200));
    });
    test('a name corrected before the second try is the name', () async {
      final u = await usual(w);
      await u.ines.addPatient(u.id, 'Rosalind');
      expect((await u.ines.file(u.id)).name, 'Rosalind');
    });
    test('sending the same form twice is one version', () async {
      final u = await usual(w);
      final id = newId();
      for (var i = 0; i < 2; i++) {
        await u.ines.sendPlan(
          u.id,
          id: id,
          base: 1,
          weekdays: [1],
          note: '',
          items: [arm],
        );
      }
      expect((await u.ines.file(u.id)).plans, hasLength(2));
    });
    for (final (name, items, days, note) in [
      ('no exercise', <PlanItem>[], [1], ''),
      ('seven exercises', List.filled(7, arm), [1], ''),
      ('no day', [arm], <int>[], ''),
      ('an eighth day', [arm], [8], ''),
      (
        'a goal too far',
        [const PlanItem(Exercise.leg, Side.left, 5, 51)],
        [1],
        '',
      ),
      (
        'a goal too near',
        [const PlanItem(Exercise.arm, Side.left, 5, 44)],
        [1],
        '',
      ),
      (
        'no repetitions',
        [const PlanItem(Exercise.arm, Side.left, 0, 90)],
        [1],
        '',
      ),
      (
        '31 repetitions',
        [const PlanItem(Exercise.arm, Side.left, 31, 90)],
        [1],
        '',
      ),
      ('a long note', [arm], [1], 'x' * 201),
    ]) {
      test('refuses $name', () async {
        final u = await usual(w);
        await expectLater(
          sendPlan(
            u.ines,
            u.id,
            base: 1,
            items: items,
            weekdays: days,
            note: note,
          ),
          refuses(Refusal.bad),
        );
        expect((await u.ines.file(u.id)).plans, hasLength(1));
      });
    }
  });

  group('a finished session', () {
    test('is kept with what was asked and what was done', () async {
      final u = await usual(w);
      await u.rosa.finish(
        sent(
          u.plan,
          items: [
            [
              full(119),
              [80, 900, 'short'],
              full(131),
            ],
            [full(70)],
          ],
        ),
      );
      final s = (await u.ines.file(u.id)).sessions.single;
      expect(s.ending, Ending.done);
      expect(s.items.first.counted, 2);
      expect(s.items.first.best, 131);
      expect(s.items.first.moves.map((m) => m.peak), [119, 80, 131]);
      expect(s.items.last.asked.goal, 75);
      expect(s.hurt, isNull);
    });
    test('sent twice is one, sent differently is refused', () async {
      final u = await usual(w);
      final s = sent(u.plan);
      await u.rosa.finish(s);
      await u.rosa.finish(s);
      await expectLater(
        u.rosa.finish({
          ...s,
          'items': [
            [full(121), full(119)],
            [full(76)],
          ],
        }),
        refuses(Refusal.different),
      );
      expect((await u.ines.file(u.id)).sessions, hasLength(1));
    });
    test('somebody else cannot use its id', () async {
      final u = await usual(w);
      final s = sent(u.plan);
      await u.rosa.finish(s);
      final id = await addPatient(u.ines, 'Tobias');
      final tobias = w.as('tobias', anonymous: true);
      await tobias.useCode((await u.ines.newCode(id)).code);
      final plan = await sendPlan(u.ines, id);
      await expectLater(
        tobias.finish({...s, 'plan': plan}),
        refuses(Refusal.different),
      );
    });
    test('stays as it was when the plan changes', () async {
      final u = await usual(w);
      await u.rosa.finish(sent(u.plan));
      await sendPlan(u.ines, u.id, base: 1, items: [knee]);
      // Also one that waited for signal while the plan changed.
      await u.rosa.finish(sent(u.plan));
      final f = await u.ines.file(u.id);
      expect(f.sessions, hasLength(2));
      for (final s in f.sessions) {
        expect(s.items.map((i) => i.asked.goal), [120, 75]);
        expect(s.ending, Ending.done);
      }
    });
    test('too few is "left", pain is "hurt", even when all was done', () async {
      final u = await usual(w);
      await u.rosa.finish(
        sent(
          u.plan,
          items: [
            [full(121)],
            [],
          ],
        ),
      );
      await u.rosa.finish(
        sent(u.plan, hurt: {'position': 2, 'move': 1, 'degrees': 61}),
      );
      final f = await u.ines.file(u.id);
      expect(f.sessions.map((s) => s.ending).toSet(), {
        Ending.left,
        Ending.hurt,
      });
      expect(f.newHurts.single.hurt!.degrees, 61);
    });
    test('pain before the first movement is kept', () async {
      final u = await usual(w);
      await u.rosa.finish(
        sent(
          u.plan,
          items: [[], []],
          hurt: {'position': 1, 'move': 0, 'degrees': 0},
        ),
      );
      expect((await u.ines.file(u.id)).newHurts, hasLength(1));
    });
    for (final (name, items, hurt) in <(String, List<List<Object>>, Json?)>[
      (
        'a half movement that says full',
        [
          [full(114)],
          [],
        ],
        null,
      ),
      (
        'a full movement in no time',
        [
          [full(121, 849)],
          [],
        ],
        null,
      ),
      (
        'more than was asked',
        [
          [full(121), full(121), full(121)],
          [],
        ],
        null,
      ),
      ('nothing at all', [[], []], null),
      (
        'an exercise too few',
        [
          [full(121)],
        ],
        null,
      ),
      (
        'a movement nobody knows',
        [
          [
            [90, 2000, 'super'],
          ],
          [],
        ],
        null,
      ),
      (
        '200 degrees',
        [
          [full(200)],
          [],
        ],
        null,
      ),
      (
        'broken movements',
        [
          ['x', full(121)],
          [],
        ],
        null,
      ),
      (
        '301 movements',
        [
          List.filled(301, const [60, 1200, 'short']),
          [],
        ],
        null,
      ),
      (
        'pain in an exercise that is not there',
        [
          [full(121)],
          [],
        ],
        {'position': 3, 'move': 1, 'degrees': 9},
      ),
      (
        'pain in a movement that is not there',
        [
          [full(121)],
          [],
        ],
        {'position': 1, 'move': 3, 'degrees': 9},
      ),
    ]) {
      test('refuses $name', () async {
        final u = await usual(w);
        await expectLater(
          u.rosa.finish(sent(u.plan, items: items, hurt: hurt)),
          refuses(Refusal.bad),
        );
        expect((await u.ines.file(u.id)).sessions, isEmpty);
      });
    }
    test('takes thirty in a day, the rest later, and pain always', () async {
      final u = await usual(w);
      final first = sent(u.plan);
      await u.rosa.finish(first);
      for (var i = 1; i < 30; i++) {
        await u.rosa.finish(sent(u.plan));
      }
      final late = sent(u.plan);
      await expectLater(u.rosa.finish(late), refuses(Refusal.later));
      // One whose answer got lost is still known, and pain still arrives.
      await u.rosa.finish(first);
      await u.rosa.finish(
        sent(u.plan, hurt: {'position': 1, 'move': 1, 'degrees': 84}),
      );
      await w.later(const Duration(hours: 25));
      await u.rosa.finish(late);
      expect((await u.ines.file(u.id)).sessions, hasLength(32));
    });
    test('even with pain sixty in a day are enough', () async {
      final u = await usual(w);
      Json pain() =>
          sent(u.plan, hurt: {'position': 1, 'move': 1, 'degrees': 84});
      for (var i = 0; i < 60; i++) {
        await u.rosa.finish(pain());
      }
      await expectLater(u.rosa.finish(pain()), refuses(Refusal.later));
    });
    for (final (name, wrong) in <(String, Json)>[
      (
        'degrees as text',
        {
          'items': [
            [
              ['121', 2400, 'full'],
            ],
            <Object>[],
          ],
        },
      ),
      (
        'milliseconds as text',
        {
          'items': [
            [
              [121, '2400', 'full'],
            ],
            <Object>[],
          ],
        },
      ),
      (
        'a movement of more than an hour',
        {
          'items': [
            [full(121, 3600001)],
            <Object>[],
          ],
        },
      ),
      (
        'a pain in text',
        {
          'hurt': {'position': '1', 'move': 1, 'degrees': 84},
        },
      ),
      ('a start before all phones', {'started': '1969-12-31T23:59:59Z'}),
      ('a start before year one', {'started': '0044-03-15T00:00:00Z BC'}),
      ('an end in 2200', {'finished': '2200-01-01T00:00:00Z'}),
      ('an end that never comes', {'finished': 'infinity'}),
    ]) {
      test('refuses $name', () async {
        final u = await usual(w);
        await expectLater(
          u.rosa.finish({...sent(u.plan), ...wrong}),
          refuses(Refusal.bad),
        );
        expect((await u.ines.file(u.id)).sessions, isEmpty);
      });
    }
    test('that ends before it starts is refused', () async {
      final u = await usual(w);
      final now = DateTime.now().toUtc();
      await expectLater(
        u.rosa.finish(
          sent(
            u.plan,
            started: now,
            finished: now.subtract(const Duration(minutes: 1)),
          ),
        ),
        refuses(Refusal.bad),
      );
    });
    test('has a day that a wrong clock cannot move', () async {
      final u = await usual(w);
      await w.later(const Duration(days: 3));
      final now = DateTime.now().toUtc();
      for (final d in [const Duration(days: 400), const Duration(days: -400)]) {
        await u.rosa.finish(sent(u.plan, started: now.add(d)));
      }
      final f = await u.ines.file(u.id);
      expect(f.sessions.map((s) => s.day).toSet(), {f.today, f.plan!.day});
      expect(f.today.difference(f.plan!.day).inDays, 3);
    });
  });

  group('pain', () {
    test('gets its place once, and is seen by the physio', () async {
      final u = await usual(w);
      final s = sent(u.plan, hurt: {'position': 1, 'move': 1, 'degrees': 84});
      final id = s['id']! as String;
      await u.rosa.finish(s);
      await u.rosa.sayWhere(id, Place.shoulder);
      await u.rosa.sayWhere(id, Place.shoulder);
      await expectLater(
        u.rosa.sayWhere(id, Place.neck),
        refuses(Refusal.different),
      );
      await expectLater(
        u.ines.sayWhere(id, Place.neck),
        refuses(Refusal.notYours),
      );
      await expectLater(u.rosa.sawHurt(id), refuses(Refusal.notYours));
      await u.ines.sawHurt(id);
      final f = await u.ines.file(u.id);
      expect(f.newHurts, isEmpty);
      expect(f.sessions.single.hurt!.place, Place.shoulder);
      // The session itself can still arrive a second time.
      await u.rosa.finish(s);
    });
    test('can be told after the end, once', () async {
      final u = await usual(w);
      final s = sent(u.plan);
      final id = s['id']! as String;
      const hurt = Hurt(1, 2, 118);
      await expectLater(u.rosa.sayHurt(id, hurt), refuses(Refusal.notYours));
      await u.rosa.finish(s);
      for (final no in [const Hurt(3, 0, 0), const Hurt(1, 9, 90)]) {
        await expectLater(u.rosa.sayHurt(id, no), refuses(Refusal.bad));
      }
      await expectLater(u.ines.sayHurt(id, hurt), refuses(Refusal.notYours));
      await u.rosa.sayHurt(id, hurt);
      await u.rosa.sayHurt(id, hurt);
      await expectLater(
        u.rosa.sayHurt(id, const Hurt(1, 1, 118)),
        refuses(Refusal.different),
      );
      await u.rosa.sayWhere(id, Place.shoulder);
      final f = await u.ines.file(u.id);
      // What was done stays what it was.
      expect(f.newHurts.single.ending, Ending.done);
      expect(f.newHurts.single.hurt!.toJson(), {
        'position': 1,
        'move': 2,
        'degrees': 118,
        'place': 'shoulder',
        'seen': false,
      });
      await u.rosa.finish(s);
    });
    test('a place needs a pain', () async {
      final u = await usual(w);
      final s = sent(u.plan);
      await u.rosa.finish(s);
      await expectLater(
        u.rosa.sayWhere(s['id']! as String, Place.hip),
        refuses(Refusal.notYours),
      );
    });
  });

  group('nobody reaches somebody else', () {
    test('another physio', () async {
      final u = await usual(w);
      final s = sent(u.plan, hurt: {'position': 1, 'move': 1, 'degrees': 84});
      await u.rosa.finish(s);
      final max = w.as('max');
      await max.openClinic('Max', 'Elsewhere', 'UTC');
      expect(await max.files(DateTime.utc(2000)), isEmpty);
      for (final attempt in [
        () => max.file(u.id),
        () => max.newCode(u.id),
        () => max.sawHurt(s['id']! as String),
        () => max.forgetPatient(u.id),
        () => sendPlan(max, u.id, base: 1),
        () => max.addPatient(u.id, 'Mine now'),
      ]) {
        await expectLater(attempt(), refuses(Refusal.notYours));
      }
      expect((await u.ines.file(u.id)).name, 'Rosa');
    });
    test('another patient, and a stranger', () async {
      final u = await usual(w);
      final id = await addPatient(u.ines, 'Tobias');
      final tobias = w.as('tobias', anonymous: true);
      await tobias.useCode((await u.ines.newCode(id)).code);
      for (final who in [tobias, w.as('stranger', anonymous: true)]) {
        for (final attempt in [
          () => who.file(u.id),
          () => who.finish(sent(u.plan)),
          () => who.newCode(u.id),
          () => who.forgetPatient(u.id),
          () => sendPlan(who, u.id, base: 1),
          () => addPatient(who),
        ]) {
          await expectLater(attempt(), refuses(Refusal.notYours));
        }
        expect(await who.files(DateTime.utc(2000)), isEmpty);
      }
    });
    test('a phone without a real account cannot open a clinic', () async {
      await expectLater(
        w.as('x', anonymous: true).openClinic('X', 'Y', 'UTC'),
        refuses(Refusal.notYours),
      );
      final u = await usual(w);
      expect(await u.rosa.whoAmI(), isA<PatientMe>());
    });
  });

  test('names: trimmed, not empty, at most 60 letters', () async {
    final u = await usual(w);
    await u.ines.addPatient(newId(), '  Åsa 💃  ');
    await addPatient(u.ines, 'x' * 60);
    for (final bad in ['', '   ', 'x' * 61]) {
      await expectLater(addPatient(u.ines, bad), refuses(Refusal.bad));
    }
    final names = [
      for (final f in await u.ines.files(DateTime.utc(2000))) f.name,
    ];
    expect(names, containsAll(['Rosa', 'Åsa 💃', 'x' * 60]));
  });

  test('files hold only the sessions since a day', () async {
    final u = await usual(w);
    await u.rosa.finish(sent(u.plan));
    await w.later(const Duration(days: 10));
    await u.rosa.finish(sent(u.plan, started: w.now));
    final today = (await u.ines.file(u.id)).today;
    final f = await u.ines.files(today.subtract(const Duration(days: 5)));
    expect(f.single.sessions, hasLength(1));
    expect((await u.ines.file(u.id)).sessions, hasLength(2));
  });

  test('forgetting a patient takes everything, and the phone is out', () async {
    final u = await usual(w);
    await u.rosa.finish(
      sent(u.plan, hurt: {'position': 1, 'move': 1, 'degrees': 84}),
    );
    await u.ines.newCode(u.id);
    await u.ines.forgetPatient(u.id);
    expect(await u.rosa.whoAmI(), isA<Stranger>());
    expect(await u.ines.files(DateTime.utc(2000)), isEmpty);
    await expectLater(u.rosa.finish(sent(u.plan)), refuses(Refusal.notYours));
  });
}
