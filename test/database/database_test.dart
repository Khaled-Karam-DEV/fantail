@Tags(['database'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:fantail/data/clinic.dart';
import 'package:fantail/data/models.dart';
import 'package:fantail/data/wire.dart';
import 'package:fantail/motion/exercises.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:postgres/postgres.dart';

import '../cases.dart';

final _server = Endpoint(
  host: '127.0.0.1',
  port: int.parse(Platform.environment['FANTAIL_DB_PORT'] ?? '47632'),
  database: 'postgres',
  username: 'postgres',
  password: 'postgres',
);
const _plain = ConnectionSettings(sslMode: SslMode.disable);

/// Speaks to a real Postgres the way Supabase does: as the role
/// `authenticated`, with the person in the claims.
class PgWire implements Wire {
  PgWire(this.db, this.user, this.anonymous);

  final Connection db;
  final String user;
  final bool anonymous;

  static const _types = {
    'p': 'jsonb',
    'p_hurt': 'jsonb',
    'p_items': 'jsonb',
    'p_weekdays': 'int[]',
    'p_base': 'int',
    'p_since': 'date',
    'p_id': 'uuid',
    'p_patient': 'uuid',
    'p_session': 'uuid',
  };

  @override
  Future<Object?> call(String name, Json args) =>
      db.runTx((t) => ask(t, name, args));

  /// The same inside a transaction that goes on.
  Future<Object?> ask(TxSession t, String name, Json args) async {
    await t.execute(
      Sql.named("select set_config('request.jwt.claims', @c, true)"),
      parameters: {
        'c': jsonEncode({'sub': user, 'is_anonymous': anonymous}),
      },
    );
    await t.execute('set local role authenticated');
    final list = [
      for (final k in args.keys)
        '$k => cast(@$k:text as ${_types[k] ?? 'text'})',
    ].join(', ');
    final r = await t.execute(
      Sql.named('select public.$name($list)::text'),
      parameters: {
        for (final MapEntry(:key, :value) in args.entries)
          key: switch (value) {
            final List<Object?> l when _types[key] == 'int[]' =>
              '{${l.join(',')}}',
            final Map<Object?, Object?> m => jsonEncode(m),
            final List<Object?> l => jsonEncode(l),
            _ => value?.toString(),
          },
      },
    );
    final text = r.single.single as String?;
    return text == null ? null : jsonDecode(text);
  }
}

class PgWorld implements World {
  PgWorld(this.db);

  final Connection db;
  final _people = <String, String>{};

  @override
  DateTime get now => DateTime.now().toUtc();

  String id(String who) => _people.putIfAbsent(who, newId);

  Future<void> signUp(String who) => db.execute(
    Sql.named(
      'insert into auth.users values (@id:uuid) on conflict do nothing',
    ),
    parameters: {'id': id(who)},
  );

  @override
  Clinic as(String who, {bool anonymous = false}) =>
      Clinic(_SignedUp(this, who, PgWire(db, id(who), anonymous)));

  @override
  Future<void> later(Duration d) => db.runTx((t) async {
    // Moves what is there into the past, around the triggers.
    await t.execute('set local session_replication_role = replica');
    final s = "interval '${d.inSeconds} seconds'";
    for (final sql in [
      'update codes set until = until - $s',
      'update wrong_tries set at = at - $s',
      "update plans set sent_at = sent_at - $s, day = ((sent_at - $s) at time zone 'UTC')::date",
      'update sessions set received_at = received_at - $s, day = day - ${d.inDays}',
    ]) {
      await t.execute(sql);
    }
  });
}

class _SignedUp implements Wire {
  _SignedUp(this.world, this.who, this.wire);
  final PgWorld world;
  final String who;
  final PgWire wire;

  @override
  Future<Object?> call(String name, Json args) async {
    await world.signUp(who);
    return wire.call(name, args);
  }
}

void main() {
  late Connection db;

  Future<PgWorld> fresh() async {
    await db.runTx((t) async {
      await t.execute('set local session_replication_role = replica');
      for (final table in [
        'hurts', 'session_items', 'sessions', 'plan_items', 'plans', //
        'codes', 'wrong_tries', 'patients', 'physios', 'auth.users',
      ]) {
        await t.execute('delete from $table');
      }
    });
    return PgWorld(db);
  }

  setUpAll(() async {
    db = await Connection.open(_server, settings: _plain);
    // Everything from zero, with every migration, each time.
    await db.execute(
      'drop schema if exists app cascade; drop schema public cascade; '
      'create schema public; drop schema if exists auth cascade; '
      'drop role if exists anon; drop role if exists authenticated;',
      queryMode: QueryMode.simple,
    );
    final files = Directory('supabase/migrations').listSync().cast<File>()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in [File('test/database/stand_in.sql'), ...files]) {
      await db.execute(f.readAsStringSync(), queryMode: QueryMode.simple);
    }
  });
  tearDownAll(() => db.close());

  group('the database', () => cases(fresh));

  test('knows the same exercises and limits as the app', () async {
    final rows = await db.execute('select * from exercise_rules');
    expect(
      {for (final r in rows) r[0]: r.sublist(1)},
      {
        for (final e in Exercise.values)
          e.name: [e.goals.from, e.goals.to, e.tolerance],
      },
    );
  });

  test(
    'every table is closed, and only the agreed functions are open',
    () async {
      final open = await db.execute('''
      select relname from pg_class where relnamespace = 'public'::regnamespace
        and relkind = 'r' and not relrowsecurity''');
      expect(open, isEmpty);
      final rights = await db.execute('''
      select grantee, table_name, privilege_type
        from information_schema.role_table_grants
       where table_schema = 'public' and grantee in ('anon', 'authenticated', 'PUBLIC')
         and not (grantee = 'authenticated' and privilege_type = 'SELECT')''');
      expect(rights, isEmpty);
      final functions = await db.execute('''
      select p.proname, r.rolname from pg_proc p cross join pg_roles r
       where p.pronamespace in ('public'::regnamespace, 'app'::regnamespace)
         and r.rolname in ('anon', 'authenticated')
         and has_function_privilege(r.oid, p.oid, 'execute')''');
      expect(
        {for (final f in functions) '${f[1]} ${f[0]}'},
        {
          for (final f in [
            'readable', 'my_physio', 'who', 'patient_file', 'patient_files', //
            'open_clinic', 'add_patient', 'new_code', 'use_code', 'send_plan',
            'finish_session',
            'say_hurt',
            'say_where',
            'saw_hurt',
            'forget_patient',
          ])
            'authenticated $f',
        },
      );
      // Also one that somebody adds later, until it is granted.
      for (final schema in ['public', 'app']) {
        await db.execute(
          'create function $schema.added_later() returns int language sql as '
          r"$$select 1$$",
        );
        final later = await db.execute(
          '''
        select r.rolname from pg_roles r
         where r.rolname in ('anon', 'authenticated')
           and has_function_privilege(r.oid, '$schema.added_later()', 'execute')''',
        );
        await db.execute('drop function $schema.added_later()');
        expect(later, isEmpty, reason: schema);
      }
      final paths = await db.execute('''
      select proname from pg_proc
       where pronamespace in ('public'::regnamespace, 'app'::regnamespace)
         and not coalesce(proconfig::text like '%search_path=%', false)''');
      expect(paths, isEmpty);
    },
  );

  Future<Object?> asUser(String id, String sql) => db.runTx((t) async {
    await t.execute(
      Sql.named("select set_config('request.jwt.claims', @c, true)"),
      parameters: {
        'c': jsonEncode({'sub': id}),
      },
    );
    await t.execute('set local role authenticated');
    return [...await t.execute(sql)];
  });

  test('reading tables directly shows only what is yours', () async {
    final w = await fresh();
    final u = await usual(w);
    await u.rosa.finish(
      sent(u.plan, hurt: {'position': 1, 'move': 1, 'degrees': 84}),
    );
    await w.signUp('stranger');
    const tables = [
      'physios', 'plans', 'plan_items', 'sessions', 'session_items', 'hurts', //
    ];
    for (final t in tables) {
      expect(await asUser(w.id('ines'), 'select * from $t'), isNotEmpty);
      expect(await asUser(w.id('rosa'), 'select * from $t'), isNotEmpty);
      expect(
        await asUser(w.id('stranger'), 'select * from $t'),
        isEmpty,
        reason: t,
      );
    }
    expect(await asUser(w.id('stranger'), 'select id from patients'), isEmpty);
    for (final sql in [
      'select user_id from patients',
      'select * from codes',
      'select * from wrong_tries',
      "update patients set name = 'x'",
      'delete from sessions',
      "insert into physios values (auth.uid(), 'x', 'y', 'UTC')",
    ]) {
      await expectLater(
        asUser(w.id('ines'), sql),
        throwsA(isA<ServerException>().having((e) => e.code, 'code', '42501')),
        reason: sql,
      );
    }
  });

  test('not even the owner changes what is finished', () async {
    final w = await fresh();
    final u = await usual(w);
    final hurt = newId();
    await u.rosa.finish(
      sent(u.plan, id: hurt, hurt: {'position': 1, 'move': 1, 'degrees': 84}),
    );
    await u.rosa.sayWhere(hurt, Place.shoulder);
    await u.ines.sawHurt(hurt);
    for (final sql in [
      'update sessions set day = day - 1',
      "update sessions set ending = 'done'",
      'update session_items set goal = 10',
      "update session_items set moves = '[]'",
      'update plan_items set goal = 60',
      "update plans set note = 'x'",
      'update hurts set degrees = 1',
      "update hurts set place = 'neck'",
      'update hurts set place = null',
      'update hurts set seen_at = now()',
      'update hurts set seen_at = null',
      'delete from sessions',
      'delete from session_items',
      'delete from hurts',
      'delete from plan_items',
      'delete from plans',
      'truncate sessions cascade',
    ]) {
      await expectLater(
        db.execute(sql),
        throwsA(
          isA<ServerException>().having(
            (e) => e.message,
            'message',
            contains('never changed'),
          ),
        ),
        reason: sql,
      );
    }
  });

  test('forgetting one patient opens the door for them alone', () async {
    final w = await fresh();
    final u = await usual(w);
    final other = await addPatient(u.ines, 'Tobias');
    await u.rosa.finish(sent(u.plan));
    await expectLater(
      db.runTx((t) async {
        await PgWire(
          db,
          w.id('ines'),
          false,
        ).ask(t, 'forget_patient', {'p_patient': other});
        await t.execute('reset role');
        await t.execute('delete from session_items');
      }),
      throwsA(
        isA<ServerException>().having(
          (e) => e.message,
          'message',
          contains('never changed'),
        ),
      ),
    );
  });

  test('a clinic in a zone nobody knows is refused', () async {
    final w = await fresh();
    await expectLater(
      w.as('x').openClinic('P', 'C', 'Mars/Olympus'),
      refuses(Refusal.bad),
    );
  });

  test('the day belongs to the clinic, not to the phone', () async {
    final w = await fresh();
    for (final zone in ['Pacific/Kiritimati', 'Pacific/Pago_Pago']) {
      final physio = w.as(zone);
      await physio.openClinic('P', 'C', zone);
      final id = await addPatient(physio);
      final phone = w.as('phone $zone', anonymous: true);
      await phone.useCode((await physio.newCode(id)).code);
      await phone.finish(sent(await sendPlan(physio, id)));
      final file = await physio.file(id);
      final day = file.sessions.single.day;
      expect(file.today, day);
      expect(file.plan!.day, day);
      final there = await db.execute(
        "select (now() at time zone '$zone')::date::text",
      );
      expect(dayText(day), there.single.single);
    }
  });

  group('at the same moment', () {
    late List<Connection> two;
    setUp(
      () async => two = [
        for (var i = 0; i < 2; i++)
          await Connection.open(_server, settings: _plain),
      ],
    );
    tearDown(() async {
      for (final c in two) {
        await c.close();
      }
    });

    Future<List<Object>> race(List<Future<void> Function()> both) =>
        Future.wait([
          for (final f in both)
            f().then<Object>(
              (_) => 'ok',
              onError: (Object e) => e is Refused ? e.why : e,
            ),
        ]);

    test('one session sent twice is kept once', () async {
      for (var i = 0; i < 25; i++) {
        final w = await fresh();
        final u = await usual(w);
        final s = sent(u.plan);
        expect(
          await race([
            for (final c in two)
              () => Clinic(PgWire(c, w.id('rosa'), true)).finish(s),
          ]),
          ['ok', 'ok'],
        );
        expect((await u.ines.file(u.id)).sessions, hasLength(1));
      }
    });
    test('a phone that is being replaced has to wait, and hears it', () async {
      final w = await fresh();
      final u = await usual(w);
      final code = (await u.ines.newCode(u.id)).code;
      await w.signUp('new');
      Object? said;
      late Future<void> old;
      await two[0].runTx((t) async {
        await PgWire(
          two[0],
          w.id('new'),
          true,
        ).ask(t, 'use_code', {'p_code': code});
        old = Clinic(PgWire(two[1], w.id('rosa'), true))
            .finish(sent(u.plan))
            .then((_) => said = 'ok', onError: (Object e) => said = e);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(said, isNull);
      });
      await old;
      expect(
        said,
        isA<Refused>().having((e) => e.why, 'why', Refusal.notYours),
      );
      expect((await u.ines.file(u.id)).sessions, isEmpty);
    });
    test('two forms: one plan wins, the other hears it', () async {
      for (var i = 0; i < 25; i++) {
        final w = await fresh();
        final u = await usual(w);
        final got = await race([
          for (final c in two)
            () =>
                sendPlan(Clinic(PgWire(c, w.id('ines'), false)), u.id, base: 1),
        ]);
        expect(got.toSet(), {'ok', Refusal.changed});
        expect((await u.ines.file(u.id)).plans, hasLength(2));
      }
    });
    test('the two hundredth place is given once', () async {
      for (var i = 0; i < 10; i++) {
        final w = await fresh();
        final u = await usual(w);
        await db.execute(
          Sql.named(
            'insert into patients (id, physio, name) '
            "select gen_random_uuid(), @me:uuid, 'P' from generate_series(1, 198)",
          ),
          parameters: {'me': w.id('ines')},
        );
        final got = await race([
          for (final c in two)
            () => addPatient(Clinic(PgWire(c, w.id('ines'), false))),
        ]);
        expect(got.toSet(), {'ok', Refusal.full});
        expect(await u.ines.files(DateTime.utc(2000)), hasLength(200));
      }
    });
    test('the thirtieth session of a day is taken once', () async {
      for (var i = 0; i < 5; i++) {
        final w = await fresh();
        final u = await usual(w);
        for (var n = 0; n < 29; n++) {
          await u.rosa.finish(sent(u.plan));
        }
        final got = await race([
          for (final c in two)
            () => Clinic(PgWire(c, w.id('rosa'), true)).finish(sent(u.plan)),
        ]);
        expect(got.toSet(), {'ok', Refusal.later});
      }
    });
    test('two pains after the end: one is kept, the other hears it', () async {
      for (var i = 0; i < 25; i++) {
        final w = await fresh();
        final u = await usual(w);
        final s = sent(u.plan);
        await u.rosa.finish(s);
        final got = await race([
          for (final (n, c) in two.indexed)
            () => Clinic(
              PgWire(c, w.id('rosa'), true),
            ).sayHurt(s['id']! as String, Hurt(1, n + 1, 90)),
        ]);
        expect(got.toSet(), {'ok', Refusal.different});
      }
    });
    test('forgetting waits for nobody who waits for it', () async {
      for (var i = 0; i < 40; i++) {
        final w = await fresh();
        final u = await usual(w);
        final s = sent(u.plan);
        await u.rosa.finish(s);
        final code = (await u.ines.newCode(u.id)).code;
        await w.signUp('new');
        // The first code of a patient takes another way than a newer one.
        if (i % 4 == 3) await db.execute('delete from codes');
        final ines = Clinic(PgWire(two[1], w.id('ines'), false));
        final rosa = Clinic(PgWire(two[0], w.id('rosa'), true));
        final got = await race([
          switch (i % 4) {
            0 => () => Clinic(PgWire(two[0], w.id('new'), true)).useCode(code),
            1 => () => rosa.sayHurt(s['id']! as String, const Hurt(1, 1, 90)),
            2 => () => rosa.finish(sent(u.plan)),
            _ => () => Clinic(
              PgWire(two[0], w.id('ines'), false),
            ).newCode(u.id),
          },
          () => ines.forgetPatient(u.id),
        ]);
        expect(got.first, anyOf('ok', Refusal.wrong, Refusal.notYours));
        expect(got.last, 'ok');
        expect(await u.ines.files(DateTime.utc(2000)), isEmpty);
      }
    });
    test('one code goes to one phone', () async {
      for (var i = 0; i < 25; i++) {
        final w = await fresh();
        final u = await usual(w);
        final code = (await u.ines.newCode(u.id)).code;
        await w.signUp('a');
        await w.signUp('b');
        final got = await race([
          for (final (n, c) in two.indexed)
            () =>
                Clinic(PgWire(c, w.id(n == 0 ? 'a' : 'b'), true)).useCode(code),
        ]);
        expect(got.toSet(), {'ok', Refusal.wrong});
      }
    });
    test('wrong tries from two sides still stop at five', () async {
      final w = await fresh();
      await w.signUp('x');
      final got = <Object>[];
      for (var i = 0; i < 6; i++) {
        got.addAll(
          await race([
            for (final c in two)
              () => Clinic(PgWire(c, w.id('x'), true)).useCode('NOPE'),
          ]),
        );
      }
      expect(got.where((g) => g == Refusal.wrong), hasLength(5));
    });
  });
}
