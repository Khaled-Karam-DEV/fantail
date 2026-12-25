import 'package:flutter/material.dart';

import '../app/patient_desk.dart';
import '../app/reminder.dart';
import '../app/weeks.dart';
import '../data/models.dart';
import '../data/wire.dart';
import '../motion/exercises.dart';
import 'fans.dart';
import 'look.dart';
import 'paper.dart';
import 'parts.dart';
import 'words.dart';

const _outTitle = 'This phone is not connected any more';
String _outWords(String who) =>
    'Another phone took over, or $who closed your file. Ask for a new code.';

/// The patient's first page: what to do today, and one large button.
class TodayPage extends StatelessWidget {
  const TodayPage({
    required this.desk,
    required this.onStart,
    required this.onWeeks,
    required this.onReminder,
    this.onNewCode,
    super.key,
  });

  final PatientDesk desk;
  final VoidCallback onStart;
  final VoidCallback onWeeks;
  final VoidCallback onReminder;

  /// Not in the demo.
  final VoidCallback? onNewCode;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: desk,
    builder: (context, _) {
      final file = desk.file;
      final plan = file?.plan;
      final who = desk.me.physioFirst;
      if (desk.out) {
        return ReadingPage(
          title: _outTitle,
          under: _outWords(who),
          actions: [
            if (onNewCode != null)
              CardButton('Type a new code', onTap: onNewCode),
          ],
          children: [..._waiting(who)],
        );
      }
      if (file == null) {
        return ReadingPage(
          title: desk.stale ? 'No signal' : 'One moment',
          under: desk.stale
              ? 'Your plan is not on this phone yet. It needs signal once.'
              : null,
          actions: [
            if (desk.stale) CardButton('Try again', onTap: desk.refresh),
          ],
          children: const [],
        );
      }
      if (plan == null) {
        return ReadingPage(
          title: 'No plan yet',
          under: '$who is still writing it. Look again later.',
          actions: [CardButton('Look again', onTap: desk.refresh)],
          children: [if (desk.stale) const Note('No signal right now')],
        );
      }
      if (file.planOdd) {
        return ReadingPage(
          title: 'Update the app',
          under:
              '$who sent a new plan that this version of Fantail can’t read. '
              'Better no exercises than the old ones.',
          actions: [CardButton('Look again', onTap: desk.refresh)],
          children: [..._waiting(who)],
        );
      }
      final today = file.on(file.today);
      final done = today.any((s) => s.ending == Ending.done);
      final n = plan.items.length;
      return ReadingPage(
        title: done
            ? 'Done for today'
            : file.asked(file.today)
            ? '$n ${n == 1 ? 'exercise' : 'exercises'} today'
            : 'Nothing asked today',
        under: '${daysWords(plan.weekdays)}, from ${desk.me.physio}',
        corner: Row(
          children: [
            IconTap(
              Icons.notifications_none,
              label: 'Reminder',
              onTap: onReminder,
            ),
            IconTap(Icons.date_range, label: 'Your weeks', onTap: onWeeks),
          ],
        ),
        actions: [
          CardButton(
            done || !file.asked(file.today) ? 'Do them anyway' : 'Start',
            height: 80,
            size: 28,
            onTap: onStart,
          ),
        ],
        children: [
          ..._waiting(who),
          for (final i in plan.items) ...[
            _Asked(i),
            const SizedBox(height: 12),
          ],
          if (plan.note.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('$who writes', style: Look.small),
            const SizedBox(height: 4),
            Text(plan.note, style: Look.body),
          ],
          const SizedBox(height: 20),
          Text(
            weekWords(file.week(mondayOf(file.today))),
            style: Look.head.copyWith(fontSize: 20),
          ),
          const SizedBox(height: 12),
          WeekFans(file, mondayOf(file.today)),
          const SizedBox(height: 24),
          const Text(promise, style: Look.small),
        ],
      );
    },
  );

  List<Widget> _waiting(String who) {
    final n = desk.outbox.sessionsWaiting,
        // A session, its pain and its place can each be refused.
        no = {
          for (final l in desk.outbox.refused) l.session,
        }.length;
    return [
      if (n > 0) ...[
        Note(
          '${sessionsWords(n)} waiting for signal. Kept on this phone, '
          '$who doesn’t have ${n == 1 ? 'it' : 'them'} yet',
          icon: Icons.schedule,
        ),
        const SizedBox(height: 12),
      ] else if (desk.stale) ...[
        const Note(
          'No signal. You can still exercise, this is your last copy',
          icon: Icons.signal_cellular_off,
        ),
        const SizedBox(height: 12),
      ],
      if (no > 0) ...[
        Note(
          '${sessionsWords(no)} could not be sent, and '
          '${no == 1 ? 'is' : 'are'} still on this phone. Tell $who',
          icon: Icons.error_outline,
        ),
        const SizedBox(height: 12),
      ],
    ];
  }
}

