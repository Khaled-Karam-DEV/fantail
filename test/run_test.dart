import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:fantail/app/outbox.dart';
import 'package:fantail/app/patient_desk.dart';
import 'package:fantail/app/run.dart';
import 'package:fantail/app/store.dart';
import 'package:fantail/app/voice.dart';
import 'package:fantail/app/weeks.dart';
import 'package:fantail/data/models.dart';
import 'package:fantail/motion/body.dart';
import 'package:fantail/motion/clips.dart';
import 'package:fantail/motion/eyes.dart';
import 'package:fantail/ui/words.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cases.dart' hide addPatient;
import 'demo_test.dart' show DemoWorld;

/// Somebody who does the exercise well, and can walk away.
class _Eyes implements Eyes {
  _Eyes(this.item, this.room);
  final PlanItem item;
  final _Room room;
  Timer? _timer;

  @override
  bool get stays => true;

  @override
  Future<void> open(
    Stopwatch watch,
    void Function(int ms, Body? body) seen,
  ) async {
    room.log.add('open');
    var who = item;
    var p = Performer(who.exercise, who.side, who.goal);
    _timer = Timer.periodic(const Duration(milliseconds: 50), (_) {
      if (room.frozen) return;
      final now = room.desk.doing!.item;
      if (now != who) p = Performer(now.exercise, now.side, now.goal);
      who = now;
      if (p.idle && !room.still) p.add(Clip.good);
      final ms = watch.elapsedMilliseconds;
      final b = room.held == null
          ? p.at(ms)
          : pose(ms, now.exercise, now.side, room.held!);
      seen(ms, room.gone ? null : b);
    });
  }

  @override
  Future<void> close() async {
    if (_timer?.isActive ?? false) room.log.add('close');
    _timer?.cancel();
  }
}

class _Room {
  final log = <String>[];

  /// The limb is only held here, in degrees.
  double? held;
  bool gone = false, still = false, frozen = false;
  late FakeAsync time;
  late PatientDesk desk;
  late Run run;

  void pass(int ms) => time.elapse(Duration(milliseconds: ms));
  void until(bool Function() x) {
    for (var i = 0; i < 2000 && !x(); i++) {
      pass(50);
    }
    expect(x(), isTrue);
  }

  void hurts() {
    unawaited(run.itHurts());
    pass(1000);
  }

  String get told => hurtWords(desk.file!.sessions.single);
}

void main() {
  void room(String name, void Function(_Room r) body) => test(
    name,
    () => fakeAsync((time) {
      final r = _Room()..time = time;
      unawaited(() async {
        final u = await usual(DemoWorld());
        r.desk = PatientDesk(
          u.rosa,
          MemoryStore(),
          await u.rosa.whoAmI() as PatientMe,
        );
        await r.desk.open();
        r.run = Run(r.desk, (i) => _Eyes(i, r), const SilentVoice());
      }());
      time.flushMicrotasks();
      body(r);
      r.run.dispose();
      r.desk.dispose();
      time.flushMicrotasks();
      expect(time.pendingTimers, isEmpty);
    }),
  );

  room('pain before anything moved says so', (r) {
    r.still = true;
    r.pass(3000);
    r.hurts();
    expect(r.told, 'Side arm raise, right arm, before the first movement');
  });

  room('pain in a movement is told after the walk to the phone', (r) {
    r.until(() => r.run.reading.reached);
    final far = r.run.reading.opened;
    r.gone = true;
    r.pass(3000);
    expect(r.run.reading.opened, 0);
    r.hurts();
    expect(
      r.told,
      'Side arm raise, right arm, movement 1, which went to about '
      '${five(far.round())}°',
    );
  });

  room('pain in the last movement is not told of the next exercise', (r) {
    r.until(() => r.run.between);
    r.gone = true;
    r.pass(4000);
    expect(r.run.doing.index, 1);
    r.hurts();
    expect(
      r.told,
      'Side arm raise, right arm, movement 2, which went to about '
      '${five(r.run.doing.moves[0].last.peak)}°',
    );
    expect(r.run.item.exercise, arm.exercise);
  });

  room('a hand that only twitches is not what hurt', (r) {
    r.until(() => r.run.counted == 1);
    r.held = 0;
    r.pass(1000);
    r.held = arm.exercise.rest + 6;
    r.pass(1000);
    expect(r.run.reading.opened, greaterThan(arm.exercise.rest));
    r.hurts();
    expect(r.told, contains('movement 1, which went to about 1'));
  });

  room('"It hurts" also works after the end', (r) {
    r.until(() => r.run.over);
    r.pass(20000);
    r.hurts();
    r.hurts();
    final s = r.desk.file!.sessions.single;
    expect(s.ending, Ending.done);
    expect((s.hurt!.position, s.hurt!.move), (2, 1));
    expect(r.desk.outbox.trip(s.id), Trip.arrived);
  });

  room('away between two exercises, the camera stays off', (r) {
    r.until(() => r.run.between);
    unawaited(r.run.pause());
    r.pass(10000);
    expect(r.log, ['open', 'close']);
    expect(r.run.paused, isTrue);
    unawaited(r.run.look());
    r.until(() => r.run.over);
    expect(r.desk.file!.sessions.single.ending, Ending.done);
    expect(r.log, ['open', 'close', 'open', 'close']);
  });

  room('away after the last movement, the session is finished', (r) {
    r.until(() => r.run.between && r.run.doing.lastItem);
    unawaited(r.run.pause());
    r.pass(100);
    expect(r.run.over, isTrue);
    expect(r.desk.file!.sessions.single.ending, Ending.done);
  });

  room('a camera that stops without a word is noticed', (r) {
    r.until(() => r.run.counted == 1);
    r.frozen = true;
    r.pass(5000);
    expect(r.run.closed, WhyClosed.broken);
    expect(r.log, ['open', 'close']);
    r.frozen = false;
    unawaited(r.run.look());
    r.until(() => r.run.counted == 2);
  });
}
