import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:fantail/app/demo.dart';
import 'package:fantail/app/store.dart';
import 'package:fantail/camera/picture.dart';
import 'package:fantail/camera/tracker.dart';
import 'package:fantail/data/models.dart';
import 'package:fantail/main.dart';
import 'package:fantail/motion/body.dart';
import 'package:fantail/motion/clips.dart';
import 'package:fantail/motion/counter.dart';
import 'package:fantail/motion/exercises.dart';
import 'package:fantail/motion/eyes.dart';
import 'package:fantail/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kit.dart';

/// A camera with somebody in front of it who does every exercise well.
class FakeCamera implements Eyes {
  FakeCamera(this.log, this.item, this.why);

  final List<String> log;
  final PlanItem item;
  final WhyClosed? Function() why;
  Timer? _timer;

  @override
  bool get stays => true;

  @override
  Future<void> open(
    Stopwatch watch,
    void Function(int ms, Body? body) seen,
  ) async {
    if (why() case final no?) {
      log.add(no.name);
      throw EyesClosed(no);
    }
    log.add('open');
    final p = Performer(item.exercise, item.side, item.goal);
    _timer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (p.idle) p.add(Clip.good);
      final ms = watch.elapsedMilliseconds;
      seen(ms, p.at(ms));
    });
  }

  @override
  Future<void> close() async {
    if (_timer == null) return;
    _timer!.cancel();
    _timer = null;
    log.add('close');
  }
}