/// One exercise of the plan, with a fan as open as its goal.
class _Asked extends StatelessWidget {
  const _Asked(this.item);
  final PlanItem item;

  @override
  Widget build(BuildContext context) {
    final room = Room.of(item.exercise);
    return MergeSemantics(
      child: PaperCard(
        color: room.wall,
        child: Row(
          children: [
            ExcludeSemantics(
              child: CustomPaint(
                size: const Size(64, 72),
                painter: _GoalFan(item, room),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.exercise.title, style: Look.head),
                  const SizedBox(height: 2),
                  Text(
                    '${item.sideText}, ${item.amount}',
                    style: Look.body.copyWith(height: 1.25),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalFan extends CustomPainter {
  const _GoalFan(this.item, this.room);
  final PlanItem item;
  final Room room;

  @override
  void paint(Canvas canvas, Size size) => Fan(
    pin: Offset(size.width * .2, size.height * .5),
    radius: size.height * .56,
    sweep: item.goal.toDouble(),
    room: room,
    blades: item.exercise == Exercise.leg ? 5 : 9,
  ).paint(canvas);

  @override
  bool shouldRepaint(_GoalFan o) => o.item != item;
}

/// Progress over the weeks.
class WeeksPage extends StatelessWidget {
  const WeeksPage({required this.desk, required this.onBack, super.key});

  final PatientDesk desk;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: desk,
    builder: (context, _) {
      final file = desk.file;
      // Closed while this page was open.
      if (file == null) {
        return ReadingPage(
          title: _outTitle,
          under: _outWords(desk.me.physioFirst),
          onBack: onBack,
          children: const [],
        );
      }
      return ReadingPage(
        title: 'Your weeks',
        onBack: onBack,
        children: file.sessions.isEmpty
            ? const [
                Text(
                  'Your first fan opens after your first session.',
                  style: Look.body,
                ),
              ]
            : progress(file),
      );
    },
  );
}

/// The same picture for the patient and for the physio.
List<Widget> progress(PatientFile file) => [
  for (var i = 0; i < 4; i++)
    // Before the first plan there is nothing to show.
    if (i == 0 ||
        file.planOn(addDays(mondayOf(file.today), 6 - 7 * i)) != null) ...[
      _Week(file, addDays(mondayOf(file.today), -7 * i), i),
      const SizedBox(height: 20),
    ],
  Semantics(
    header: true,
    child: const Text('How far each week', style: Look.head),
  ),
  const SizedBox(height: 4),
  const Text(
    'The furthest movement of the week. The pale part behind it is the goal. '
    'A camera only gives about the right number, so it is rounded to 5°.',
    style: Look.small,
  ),
  const SizedBox(height: 16),
  for (final (e, s) in file.exercises) ...[
    PaperCard(child: ReachFans(file, e, s)),
    const SizedBox(height: 12),
  ],
];

class _Week extends StatelessWidget {
  const _Week(this.file, this.monday, this.back);
  final PatientFile file;
  final DateTime monday;
  final int back;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(switch (back) {
        0 => 'This week',
        1 => 'Last week',
        _ => 'Week of ${dateWords(monday)}',
      }, style: Look.head.copyWith(fontSize: 20)),
      Text(weekWords(file.week(monday)), style: Look.small),
      const SizedBox(height: 10),
      WeekFans(file, monday),
    ],
  );
}

class ReminderPage extends StatelessWidget {
  const ReminderPage({required this.reminder, required this.onBack, super.key});

  final Reminder reminder;
  final VoidCallback onBack;

  static const _times = [8 * 60, 10 * 60, 13 * 60, 17 * 60, 19 * 60];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: reminder,
    builder: (context, _) {
      final at = reminder.minutes;
      if (!reminder.possible) {
        return ReadingPage(
          title: 'Reminder',
          onBack: onBack,
          children: const [
            Text(
              'Reminders work in the Android app. A web page can’t ring when '
              'it is closed.',
              style: Look.body,
            ),
          ],
        );
      }
      return ReadingPage(
        title: at == null ? 'No reminder' : 'At ${clockWords(at)}',
        under: 'On the days of your plan, unless you already did them.',
        onBack: onBack,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Choice('Off', on: at == null, onTap: () => reminder.choose(null)),
              for (final t in {..._times, ?at}.toList()..sort())
                Choice(
                  clockWords(t),
                  on: t == at,
                  onTap: () => reminder.choose(t),
                ),
              Choice(
                'Other time',
                onTap: () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(
                      hour: (at ?? 600) ~/ 60,
                      minute: (at ?? 600) % 60,
                    ),
                  );
                  if (t != null) {
                    await reminder.choose(t.hour * 60 + t.minute);
                  }
                },
              ),
            ],
          ),
          if (reminder.refused) ...[
            const SizedBox(height: 16),
            const Note(
              'This phone doesn’t let Fantail send notifications. You can '
              'change that in the phone’s settings',
            ),
          ],
          const SizedBox(height: 20),
          const Text(
            'The phone may ring up to an hour late, to save its battery. '
            'Reminders are planned four weeks ahead: open the app now and '
            'then to keep them going.',
            style: Look.small,
          ),
        ],
      );
    },
  );
}

