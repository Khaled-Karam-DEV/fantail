@Tags(['database', 'supabase'])
library;

import 'dart:io';

import 'package:fantail/data/clinic.dart';
import 'package:fantail/data/cloud.dart';
import 'package:fantail/data/models.dart';
import 'package:fantail/data/wire.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:postgres/postgres.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../cases.dart';

/// The same cases once more through everything that is there in life: the
/// app's own client, real sign-ins and the real Supabase on this computer.
/// Needs `supabase start` and these three in the environment.
final _url = Platform.environment['FANTAIL_SUPABASE_URL'] ?? '';
final _key = Platform.environment['FANTAIL_SUPABASE_KEY'] ?? '';
final _port = int.parse(Platform.environment['FANTAIL_SUPABASE_DB'] ?? '0');

class CloudWorld implements World {
  CloudWorld(this.db);

  final Connection db;
  final String _run = newId();
  final _people = <String, _Person>{};

  @override
  DateTime get now => DateTime.now().toUtc();

  @override
  Clinic as(String who, {bool anonymous = false}) => Clinic(
    _people.putIfAbsent(
      who,
      () => _Person('$who.$_run@fantail.test', anonymous),
    ),
  );

  @override
  Future<void> later(Duration d) => db.runTx((t) async {
    await t.execute('set local session_replication_role = replica');
    final s = "interval '${d.inSeconds} seconds'";
    for (final sql in [
      'update public.codes set until = until - $s',
      'update public.wrong_tries set at = at - $s',
      "update public.plans set sent_at = sent_at - $s, day = ((sent_at - $s) at time zone 'UTC')::date",
      'update public.sessions set received_at = received_at - $s, day = day - ${d.inDays}',
    ]) {
      await t.execute(sql);
    }
  });
}

class _Person implements Wire {
  _Person(this.email, this.anonymous);

  final String email;
  final bool anonymous;
  final _client = SupabaseClient(
    _url,
    _key,
    authOptions: const AuthClientOptions(
      autoRefreshToken: false,
      authFlowType: AuthFlowType.implicit,
    ),
  );
  late final _cloud = Cloud(_client);
  late final Future<void> _in = _enter();

  Future<void> _enter() async {
    if (anonymous) return _cloud.beNobody();
    final password = newId();
    await _client.auth.signUp(email: email, password: password);
    await _client.auth.signOut();
    expect(await _cloud.signIn(email, 'not $password'), isFalse);
    expect(await _cloud.signIn(email, password), isTrue);
  }

  @override
  Future<Object?> call(String name, Json args) async {
    await _in;
    return _cloud.call(name, args);
  }
}

void main() {
  late Connection db;

  setUpAll(() async {
    HttpOverrides.global = null;
    db = await Connection.open(
      Endpoint(
        host: '127.0.0.1',
        port: _port,
        database: 'postgres',
        username: 'supabase_admin',
        password: 'postgres',
      ),
      settings: const ConnectionSettings(sslMode: SslMode.disable),
    );
  });
  tearDownAll(() => db.close());

  group('Supabase', () => cases(() async => CloudWorld(db)));

  test('nobody without a sign-in reads or calls anything', () async {
    final c = SupabaseClient(_url, _key);
    for (final t in [
      'patients', 'physios', 'plans', 'plan_items', 'sessions', //
      'session_items', 'hurts', 'codes', 'wrong_tries',
    ]) {
      await expectLater(c.from(t).select(), throwsA(isA<PostgrestException>()));
    }
    for (final f in ['who', 'patient_files']) {
      await expectLater(
        c.rpc<Object?>(f),
        throwsA(isA<PostgrestException>()),
        reason: f,
      );
    }
    await c.dispose();
  });
}
