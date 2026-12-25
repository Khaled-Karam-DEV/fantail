import '../data/clinic.dart';
import '../data/models.dart';
import '../motion/counter.dart';

/// The session that is going on. It is written down after every movement, so
/// a phone that dies loses nothing that was counted.
class Doing {
  Doing(this.plan, DateTime now, {String? id})
    : id = id ?? newId(),
      started = now,
      last = now,
      moves = [for (final _ in plan.items) <Move>[]];

  Doing._(this.plan, this.id, this.started, this.last, this.moves, this.sent);

  factory Doing.read(Json j) => Doing._(
    Plan.read((j['plan']! as Map).cast()),
    j['id']! as String,
    DateTime.parse(j['started']! as String),
    DateTime.parse(j['last']! as String),
    [
      for (final item in j['moves']! as List<Object?>)
        [for (final m in item! as List<Object?>) readMove(m)],
    ],
    (j['sent'] as Map?)?.cast(),
  );

  final Plan plan;
  final String id;
  final DateTime started;

  /// When something happened last.
  DateTime last;
  final List<List<Move>> moves;

  /// Which exercise is going on, counted from 0.
  int index = 0;

  /// What goes to the clinic. From here on nothing changes any more: the
  /// clinic compares it when it arrives twice.
  Json? sent;

  bool get over => sent != null;
  bool get empty => moves.every((m) => m.isEmpty);
  PlanItem get item => plan.items[index];
  int counted(int i) => moves[i].where((m) => m.counted).length;
  bool get itemDone => counted(index) >= item.repetitions;
  bool get lastItem => index == plan.items.length - 1;

  void add(Move m, DateTime now) {
    if (over || itemDone || moves[index].length >= 300) return;
    moves[index].add(m);
    last = now;
  }

  /// Ends the session. The second call changes nothing.
  Json finish(DateTime now, {int? hurtAt}) {
    if (sent case final s?) return s;
    // A clock that was set back must not make a session that cannot be kept.
    final end = now.isBefore(started) ? started : now;
    return sent = {
      'id': id,
      'plan': plan.id,
      'started': started.toUtc().toIso8601String(),
      'finished': end.toUtc().toIso8601String(),
      'items': [
        for (final m in moves) [for (final x in m) moveJson(x)],
      ],
      'hurt': hurtAt == null
          ? null
          : {'position': index + 1, 'degrees': hurtAt.clamp(0, 180)},
    };
  }

  Json toJson() => {
    'plan': plan.toJson(),
    'id': id,
    'started': started.toIso8601String(),
    'last': last.toIso8601String(),
    'moves': [
      for (final m in moves) [for (final x in m) moveJson(x)],
    ],
    'sent': sent,
  };
}
