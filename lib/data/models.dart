import '../motion/body.dart';
import '../motion/counter.dart';
import '../motion/exercises.dart';

typedef Json = Map<String, Object?>;

List<T> listOf<T>(Object? json, T Function(Json) read) => [
  for (final x in json! as List<Object?>) read((x! as Map).cast()),
];

/// What can be read of [json], and how much can't. One odd session must not
/// hide a patient, and one patient not all the others.
(List<T>, int) _readable<T>(Object? json, T Function(Json) read) {
  final good = <T>[];
  var odd = 0;
  for (final x in json! as List<Object?>) {
    try {
      good.add(read((x! as Map).cast()));
    } on Object {
      odd++;
    }
  }
  return (good, odd);
}

/// A calendar day, kept as midnight UTC so that no clock change can move it.
DateTime dayOf(DateTime t) => DateTime.utc(t.year, t.month, t.day);
String dayText(DateTime d) => d.toIso8601String().substring(0, 10);

sealed class Me {
  const Me();

  factory Me.read(Json j) => switch (j['role']) {
    'physio' => PhysioMe(j['name']! as String, j['clinic']! as String),
    'patient' => PatientMe(
      id: j['id']! as String,
      name: j['name']! as String,
      physio: j['physio']! as String,
      clinic: j['clinic']! as String,
    ),
    _ => const Stranger(),
  };
}

class Stranger extends Me {
  const Stranger();
}

class PhysioMe extends Me {
  const PhysioMe(this.name, this.clinic);
  final String name;
  final String clinic;
}

class PatientMe extends Me {
  const PatientMe({
    required this.id,
    required this.name,
    required this.physio,
    required this.clinic,
  });

  final String id;
  final String name;
  final String physio;
  final String clinic;

  /// How the app talks about the physio.
  String get physioFirst => firstName(physio);

  Json toJson() => {
    'role': 'patient',
    'id': id,
    'name': name,
    'physio': physio,
    'clinic': clinic,
  };
}

String firstName(String name) => name.split(' ').first;

class PlanItem {
  const PlanItem(this.exercise, this.side, this.repetitions, this.goal);

  factory PlanItem.read(Json j) => PlanItem(
    Exercise.values.byName(j['exercise']! as String),
    Side.values.byName(j['side']! as String),
    j['repetitions']! as int,
    j['goal']! as int,
  );

  final Exercise exercise;
  final Side side;
  final int repetitions;
  final int goal;

  Json toJson() => {
    'exercise': exercise.name,
    'side': side.name,
    'repetitions': repetitions,
    'goal': goal,
  };
}

/// One version of a plan. It is never changed: a change is a new version.
class Plan {
  const Plan({
    required this.id,
    required this.version,
    required this.weekdays,
    required this.note,
    required this.day,
    required this.items,
  });

  factory Plan.read(Json j) => Plan(
    id: j['id']! as String,
    version: j['version']! as int,
    weekdays: (j['weekdays']! as List).cast(),
    note: j['note']! as String,
    day: DateTime.parse('${j['day']}T00:00:00Z'),
    items: listOf(j['items'], PlanItem.read),
  );

  final String id;
  final int version;

  /// 1 is Monday.
  final List<int> weekdays;
  final String note;

  /// The day it was sent, in the clinic's zone.
  final DateTime day;
  final List<PlanItem> items;

  Json toJson() => {
    'id': id,
    'version': version,
    'weekdays': weekdays,
    'note': note,
    'day': dayText(day),
    'items': [for (final i in items) i.toJson()],
  };
}

enum Place { neck, shoulder, elbow, wrist, back, hip, knee, ankle }

enum Ending { done, left, hurt }

class Hurt {
  const Hurt(
    this.position,
    this.move,
    this.degrees, {
    this.place,
    this.seen = false,
  });

  factory Hurt.read(Json j) => Hurt(
    j['position']! as int,
    j['move']! as int,
    j['degrees']! as int,
    place: switch (j['place']) {
      final String p => Place.values.byName(p),
      _ => null,
    },
    seen: j['seen'] as bool? ?? false,
  );

  /// Which exercise it was, counted from 1.
  final int position;

  /// Which movement of that exercise, counted from 1, with the ones that did
  /// not count. 0: before the first one.
  final int move;

  /// How far that movement went. Not where exactly it hurt: the phone stands
  /// too far away for a tap in the same moment.
  final int degrees;
  final Place? place;
  final bool seen;

  /// What the phone says about it. The rest is added later.
  Json get sent => {'position': position, 'move': move, 'degrees': degrees};

