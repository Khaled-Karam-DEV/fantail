import 'dart:async';
import 'dart:math';

import '../data/clinic.dart';
import '../data/demo_wire.dart';
import '../data/models.dart';
import '../data/wire.dart';
import '../motion/body.dart';
import '../motion/clips.dart';
import '../motion/counter.dart';
import '../motion/exercises.dart';
import '../motion/eyes.dart';
import 'store.dart';
import 'weeks.dart';

/// The demo: an invented clinic on this device, seen from both sides.
class Demo {
  Demo._(this._store, this._clinic);

  final Store _store;
  final DemoClinic _clinic;

  /// Called after every change, so that the other side can look again.
  void Function()? onChange;
  void _changed() => onChange?.call();

  /// Off, the patient's phone has no signal.
  bool signal = true;

  static const _key = 'clinic';
  static const patient = 'rosa', physio = 'ines';

  late final Clinic patientSide = Clinic(
    _Signal(_clinic.as(patient, anonymous: true), () => signal),
  );
  late final Clinic physioSide = Clinic(_clinic.as(physio));

  /// Goes on where the visitor stopped, or starts fresh on another day: an
  /// old demo would show a clinic where nobody came for weeks.
  static Future<Demo> open(Store store, {DateTime Function()? clock}) async {
    final now = clock ?? DateTime.now;

    late DemoClinic clinic;
    Demo? demo;
    void empty() => clinic = DemoClinic(
      clock: now,
      onChange: () {
        unawaited(
          store.write(_key, {'day': dayText(now()), 'clinic': clinic.toJson()}),
        );
        demo?._changed();
      },
    );
    empty();
    final kept = await store.read(_key);
    var fresh = true;
    if (kept case {
      'day': final String day,
      'clinic': final Map<Object?, Object?> j,
    } when day == dayText(now())) {
      try {
        clinic.load(j.cast());
        // Without the patient there is no demo: the visitor deleted them.
        fresh = await Clinic(clinic.as(patient)).whoAmI() is! PatientMe;
      } on Object {
        // An older version of the demo. Start again.
      }
    }
    if (fresh) {
      empty();
      await clear(store);
      await seed(clinic, now);
    }
    return demo = Demo._(store, clinic);
  }

  static Future<void> clear(Store store) async {
    for (final k in [_key, 'file', 'doing', 'outbox', 'reminder']) {
      await store.write(k, null);
    }
  }

  Future<void> startAgain() => clear(_store);
}

class _Signal implements Wire {
  _Signal(this._wire, this._on);
  final Wire _wire;
  final bool Function() _on;

  @override
  Future<Object?> call(String name, Json args) async {
    // A short wait, so that the visitor sees what a real one looks like.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!_on()) throw const NoAnswer('demo without signal');
    return _wire.call(name, args);
  }
}

/// The invented patient does the exercise: bodies from prepared clips.
class DemoEyes implements Eyes {
  DemoEyes(PlanItem item, {this.byItself = true})
    : _person = Performer(item.exercise, item.side, item.goal);

  /// Goes on without being asked, so that a visitor can just watch.
  final bool byItself;
  final Performer _person;
  Timer? _timer;
  int _turn = 0;

  static const _step = 33; // ms between two pictures
  static const _story = [
    Clip.good,
    Clip.good,
    Clip.half,
    Clip.good,
    Clip.shaky,
    Clip.good,
  ];

  Clip? _asked;

  /// What the visitor asked for, until it is over.
  Clip? get asked => _asked;

  /// The newest wish counts. It begins when the movement now is over.
  void perform(Clip c) {
    _person.askFor(c);
    _asked = c;
  }

  @override
  bool get stays => false;