/// The patient types the code from the physio, once.
class CodePage extends StatefulWidget {
  const CodePage({required this.onCode, required this.onBack, super.key});

  /// Throws [Refused] or [NoAnswer].
  final Future<void> Function(String code) onCode;
  final VoidCallback onBack;

  @override
  State<CodePage> createState() => _CodePageState();
}

class _CodePageState extends State<CodePage> {
  final _code = TextEditingController();
  String? _wrong;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    // The keyboard's own button also comes here.
    if (_busy || _code.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _wrong = null;
    });
    try {
      await widget.onCode(_code.text);
      return;
    } on Refused catch (e) {
      _wrong = refusalWords(e.why);
    } on NoAnswer {
      _wrong = 'No answer. You need signal once, to connect';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ReadingPage(
    title: 'Your code',
    under: 'Your physio gives it to you. You need it only once.',
    onBack: widget.onBack,
    actions: [
      CardButton(
        _busy ? 'One moment' : 'Connect',
        onTap: _busy || _code.text.trim().isEmpty ? null : _go,
      ),
    ],
    children: [
      Field(
        'Code',
        _code,
        onChanged: (_) => setState(() {}),
        onDone: _go,
        code: true,
      ),
      if (_wrong != null) ...[
        const SizedBox(height: 16),
        Semantics(liveRegion: true, child: Note(_wrong!)),
      ],
      const SizedBox(height: 20),
      const Text(
        'Your physio will see your name, what you did, how far you moved and '
        'where it hurt. They never see you: the camera’s pictures stay on '
        'this phone and are not saved.',
        style: Look.small,
      ),
    ],
  );
}
