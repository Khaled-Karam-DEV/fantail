import '../data/models.dart';
import '../motion/body.dart';
import '../motion/counter.dart';
import '../motion/exercises.dart';

/// What one day looks like in a week.
enum DayMark {
  /// Nothing was asked.
  free,
  coming,
  missed,

  /// Started, not everything done.
  left,
  done,
  hurt,
}

DateTime mondayOf(DateTime day) =>
    DateTime.utc(day.year, day.month, day.day - day.weekday + 1);
DateTime addDays(DateTime day, int n) =>
    DateTime.utc(day.year, day.month, day.day + n);

extension Weeks on PatientFile {
  /// The plan that was in force on [day].
  Plan? planOn(DateTime day) =>
      plans.where((p) => !p.day.isAfter(day)).lastOrNull;

  bool asked(DateTime day) =>
      planOn(day)?.weekdays.contains(day.weekday) ?? false;

  Iterable<Session> on(DateTime day) => sessions.where((s) => s.day == day);

  DayMark mark(DateTime day) {
    final all = on(day);
    if (all.any((s) => s.ending == Ending.hurt)) return DayMark.hurt;
    if (all.any((s) => s.ending == Ending.done)) return DayMark.done;
    if (all.isNotEmpty) return DayMark.left;
    if (!asked(day)) return DayMark.free;
    return day.isBefore(today) ? DayMark.missed : DayMark.coming;
  }

  /// Different days on which everything was done, and days that were asked.
  /// Two sessions on one day are one day.
  ({int done, int asked}) week(DateTime monday) {
    var done = 0, wanted = 0;
    for (var i = 0; i < 7; i++) {
      final d = addDays(monday, i);
      if (on(d).any((s) => s.ending == Ending.done)) done++;
      if (asked(d)) wanted++;
    }
    return (done: done, asked: wanted);
  }

  /// Every exercise that was ever asked, the newest plan first.
  List<(Exercise, Side)> get exercises => {
    for (final p in plans.reversed)
      for (final i in p.items) (i.exercise, i.side),
  }.toList();

  /// The furthest honest movement of a week, with the goal it had. Leaning
  /// over or swinging does not count as reaching further.
  ({int best, int goal})? best(Exercise e, Side s, DateTime monday) {
    ({int best, int goal})? found;
    for (final session in sessions) {
      if (mondayOf(session.day) != monday) continue;
      for (final i in session.items) {
        if (i.asked.exercise != e || i.asked.side != s) continue;
        for (final m in i.moves) {
          if (m.kind != MoveKind.full && m.kind != MoveKind.short) continue;
          if (found == null || m.peak > found.best) {
            found = (best: m.peak, goal: i.asked.goal);
          }
        }
      }
    }
    return found;
  }

  DateTime? get lastDay => sessions.isEmpty ? null : sessions.first.day;
}

/// When to remind: the plan's days, at [minutes] after midnight, for the next
/// four weeks. Not today when today is done.
List<DateTime> reminders(
  Plan plan,
  int minutes,
  DateTime now, {
  required bool doneToday,
}) => [
  for (var i = 0; i < 28; i++)
    if (DateTime(now.year, now.month, now.day + i, minutes ~/ 60, minutes % 60)
        case final at
        when plan.weekdays.contains(at.weekday) &&
            at.isAfter(now) &&
            !(i == 0 && doneToday))
      at,
];

/// Degrees for people. The camera is not a measuring tool, so nothing finer
/// than five is shown.
int five(num degrees) => (degrees / 5).round() * 5;
