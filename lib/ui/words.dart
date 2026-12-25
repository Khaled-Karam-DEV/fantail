import '../app/outbox.dart';
import '../app/weeks.dart';
import '../data/models.dart';
import '../data/wire.dart';
import '../motion/body.dart';
import '../motion/counter.dart';
import '../motion/exercises.dart';

/// What the app says, in one place.
extension ExerciseWords on Exercise {
  String get title => switch (this) {
    Exercise.arm => 'Side arm raise',
    Exercise.leg => 'Side leg raise',
    Exercise.knee => 'Knee straighten',
  };

  /// How to stand or sit, before the first movement.
  String get setup => switch (this) {
    Exercise.arm => 'Stand facing the phone, arms down',
    Exercise.leg => 'Stand facing the phone and hold on to a chair',
    Exercise.knee => 'Sit on a chair, side on to the phone',
  };

  String get limb => switch (this) {
    Exercise.arm => 'arm',
    Exercise.leg => 'leg',
    Exercise.knee => 'leg',
  };
}

extension ItemWords on PlanItem {
  String get sideText => sideWords(exercise, side);
  String get amount => '$repetitions times, to $goal°';
}

String sideWords(Exercise e, Side s) =>
    '${s == Side.left ? 'Left' : 'Right'} ${e.limb}';

String unseenWords(Unseen u, PlanItem item) => switch (u) {
  Nobody() => 'Looking for you',
  MissingPart(:final part) => switch (part) {
    Part.feet => 'Step back, I can’t see your feet',
    Part.knees => 'I can’t see your knees',
    Part.hips => 'I can’t see your hips',
    Part.arms => 'I can’t see both your arms',
    Part.shoulders => 'I can’t see your shoulders',
    Part.head => 'I can’t see your head',
  },
  WrongWay(:final wanted) =>
    wanted == Pose.front
        ? 'Turn to face the phone'
        : 'Turn side on, ${item.side.name} leg towards the phone',
  NotSitting() => 'Sit down on the chair first',
  SomebodyElse() => 'I see somebody else. One person only, please',
  TooSlow() => 'This phone is too slow to count well',
};

String moveWords(Move m, PlanItem item) => switch (m.kind) {
  MoveKind.full => 'That’s it',
  MoveKind.short => 'Too low, not counted',
  MoveKind.fast => 'Too fast, not counted',
  MoveKind.leaning => 'Keep your back straight, not counted',
};

const notBackWords = 'All the way back first';

String placeWords(Place p) => p.name[0].toUpperCase() + p.name.substring(1);

String refusalWords(Refusal r) => switch (r) {
  Refusal.wrong => 'That code doesn’t match. Check it with your physio',
  Refusal.expired => 'That code is too old. Ask for a new one',
  Refusal.wait => 'Too many tries. Try again in 15 minutes',
  Refusal.isPhysio => 'This phone is signed in as a physio',
  Refusal.isPatient => 'This phone already belongs to a patient',
  Refusal.notYours => 'This phone is no longer connected. Ask for a new code',
  Refusal.changed => 'Someone changed this plan meanwhile',
  Refusal.full => 'There is room for 200 patients, and they are all taken',
  Refusal.different ||
  Refusal.bad ||
  Refusal.later => 'That could not be saved',
};

String oddWords(int n) =>
    '$n ${n == 1 ? 'entry' : 'entries'} can’t be shown. Update the app';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _longDays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String dayShort(int weekday) => _days[weekday - 1];
String dayLong(int weekday) => _longDays[weekday - 1];
String dateWords(DateTime d) => '${d.day} ${_months[d.month - 1]}';

String sinceWords(DateTime day, DateTime today) =>
    switch (today.difference(day).inDays) {
      <= 0 => 'today',
      1 => 'yesterday',
      < 7 && final n => '$n days ago',
      _ => 'on ${dateWords(day)}',
    };

String daysWords(List<int> weekdays) => weekdays.length == 7
    ? 'Every day'
    : weekdays.length == 1
    ? 'Every ${dayLong(weekdays.single)}'
    : '${weekdays.take(weekdays.length - 1).map(dayShort).join(', ')}'
          ' and ${dayShort(weekdays.last)}';

String weekWords(({int done, int asked}) w) => switch (w) {
  (done: 0, asked: 0) => 'Nothing asked this week',
  (:final done, asked: 0) => 'Done on ${_count(done, 'day')}',
  (:final done, :final asked) when done > asked =>
    'Done on $done days, $asked asked',
  (:final done, :final asked) => 'Done $done of ${_count(asked, 'day')}',
};

String _count(int n, String what) => '$n $what${n == 1 ? '' : 's'}';
String sessionsWords(int n) => _count(n, 'session');

String clockWords(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:'
    '${(minutes % 60).toString().padLeft(2, '0')}';

/// Where and when it hurt, for the physio.
String hurtWords(Session s) {
  final h = s.hurt!;
  final item = s.items[h.position - 1].asked;
  final where = h.place == null ? '' : ', ${h.place!.name}';
  final when = h.move == 0
      ? 'before the first movement'
      : 'movement ${h.move}, which went to about ${five(h.degrees)}°';
  return '${item.exercise.title}, ${item.sideText.toLowerCase()}, $when$where';
}

/// What the patient may believe about a session that has ended.
String tripWords(Outbox box, String session, String who, {bool pain = false}) =>
    switch (box.trip(session)) {
      Trip.arrived => '$who can see it now.',
      Trip.sending => 'Sending it to $who…',
      Trip.refused =>
        'It could not be sent, and is still on this phone. Please tell $who '
            'yourself.',
      Trip.waiting when box.unsafe =>
        '$who doesn’t have it yet, and this phone is too full to keep it. '
            'Leave the app open until it is sent.',
      Trip.waiting when pain =>
        '$who doesn’t know yet. It is kept on this phone and goes out when '
            'there is signal.',
      Trip.waiting =>
        'Kept on this phone. It goes to $who when there is signal.',
    };

const promise =
    'Fantail counts and shows movement. It does not diagnose or treat, and it '
    'does not replace your physio.';

/// Said on the web, before anybody looks for a camera.
const cameraIsInTheApp =
    'This is the demo. Counting you with a camera works in the Android app.';
