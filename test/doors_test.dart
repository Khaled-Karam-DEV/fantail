import 'dart:async';

import 'package:fantail/app/outbox.dart';
import 'package:fantail/app/store.dart';
import 'package:fantail/data/clinic.dart';
import 'package:fantail/data/cloud.dart';
import 'package:fantail/data/demo_wire.dart';
import 'package:fantail/data/models.dart';
import 'package:fantail/data/wire.dart';
import 'package:fantail/ui/look.dart';
import 'package:fantail/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cases.dart';
import 'kit.dart';
import 'pages_test.dart' show FakeBell;

/// Signing in and out, over the clinic of the demo.
class _Clinic implements Cloud {
  _Clinic(this.clinic);
  final DemoClinic clinic;
  Wire? _in;

  /// The clinic hears the code, but the phone does not hear its yes.
  bool loseCode = false;

  /// The clinic hears a plan, and then the connection is gone.
  bool losePlan = false;
  bool up = true;

  /// Nobody answers who this is.
  bool who = true;
  int finished = 0;
  int plans = 0;

  /// A plan takes this long.
  Completer<void>? sending;

  /// Leaving takes this long.
  Completer<void>? leaving;

  @override
  Duration get patience => Duration.zero;
  @override
  bool get signedIn => _in != null;
  @override
  Future<Object?> call(String name, Map<String, Object?> args) async {
    if (!up || !who && name == 'who') throw const NoAnswer();
    final a = await _in!.call(name, args);
    if (name == 'finish_session') finished++;
    if (name == 'send_plan') {
      plans++;
      await sending?.future;
    }
    if (name == 'send_plan' && losePlan) {
      up = losePlan = false;
      throw const NoAnswer();
    }
    if (name == 'use_code' && loseCode) throw const NoAnswer();
    return a;
  }

  @override
  Future<void> beNobody() async =>
      _in ??= clinic.as('somebody', anonymous: true);
  @override
  Future<bool> signIn(String email, String password) async {
    _in = clinic.as(email);
    return true;
  }

  @override
  Future<void> signOut() async {
    _in = null;
    await leaving?.future;
  }
}