  Hurt at(Place? place) =>
      Hurt(position, move, degrees, place: place, seen: seen);

  Json toJson() => {...sent, 'place': place?.name, 'seen': seen};
}

List<Object> moveJson(Move m) => [m.peak, m.ms, m.kind.name];
Move readMove(Object? j) {
  final [peak as int, ms as int, kind as String] = j! as List;
  return Move(peak, ms, MoveKind.values.byName(kind));
}

/// What was asked, and what was done.
class DoneItem {
  const DoneItem(this.asked, this.moves);

  factory DoneItem.read(Json j) => DoneItem(PlanItem.read(j), [
    for (final m in j['moves']! as List<Object?>) readMove(m),
  ]);

  final PlanItem asked;
  final List<Move> moves;

  int get counted => moves.where((m) => m.counted).length;
  int get best => moves.fold(0, (b, m) => m.peak > b ? m.peak : b);

  Json toJson() => {
    ...asked.toJson(),
    'moves': [for (final m in moves) moveJson(m)],
    'counted': counted,
    'best': best,
  };
}

/// A finished session, as the clinic keeps it.
class Session {
  const Session({
    required this.id,
    required this.plan,
    required this.day,
    required this.ending,
    required this.started,
    required this.finished,
    required this.items,
    this.hurt,
  });

  factory Session.read(Json j) => Session(
    id: j['id']! as String,
    plan: j['plan']! as String,
    day: DateTime.parse('${j['day']}T00:00:00Z'),
    ending: Ending.values.byName(j['ending']! as String),
    started: DateTime.parse(j['started']! as String),
    finished: DateTime.parse(j['finished']! as String),
    items: listOf(j['items'], DoneItem.read),
    hurt: j['hurt'] == null ? null : Hurt.read((j['hurt']! as Map).cast()),
  );

  final String id;
  final String plan;
  final DateTime day;
  final Ending ending;
  final DateTime started;
  final DateTime finished;
  final List<DoneItem> items;
  final Hurt? hurt;

  Session withHurt(Hurt h) => Session(
    id: id,
    plan: plan,
    day: day,
    ending: ending,
    started: started,
    finished: finished,
    items: items,
    hurt: h,
  );

  Json toJson() => {
    'id': id,
    'plan': plan,
    'day': dayText(day),
    'ending': ending.name,
    'started': started.toIso8601String(),
    'finished': finished.toIso8601String(),
    'items': [for (final i in items) i.toJson()],
    'hurt': hurt?.toJson(),
  };
}

/// Everything about one patient that a screen may need.
class PatientFile {
  const PatientFile({
    required this.id,
    required this.name,
    required this.connected,
    required this.today,
    required this.plans,
    required this.sessions,
    this.odd = 0,
    this.planOdd = false,
  });

  factory PatientFile.read(Json j) {
    final (plans, oddPlans) = _readable(j['plans'], Plan.read);
    final newest = (j['plans']! as List<Object?>).reversed.take(1).toList();
    final (sessions, oddSessions) = _readable(j['sessions'], Session.read);
    return PatientFile(
      id: j['id']! as String,
      name: j['name']! as String,
      connected: j['connected']! as bool,
      today: DateTime.parse('${j['today']}T00:00:00Z'),
      plans: plans,
      sessions: sessions,
      odd: oddPlans + oddSessions,
      planOdd: j['planOdd'] == true || _readable(newest, Plan.read).$2 > 0,
    );
  }

  final String id;
  final String name;

  /// A phone has used this patient's code.
  final bool connected;

  /// Today in the clinic's zone.
  final DateTime today;

  /// Oldest first.
  final List<Plan> plans;

  /// Newest first.
  final List<Session> sessions;

  /// Plans and sessions that this version of the app can't read.
  final int odd;

  /// The newest plan is one of them, so [plan] is an older one.
  final bool planOdd;

  PatientFile withSessions(List<Session> s) => PatientFile(
    id: id,
    name: name,
    connected: connected,
    today: today,
    plans: plans,
    sessions: s,
    odd: odd,
    planOdd: planOdd,
  );

  Plan? get plan => plans.isEmpty ? null : plans.last;

  /// Pain that the physio has not marked as seen.
  List<Session> get newHurts => [
    for (final s in sessions)
      if (s.hurt case Hurt(seen: false)) s,
  ];

  Json toJson() => {
    'id': id,
    'name': name,
    'connected': connected,
    'today': dayText(today),
    'plans': [for (final p in plans) p.toJson()],
    'sessions': [for (final s in sessions) s.toJson()],
    // The unreadable plan itself is not kept.
    if (planOdd) 'planOdd': true,
  };
}