void main() {
  /// The demo with the visitor in front of the camera, up to "I'm ready".
  /// Whether the screen is kept on.
  var lit = false;

  Future<List<String>> openCamera(
    WidgetTester t, {
    WhyClosed? Function()? why,
    VoidCallback? settings,
  }) async {
    final log = <String>[];
    await phone(t);
    await t.pumpWidget(
      RepaintBoundary(
        key: whole,
        child: FantailApp(
          Parts(
            store: MemoryStore(),
            camera: (item) => FakeCamera(log, item, why ?? () => null),
            settings: settings,
            awake: (on) => lit = on,
          ),
        ),
      ),
    );
    await pass(t, 1600);
    Future<void> tap(Finder f, [int ms = 700]) async {
      await t.tap(f);
      await pass(t, ms);
    }

    await tap(find.text('Try it, no sign-up'), 1500);
    await tap(find.byTooltip('About this demo'));
    await tap(find.byType(Switch).first);
    await picture(t, 'demo-menu-camera');
    await t.tapAt(const Offset(200, 60));
    await pass(t, 700);
    await tap(find.text('Start'), 900);
    await picture(t, 'explain');
    expect(find.textContaining('No photo or video is saved'), findsOneWidget);
    expect(log, isEmpty, reason: 'no camera before the person is ready');
    await tap(find.text('I’m ready'), 300);
    return log;
  }

  Future<void> until(WidgetTester t, Finder f) async {
    for (var i = 0; i < 400 && f.evaluate().isEmpty; i++) {
      await pass(t, 100);
    }
    expect(f, findsWidgets);
  }

  void app(WidgetTester t, List<AppLifecycleState> states) =>
      states.forEach(t.binding.handleAppLifecycleStateChanged);

  testWidgets('counts on after the app was away, with the camera off then', (
    t,
  ) async {
    final log = await openCamera(t);
    await until(t, find.bySemanticsLabel('2 of 4'));
    app(t, const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    await pass(t, 100);
    expect(log, ['open', 'close']);
    app(t, const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    await pass(t, 600);
    expect(find.text('Paused'), findsOneWidget);
    await picture(t, 'camera-paused');
    await t.tap(find.text('Go on'));
    await until(t, find.bySemanticsLabel('3 of 4'));
    expect(log, ['open', 'close', 'open']);
  });

  testWidgets('the camera stays open from one exercise to the next', (t) async {
    final log = await openCamera(t);
    await t.tap(find.byTooltip('Skip this exercise'));
    await pass(t, 500);
    expect(find.text('Side leg raise'), findsWidgets);
    expect(log, ['open']);
    expect(lit, isTrue);
    await t.tap(find.byTooltip('Stop and save'));
    await pass(t);
    expect(log, ['open', 'close']);
    await t.tap(find.text('Back to today'));
    await pass(t);
    expect(lit, isFalse);
  });

  testWidgets('a camera that is not allowed is told, and can be allowed', (
    t,
  ) async {
    WhyClosed? why = WhyClosed.refused;
    var settings = 0;
    final log = await openCamera(t, why: () => why, settings: () => settings++);
    await pass(t);
    expect(find.text('The camera is not allowed'), findsOneWidget);
    expect(find.text('It hurts'), findsOneWidget);
    await picture(t, 'camera-refused');
    await t.tap(find.text('Open settings'));
    expect(settings, 1);
    why = WhyClosed.broken;
    await t.tap(find.text('Try again'));
    await pass(t);
    expect(find.text('The camera doesn’t open'), findsOneWidget);
    await picture(t, 'camera-broken');
    why = null;
    await t.tap(find.text('Try again'));
    await until(t, find.bySemanticsLabel('1 of 4'));
    expect(log, ['refused', 'broken', 'open']);
  });

  testWidgets('leaving before a closed camera saw anybody is just leaving', (
    t,
  ) async {
    await openCamera(t, why: () => WhyClosed.refused);
    await pass(t);
    await t.tap(find.byTooltip('Stop and save'));
    await pass(t);
    expect(find.text('Start').hitTestable(), findsOneWidget);
  });

  testWidgets('without a camera the app says so at once', (t) async {
    await phone(t);
    await t.pumpWidget(
      RepaintBoundary(
        key: whole,
        child: FantailApp(Parts(store: MemoryStore())),
      ),
    );
    await pass(t, 1600);
    expect(
      find.textContaining('camera works in the Android app'),
      findsOneWidget,
    );
    await picture(t, 'start-web');
  });

  test('the demo counts the same on a computer that stutters', () {
    int counted(int every) => fakeAsync((time) {
      final c = Counter(Exercise.arm, Side.right, 120);
      var n = 0;
      final watch = clock.stopwatch()..start();
      final eyes = DemoEyes(const PlanItem(Exercise.arm, Side.right, 4, 120));
      unawaited(
        eyes.open(watch, (ms, b) {
          if (c.add(ms, b).finished?.counted ?? false) n++;
        }),
      );
      // The screen takes so long that timers only run this often.
      for (var t = 0; t < 28000; t += every) {
        time.elapseBlocking(Duration(milliseconds: every));
        time.elapse(Duration.zero);
      }
      unawaited(eyes.close());
      return n;
    });
    // Good, good, half, good, shaky, good, and one second between the rounds.
    for (final every in [33, 100, 400, 900]) {
      expect(counted(every), 5, reason: 'every $every ms');
    }
  });

  test('the tracker answers, and can be closed while it is looking', () async {
    final model = File(
      'assets/model/movenet_thunder_int8.tflite',
    ).readAsBytesSync();
    final grey = Uint8List(64 * 48)..fillRange(0, 64 * 48, 128);
    final shot = Shot(
      wide: 64,
      high: 48,
      y: grey,
      u: grey,
      v: grey,
      yRow: 64,
      uvRow: 32,
      uvStep: 1,
      turn: 270,
    );
    final t = await Tracker.open(model);
    final a = await t.look(shot);
    expect(a, hasLength(51));
    expect(fromModel(a!, 0, shot.shape), isNull, reason: 'nobody is there');
    final last = t.look(shot);
    await t.close();
    expect(await last, hasLength(51));
    expect(await t.look(shot), isNull);
    await t.close();
  });

  test('a model that is broken is an error and not silence', () async {
    await expectLater(Tracker.open(Uint8List(100)), throwsStateError);
  });
}