/// The whole way through the doors, in and out again.
void main() {
  late _Clinic cloud;

  late MemoryStore store;
  late FakeBell bell;

  /// [again]: the app is closed and opened, the phone and the clinic stay.
  Future<void> open(WidgetTester t, {bool again = false}) async {
    await phone(t);
    if (!again) {
      cloud = _Clinic(DemoClinic(clock: () => DateTime.now().toUtc()));
      store = MemoryStore();
      bell = FakeBell();
    }
    await t.pumpWidget(
      MaterialApp(
        theme: Look.theme,
        home: Shell(
          Parts(store: store, cloud: cloud, bell: bell),
          key: UniqueKey(),
        ),
      ),
    );
    await pass(t);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await pass(t);
  }

  Future<void> signIn(WidgetTester t) async {
    await tap(t, find.text('I am a physio'));
    await t.enterText(find.byType(TextField).first, 'ines@millrace.test');
    await t.enterText(find.byType(TextField).last, 'words');
    await tap(t, find.text('Sign in'));
  }

  testWidgets('signing out leads to the first page, also on the first day', (
    t,
  ) async {
    await open(t);
    await signIn(t);
    expect(find.text('Your clinic'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'Ines Calloway');
    await t.enterText(find.byType(TextField).last, 'Millrace Physio');
    await pass(t, 100);
    await tap(t, find.text('Open'));
    expect(find.text('Millrace Physio'), findsOneWidget);
    await tap(t, find.byTooltip('Sign out'));
    expect(find.text('I have a code'), findsOneWidget);

    await signIn(t);
    expect(find.text('Millrace Physio'), findsOneWidget);
    await tap(t, find.byTooltip('Sign out'));
    expect(find.text('I have a code'), findsOneWidget);
  });

  testWidgets('the phone’s back button leads from every door to the first '
      'page', (t) async {
    await open(t);
    for (final door in ['I have a code', 'I am a physio']) {
      await tap(t, find.text(door));
      expect(find.text(door), findsNothing);
      await t.binding.handlePopRoute();
      await pass(t);
      expect(find.text(door), findsOneWidget, reason: door);
    }
    await signIn(t);
    expect(find.text('Your clinic'), findsOneWidget);
    await t.binding.handlePopRoute();
    await pass(t);
    expect(find.text('I am a physio'), findsOneWidget);
    expect(cloud.signedIn, isFalse);
  });

  /// A clinic with Rosa, and a code for them.
  Future<(Clinic, String, String)> clinic() async {
    final ines = Clinic(cloud.clinic.as('ines@millrace.test'));
    await ines.openClinic('Ines Calloway', 'Millrace Physio', 'UTC');
    final rosa = await addPatient(ines, 'Rosa Lindqvist');
    await sendPlan(ines, rosa, weekdays: [1, 2, 3, 4, 5, 6, 7]);
    return (ines, rosa, (await ines.newCode(rosa)).code);
  }

  Future<void> enter(WidgetTester t, String code) async {
    await tap(t, find.text('I have a code'));
    expect(find.textContaining('They never see you'), findsOneWidget);
    await t.enterText(find.byType(TextField), code.toLowerCase());
    await pass(t, 100);
    await tap(t, find.text('Connect'));
  }

  testWidgets('a patient comes in with a code', (t) async {
    await open(t);
    final (_, _, code) = await clinic();
    await enter(t, code);
    expect(find.textContaining('2 exercises'), findsOneWidget);
  });

  testWidgets('a new patient has one week, not three empty ones', (t) async {
    await open(t);
    final (ines, rosa, code) = await clinic();
    await enter(t, code);
    await Clinic(cloud).finish(sent((await ines.file(rosa)).plan!.id));
    await open(t, again: true);
    await tap(t, find.byTooltip('Your weeks'));
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('Last week'), findsNothing);
  });

  testWidgets('a code whose answer got lost still leads in', (t) async {
    await open(t);
    final (_, _, code) = await clinic();
    cloud.loseCode = true;
    await enter(t, code);
    expect(find.text('Connect'), findsOneWidget);
    cloud.loseCode = false;
    await tap(t, find.text('Connect'));
    expect(find.textContaining('2 exercises'), findsOneWidget);
  });

  testWidgets('a patient who opens the app without signal is still there', (
    t,
  ) async {
    await open(t);
    final (_, _, code) = await clinic();
    await enter(t, code);
    cloud.up = false;
    await open(t, again: true);
    expect(find.textContaining('2 exercises'), findsOneWidget);
    expect(find.textContaining('No signal'), findsOneWidget);
  });

  testWidgets('a session that waits goes out when the app is opened again', (
    t,
  ) async {
    await open(t);
    final (ines, rosa, code) = await clinic();
    await enter(t, code);
    final own = OwnStore(store, rosa);
    final plan = (await ines.file(rosa)).plan!;
    cloud.up = false;
    await own.write('outbox', [Letter.session(sent(plan.id), plan).toJson()]);
    await open(t, again: true);
    expect(find.textContaining('1 session waiting'), findsOneWidget);
    cloud.up = true;
    // Long before the next try by the clock.
    t.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pass(t, 500);
    expect(cloud.finished, 1);
    expect(find.textContaining('waiting'), findsNothing);
  });

  testWidgets('a session the clinic refused is told', (t) async {
    await open(t);
    final (ines, rosa, code) = await clinic();
    await enter(t, code);
    final plan = (await ines.file(rosa)).plan!;
    await OwnStore(store, rosa).write('outbox', [
      Letter.session(sent(plan.id, items: [[], []]), plan).toJson(),
    ]);
    await open(t, again: true);
    expect(find.textContaining('could not be sent'), findsOneWidget);
  });

  testWidgets('another patient on the same phone sees nothing from before', (
    t,
  ) async {
    await open(t);
    final (ines, rosa, code) = await clinic();
    await enter(t, code);
    final plan = (await ines.file(rosa)).plan!;
    await OwnStore(store, rosa).write('outbox', [
      Letter.session(sent(plan.id, items: [[], []]), plan).toJson(),
    ]);
    await open(t, again: true);
    expect(find.textContaining('could not be sent'), findsOneWidget);
    // The same phone, given to Tobias.
    await ines.forgetPatient(rosa);
    final tobias = await addPatient(ines, 'Tobias Adeyemi');
    await sendPlan(ines, tobias);
    cloud._in = null;
    await store.write('me', null);
    await open(t, again: true);
    await enter(t, (await ines.newCode(tobias)).code);
    expect(find.textContaining('could not be sent'), findsNothing);
    expect(await OwnStore(store, rosa).read('outbox'), isNotNull);
  });

  testWidgets('a physio who signs in ends the patient’s time on this phone', (
    t,
  ) async {
    await open(t);
    final (_, _, code) = await clinic();
    await enter(t, code);
    expect(await store.read('me'), isNotNull);
    bell.times = [DateTime(2031)];
    cloud._in = null;
    await open(t, again: true);
    await signIn(t);
    expect(find.text('Millrace Physio'), findsOneWidget);
    expect(await store.read('me'), isNull);
    expect(bell.times, isEmpty);
  });

  testWidgets('a plan changed after a lost answer is a plan of its own', (
    t,
  ) async {
    await open(t);
    await clinic();
    await signIn(t);
    await tap(t, find.text('Rosa Lindqvist'));
    await tap(t, find.text('Change the plan'));
    cloud.losePlan = true;
    await tap(t, find.text('Sun'));
    await tap(t, find.text('Send to Rosa'));
    expect(find.textContaining('No answer'), findsOneWidget);
    cloud.up = true;
    await tap(t, find.text('Sat'));
    await tap(t, find.text('Send to Rosa'));
    // The first one had arrived, so this is an older form now.
    expect(find.textContaining('changed meanwhile'), findsOneWidget);
    await tap(t, find.text('Sat'));
    await tap(t, find.text('Send to Rosa'));
    expect(find.text('Change the plan'), findsOneWidget);
  });

  testWidgets('signing out hides the names at once', (t) async {
    await open(t);
    await clinic();
    await signIn(t);
    expect(find.text('Rosa Lindqvist'), findsOneWidget);
    final slow = cloud.leaving = Completer();
    await tap(t, find.byTooltip('Sign out'));
    expect(find.text('Rosa Lindqvist'), findsNothing);
    slow.complete();
    await pass(t);
    expect(t.takeException(), isNull);
  });

  testWidgets('a plan sent with two fast taps goes out once', (t) async {
    await open(t);
    await clinic();
    await signIn(t);
    await tap(t, find.text('Rosa Lindqvist'));
    await tap(t, find.text('Change the plan'));
    final before = cloud.plans;
    final slow = cloud.sending = Completer();
    await t.tap(find.text('Send to Rosa'));
    await t.tap(find.text('Send to Rosa'));
    slow.complete();
    await pass(t);
    expect(cloud.plans, before + 1);
  });

  testWidgets('one session with three refused letters is one session', (
    t,
  ) async {
    await open(t);
    final (ines, rosa, code) = await clinic();
    await enter(t, code);
    final plan = (await ines.file(rosa)).plan!;
    final body = sent(plan.id, items: [[], []]);
    final id = body['id']! as String;
    await OwnStore(store, rosa).write('outbox', [
      for (final l in [
        Letter.session(body, plan),
        Letter.hurt(id, const Hurt(1, 0, 0)),
        Letter.place(id, Place.shoulder),
      ])
        {...l.toJson(), 'refused': 'different'},
    ]);
    await open(t, again: true);
    expect(find.textContaining('1 session could not be sent'), findsOneWidget);
  });

  testWidgets('a new code without an answer can be tried again', (t) async {
    await open(t);
    final (ines, rosa, code) = await clinic();
    await enter(t, code);
    // Another phone takes over.
    await Clinic(
      cloud.clinic.as('other phone', anonymous: true),
    ).useCode((await ines.newCode(rosa)).code);
    await open(t, again: true);
    await tap(t, find.text('Type a new code'));
    await t.enterText(find.byType(TextField), (await ines.newCode(rosa)).code);
    cloud.who = false;
    await tap(t, find.text('Connect'));
    expect(t.takeException(), isNull);
    await tap(t, find.text('Connect'));
    expect(t.takeException(), isNull);
  });
}