  @override
  Future<void> open(
    Stopwatch watch,
    void Function(int ms, Body? body) seen,
  ) async {
    final from = watch.elapsedMilliseconds;
    var ms = from;
    _timer = Timer.periodic(const Duration(milliseconds: _step), (_) {
      final now = watch.elapsedMilliseconds;
      // On a slow computer several steps are due at once. A film does not skip
      // pictures, so they are all counted.
      if (now - ms > 2000) ms = now - _step;
      while (ms + _step <= now) {
        ms += _step;
        if (byItself && _person.idle && ms > from + 1200) {
          _person.add(_story[_turn++ % _story.length]);
        }
        final body = _person.at(ms);
        if (_person.idle) _asked = null;
        seen(ms, body);
      }
    });
  }

  @override
  Future<void> close() async {
    _timer?.cancel();
  }
}

/// Fills an empty clinic with invented weeks. Everything goes through the
/// same doors as in life, only with the clock turned back.
Future<void> seed(DemoClinic clinic, DateTime Function() now) async {
  final dice = Random(11);
  final today = now();
  final ines = Clinic(clinic.as(Demo.physio));
  DateTime at(DateTime day, int hour, [int minute = 0]) => today.isUtc
      ? DateTime.utc(day.year, day.month, day.day, hour, minute)
      : DateTime(day.year, day.month, day.day, hour, minute);
  void clock(DateTime t) => clinic.clock = () => t;

  // Five full weeks before this one.
  final first = addDays(mondayOf(dayOf(today)), -35);
  clock(at(first, 8));
  await ines.openClinic('Ines Calloway', 'Millrace Physio', 'UTC');

  Future<Clinic> join(String user, String id, String name) async {
    await ines.addPatient(id, name);
    final c = Clinic(clinic.as(user, anonymous: true));
    await c.useCode((await ines.newCode(id)).code);
    return c;
  }

  Future<String> plan(
    String patient,
    int base,
    List<int> days,
    List<PlanItem> items, [
    String note = '',
  ]) async {
    final id = newId();
    await ines.sendPlan(
      patient,
      id: id,
      base: base,
      weekdays: days,
      note: note,
      items: items,
    );
    return id;
  }

  /// A session where the furthest movements are about [reach] of each goal.
  Future<void> session(
    Clinic who,
    String plan,
    List<PlanItem> items,
    DateTime start, {
    double reach = 1.04,
    int? stopAt,
    int? hurtAt,
    Place? place,
  }) async {
    if (start.isAfter(today)) return;
    final id = newId();
    final done = <List<Object>>[];
    for (final (n, i) in items.indexed) {
      final moves = <Object>[];
      var full = 0;
      if (stopAt == null || n < stopAt) {
        while (full < i.repetitions && moves.length < i.repetitions + 4) {
          if (hurtAt != null && n == stopAt! - 1 && full == 2) break;
          final peak = (i.goal * (reach + (dice.nextDouble() - .5) * .08))
              .round()
              .clamp(0, 178);
          final ok = peak >= i.exercise.countsFrom(i.goal);
          if (ok) full++;
          moves.add([
            peak,
            1900 + dice.nextInt(1400),
            (ok ? MoveKind.full : MoveKind.short).name,
          ]);
        }
      }
      done.add(moves);
    }
    final end = start.add(Duration(minutes: 5, seconds: dice.nextInt(200)));
    clock(end);
    await who.finish({
      'id': id,
      'plan': plan,
      'started': start.toUtc().toIso8601String(),
      'finished': end.toUtc().toIso8601String(),
      'items': done,
      'hurt': hurtAt == null
          ? null
          : Hurt(stopAt!, done[stopAt - 1].length + 1, hurtAt).sent,
    });
    if (place != null) await who.sayWhere(id, place);
  }

  // Rosa: a shoulder that gets further, week by week.
  const rosaId = '5b1f6d1e-1111-4a00-8000-000000000001';
  final rosa = await join(Demo.patient, rosaId, 'Rosa Lindqvist');
  List<PlanItem> rosaPlan(int arm) => [
    PlanItem(Exercise.arm, Side.right, 4, arm),
    const PlanItem(Exercise.leg, Side.right, 3, 30),
    const PlanItem(Exercise.knee, Side.right, 3, 75),
  ];
  // Today is always one of the days, so that there is something to do.
  final days = {1, 3, 5, today.weekday}.toList()..sort();
  var version = 0;
  for (final (week, goal) in [(0, 70), (2, 95), (4, 120)]) {
    clock(at(addDays(first, week * 7), 9));
    final items = rosaPlan(goal);
    final id = await plan(
      rosaId,
      version++,
      days,
      items,
      week == 4 ? 'Slowly up, slowly down. Stop if it pinches.' : '',
    );
    for (var w = week; w < (week == 4 ? 6 : week + 2); w++) {
      for (final (n, d) in days.indexed) {
        final day = addDays(first, w * 7 + d - 1);
        if (!day.isBefore(dayOf(today))) continue;
        if (w == 1 && n == 1) continue; // a day she missed
        await session(
          rosa,
          id,
          items,
          at(day, 10, 10 + n * 7),
          reach: 1.0 + (w - week) * .05,
          stopAt: w == 3 && n == 2 ? 2 : null,
        );
      }
    }
  }

  // Tobias stopped yesterday because it hurt. Nobody has looked yet.
  const tobiasId = '5b1f6d1e-1111-4a00-8000-000000000002';
  clock(at(addDays(first, 14), 11));
  final tobias = await join('tobias', tobiasId, 'Tobias Adeyemi');
  const shoulder = [
    PlanItem(Exercise.arm, Side.left, 8, 90),
    PlanItem(Exercise.arm, Side.right, 8, 140),
  ];
  final yesterday = addDays(dayOf(today), -1);
  final tobiasPlan = await plan(tobiasId, 0, [1, 2, 3, 4, 5, 6, 7], shoulder);
  for (var i = 18; i > 1; i -= 2) {
    final day = addDays(yesterday, -i + 1);
    if (day.isBefore(addDays(first, 14))) continue;
    await session(tobias, tobiasPlan, shoulder, at(day, 18, 20));
  }
  await session(
    tobias,
    tobiasPlan,
    shoulder,
    at(yesterday, 18, 5),
    stopAt: 1,
    hurtAt: 84,
    place: Place.shoulder,
  );

  // Margit does everything, every time.
  const margitId = '5b1f6d1e-1111-4a00-8000-000000000003';
  clock(at(addDays(first, 7), 9));
  final margit = await join('margit', margitId, 'Margit Olsen');
  const hip = [
    PlanItem(Exercise.leg, Side.left, 10, 25),
    PlanItem(Exercise.leg, Side.right, 10, 25),
    PlanItem(Exercise.knee, Side.left, 10, 80),
  ];
  final margitPlan = await plan(margitId, 0, [2, 4, 6], hip);
  for (var d = addDays(first, 7); d.isBefore(dayOf(today)); d = addDays(d, 1)) {
    if (const [2, 4, 6].contains(d.weekday)) {
      await session(margit, margitPlan, hip, at(d, 7, 45), reach: 1.08);
    }
  }

  // Philippa came twice and then no more.
  const philippaId = '5b1f6d1e-1111-4a00-8000-000000000004';
  clock(at(addDays(first, 7), 10));
  final philippa = await join('philippa', philippaId, 'Philippa Straw');
  const knees = [PlanItem(Exercise.knee, Side.right, 12, 70)];
  final philippaPlan = await plan(philippaId, 0, [1, 3, 5], knees);
  for (final d in [7, 9]) {
    await session(
      philippa,
      philippaPlan,
      knees,
      at(addDays(first, d), 20, 15),
      reach: .97,
    );
  }

  // Dev has a plan and no phone yet.
  const devId = '5b1f6d1e-1111-4a00-8000-000000000005';
  clock(at(yesterday, 16));
  await ines.addPatient(devId, 'Dev Raman');
  await plan(
    devId,
    0,
    [1, 4],
    const [PlanItem(Exercise.arm, Side.right, 10, 60)],
  );

  clinic.clock = now;
}
