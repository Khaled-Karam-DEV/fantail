import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fantail/data/clinic.dart';
import 'package:fantail/data/cloud.dart';
import 'package:fantail/data/wire.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The real client against a small server on this computer, because a fake
/// client would hide the ways in which the real one fails.
void main() {
  late HttpServer server;
  late Cloud cloud;
  late SupabaseClient client;
  late Future<void> Function(HttpRequest r) answer;
  final asked = <String>[];

  Future<void> say(HttpRequest r, int status, Object? body) async {
    r.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(body is String ? body : jsonEncode(body));
    await r.response.close();
  }

  String token() {
    String part(Object o) =>
        base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
    final end = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
    return '${part({'alg': 'none', 'typ': 'JWT'})}'
        '.${part({'sub': 'u', 'exp': end, 'role': 'authenticated'})}.x';
  }

  Map<String, Object?> session(String t) => {
    'access_token': t,
    'token_type': 'bearer',
    'expires_in': 3600,
    'refresh_token': 'again',
    'user': {
      'id': 'u',
      'aud': 'authenticated',
      'app_metadata': <String, Object?>{},
      'user_metadata': <String, Object?>{},
      'created_at': '2026-01-01T00:00:00Z',
    },
  };

  setUp(() async {
    asked.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      asked.add(r.uri.path);
      await answer(r);
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'public',
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
    );
    cloud = Cloud(client, patience: const Duration(milliseconds: 400));
  });

  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });

  test('a no from the clinic is a no', () async {
    answer = (r) => say(r, 200, {'refused': 'expired'});
    await expectLater(
      Clinic(cloud).useCode('ABCDE12345'),
      throwsA(isA<Refused>().having((e) => e.why, 'why', Refusal.expired)),
    );
    expect(asked, ['/rest/v1/rpc/use_code']);
  });

  for (final (name, reply) in [
    ('busy', (HttpRequest r) => say(r, 503, {'message': 'busy'})),
    ('signed out', (HttpRequest r) => say(r, 401, {'message': 'JWT expired'})),
    ('a page of a hotel', (HttpRequest r) => say(r, 200, '<html>Hi</html>')),
    (
      'too slow',
      (HttpRequest r) async {
        await Future<void>.delayed(const Duration(milliseconds: 700));
        await say(r, 200, null);
      },
    ),
    (
      'cut off',
      (HttpRequest r) async =>
          (await r.response.detachSocket(writeHeaders: false)).destroy(),
    ),
  ]) {
    test('$name is not a no', () async {
      answer = reply;
      await expectLater(cloud.call('who', {}), throwsA(isA<NoAnswer>()));
    });

    test('$name while signing in is not a wrong password', () async {
      answer = reply;
      await expectLater(
        cloud.signIn('a@b.test', 'x'),
        throwsA(isA<NoAnswer>()),
      );
      await expectLater(cloud.beNobody(), throwsA(isA<NoAnswer>()));
      expect(cloud.signedIn, isFalse);
    });
  }

  test('nobody there is not a no', () async {
    await server.close(force: true);
    await expectLater(cloud.call('who', {}), throwsA(isA<NoAnswer>()));
  });

  test('too slow to sign in is not signed in', () async {
    answer = (r) async {
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await say(r, 200, session(token()));
    };
    await expectLater(cloud.signIn('a@b.test', 'x'), throwsA(isA<NoAnswer>()));
  });

  test('leaving does not wait for a silent server', () async {
    final done = Completer<void>();
    answer = (r) async => r.uri.path.endsWith('/logout')
        ? await done.future
        : await say(r, 200, session(token()));
    await cloud.beNobody();
    final watch = Stopwatch()..start();
    final leaving = cloud.signOut();
    await pumpEventQueue();
    expect(cloud.signedIn, isFalse);
    await leaving;
    expect(watch.elapsedMilliseconds, lessThan(2000));
    done.complete();
  });

  test('a sign-in the server calls old is renewed, once', () async {
    final old = token(), renewed = '${token()}2';
    var works = true;
    answer = (r) async {
      if (r.uri.path.endsWith('/signup')) return say(r, 200, session(old));
      if (r.uri.path.endsWith('/token')) {
        return say(r, 200, session(renewed));
      }
      final mine = r.headers.value('authorization') == 'Bearer $renewed';
      return works && mine
          ? say(r, 200, {'role': 'nobody'})
          : say(r, 401, {'code': 'PGRST303', 'message': 'JWT expired'});
    };
    await cloud.beNobody();
    expect(await cloud.call('who', {}), {'role': 'nobody'});
    int count(String end) => asked.where((p) => p.endsWith(end)).length;
    expect((count('/token'), count('/who')), (1, 2));
    // And it does not go round in circles.
    works = false;
    await expectLater(cloud.call('who', {}), throwsA(isA<NoAnswer>()));
    expect((count('/token'), count('/who')), (2, 4));
  });

  test('half a setting is a mistake, not the demo', () {
    expect(Cloud.complete('', ''), isFalse);
    expect(Cloud.complete('http://x', 'k'), isTrue);
    expect(() => Cloud.complete('http://x', ''), throwsStateError);
    expect(() => Cloud.complete('', 'k'), throwsStateError);
  });

  test('a wrong password is told', () async {
    answer = (r) => say(r, 400, {
      'code': 400,
      'error_code': 'invalid_credentials',
      'msg': 'Invalid login credentials',
    });
    expect(await cloud.signIn('a@b.test', 'x'), isFalse);
  });

  test('a patient needs no name, only once, and calls as themselves', () async {
    final t = token();
    String? who;
    answer = (r) async {
      if (r.uri.path.endsWith('/signup')) return say(r, 200, session(t));
      who = r.headers.value('authorization');
      return say(r, 200, null);
    };
    await cloud.beNobody();
    await cloud.beNobody();
    expect(cloud.signedIn, isTrue);
    await cloud.call('who', {});
    expect(who, 'Bearer $t');
    expect(asked.where((p) => p.endsWith('/signup')), hasLength(1));
    // Leaving works without signal.
    await server.close(force: true);
    await cloud.signOut();
    expect(cloud.signedIn, isFalse);
  });
}
