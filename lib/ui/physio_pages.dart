import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../app/physio_desk.dart';
import '../app/weeks.dart';
import '../data/clinic.dart';
import '../data/models.dart';
import '../data/wire.dart';
import '../motion/body.dart';
import '../motion/exercises.dart';
import 'fans.dart';
import 'look.dart';
import 'parts.dart';
import 'patient_pages.dart';
import 'words.dart';

const _noSignal =
    'No answer. We don’t know if it arrived, so look and try '
    'again';

/// Opens [page] on top of this one.
Future<T?> _go<T>(BuildContext context, WidgetBuilder page) =>
    Navigator.of(context).push<T>(FanRoute<T>(page));

/// Who did their exercises, and who is in pain.
class PatientsPage extends StatelessWidget {
  const PatientsPage({required this.desk, this.onLeave, super.key});

  final PhysioDesk desk;

  /// Signs out. Not in the demo.
  final VoidCallback? onLeave;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: desk,
    builder: (context, _) {
      final files = desk.files;
      return ReadingPage(
        title: desk.me.clinic,
        under: desk.me.name,
        corner: onLeave == null
            ? null
            : IconTap(Icons.logout, label: 'Sign out', onTap: onLeave),
        actions: [
          CardButton(
            'Add a patient',
            onTap: () => _go<void>(context, (_) => NewPatientPage(desk: desk)),
          ),
        ],
        children: [
          if (desk.failed) ...[
            Note(
              files == null
                  ? 'Could not load your patients. Check your connection'
                  : 'Could not refresh. This is what it was before',
              icon: Icons.signal_cellular_off,
            ),
            const SizedBox(height: 12),
            CardButton.light('Try again', onTap: desk.refresh),
            const SizedBox(height: 12),
          ],
          if (files == null && !desk.failed)
            const Text('Loading', style: Look.body)
          else if (files != null && files.isEmpty)
            const Text(
              'Nobody here yet. Add your first patient, and give them the '
              'code for their phone.',
              style: Look.body,
            )
          else
            for (final f in desk.sorted) ...[
              _Row(
                f,
                onTap: () => _go<void>(
                  context,
                  (_) => PatientPage(desk: desk, id: f.id),
                ),
              ),
              const SizedBox(height: 12),
            ],
        ],
      );
    },
  );
}

class _Row extends StatelessWidget {
  const _Row(this.file, {required this.onTap});
  final PatientFile file;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hurt = file.newHurts.firstOrNull;
    final last = file.lastDay;
    final monday = mondayOf(file.today);
    final quiet = last != null && file.today.difference(last).inDays > 10;
    return PaperCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(file.name, style: Look.head),
          const SizedBox(height: 2),
          if (hurt != null)
            Text(
              'It hurt ${sinceWords(hurt.day, file.today)}'
              '${hurt.hurt!.place == null ? '' : ', ${hurt.hurt!.place!.name}'}',
              style: Look.body.copyWith(
                color: Look.red,
                fontWeight: FontWeight.w600,
                fontVariations: const [FontVariation.weight(650)],
              ),
            )
          else if (file.plan == null)
            const Text('No plan yet', style: Look.small)
          else if (!file.connected)
            const Text('No phone connected yet', style: Look.small)
          else if (last == null)
            const Text('Nothing done yet', style: Look.small)
          else if (quiet)
            Text(
              'Quiet, last session ${sinceWords(last, file.today)}',
              style: Look.small.copyWith(color: Look.ink),
            )
          else
            Text(weekWords(file.week(monday)), style: Look.small),
          if (file.odd > 0) Text(oddWords(file.odd), style: Look.small),
          if (file.plan != null) ...[
            const SizedBox(height: 12),
            WeekFans(file, monday, size: 34),
          ],
        ],
      ),
    );
  }
}

/// Everything about one patient.
class PatientPage extends StatefulWidget {
  const PatientPage({required this.desk, required this.id, super.key});

  final PhysioDesk desk;
  final String id;

  @override
  State<PatientPage> createState() => _PatientPageState();
}

class _PatientPageState extends State<PatientPage> {
  String? _problem;
  bool _busy = false;

  Future<void> _do(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await work();
    } on Refused catch (e) {
      _problem = refusalWords(e.why);
    } on NoAnswer {
      _problem = _noSignal;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.desk,
    builder: (context, _) {
      final desk = widget.desk;
      final file = desk.file(widget.id);
      void back() => Navigator.of(context).pop();
      if (file == null) {
        return ReadingPage(
          title: 'This patient is gone',
          onBack: back,
          children: const [],
        );
      }
      final plan = file.plan;
      return ReadingPage(
        title: file.name,
        under: !file.connected
            ? 'No phone connected yet'
            : file.sessions.isEmpty
            ? 'Connected, nothing done yet'
            : null,
        onBack: back,
        actions: [
          CardButton(
            plan == null ? 'Write a plan' : 'Change the plan',
            onTap: () =>
                _go<void>(context, (_) => PlanPage(desk: desk, file: file)),
          ),
        ],
        children: [
          if (_problem != null) ...[
            Note(_problem!),
            const SizedBox(height: 12),
          ],
          if (file.odd > 0) ...[
            Note(oddWords(file.odd)),
            const SizedBox(height: 12),
          ],
          for (final s in file.newHurts) ...[
            _HurtCard(
              s,
              file.today,
              onOpen: () => _open(file, s),
              onSeen: _busy
                  ? null
                  : () => _do(() => desk.change((c) => c.sawHurt(s.id))),
            ),
            const SizedBox(height: 16),
          ],
          if (plan != null) ...[
            Text('Plan', style: Look.head.copyWith(fontSize: 20)),
            const SizedBox(height: 4),
            Text(
              '${daysWords(plan.weekdays)}, sent on ${dateWords(plan.day)}',
              style: Look.small,
            ),
            const SizedBox(height: 8),
            for (final i in plan.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${i.exercise.title}, ${i.side.name}: ${i.amount}',
                  style: Look.body,
                ),
              ),
            if (plan.note.isNotEmpty) Text('“${plan.note}”', style: Look.small),
            const SizedBox(height: 24),
          ],
          if (file.sessions.isNotEmpty) ...[
            ...progress(file),
            const SizedBox(height: 12),
            Text('Sessions', style: Look.head.copyWith(fontSize: 20)),
            const SizedBox(height: 8),
            for (final s in file.sessions.take(12)) ...[
              PaperCard(
                onTap: () => _open(file, s),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${dayShort(s.day.weekday)} ${dateWords(s.day)}',
                        style: Look.body,
                      ),
                    ),
                    Text(
                      switch (s.ending) {
                        Ending.done when s.hurt != null => 'All done, it hurt',
                        Ending.left when s.hurt != null =>
                          'Partly done, it hurt',
                        Ending.done => 'All done',
                        Ending.left => 'Partly done',
                        Ending.hurt => 'It hurt',
                      },
                      style: Look.body.copyWith(
                        color: s.hurt != null ? Look.red : Look.inkSoft,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
            const SizedBox(height: 16),
          ],
          CardButton.light(
            file.connected ? 'New code for another phone' : 'Code for a phone',
            onTap: _busy
                ? null
                : () => _do(() async {
                    final c = await desk.change((c) => c.newCode(file.id));
                    if (!context.mounted) return;
                    await _go<void>(
                      context,
                      (_) => ShowCodePage(file.name, c.code, c.until),
                    );
                  }),
          ),
          const SizedBox(height: 8),
          CardButton.light(
            'Delete this patient',
            onTap: _busy
                ? null
                : () async {
                    final sure = await _go<bool>(
                      context,
                      (_) => _ForgetPage(file.name),
                    );
                    if (sure != true) return;
                    await _do(
                      () => desk.change((c) => c.forgetPatient(file.id)),
                    );
                    if (context.mounted && desk.file(file.id) == null) back();
                  },
          ),
        ],
      );
    },
  );

  void _open(PatientFile file, Session s) => unawaited(
    _go<void>(context, (_) => SessionPage(name: file.name, session: s)),
  );
}

class _HurtCard extends StatelessWidget {
  const _HurtCard(
    this.session,
    this.today, {
    required this.onOpen,
    required this.onSeen,
  });
  final Session session;
  final DateTime today;
  final VoidCallback onOpen;
  final VoidCallback? onSeen;

  @override
  Widget build(BuildContext context) => PaperCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'It hurt ${sinceWords(session.day, today)}',
          style: Look.head.copyWith(color: Look.red),
        ),
        const SizedBox(height: 4),
        Text(hurtWords(session), style: Look.body),
        const SizedBox(height: 12),
        CardButton('Mark as seen', height: 56, size: 19, onTap: onSeen),
        const SizedBox(height: 8),
        CardButton.light(
          'Open the session',
          height: 56,
          size: 19,
          onTap: onOpen,
        ),
      ],
    ),
  );
}

/// One finished session, exactly as it was asked and done.
class SessionPage extends StatelessWidget {
  const SessionPage({required this.name, required this.session, super.key});

  final String name;
  final Session session;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final h = s.hurt;
    final from = s.started.toLocal(), to = s.finished.toLocal();
    return ReadingPage(
      title: '${dayLong(s.day.weekday)} ${dateWords(s.day)}',
      under:
          '$name, ${clockWords(from.hour * 60 + from.minute)} to '
          '${clockWords(to.hour * 60 + to.minute)}',
      onBack: () => Navigator.of(context).pop(),
      children: [
        if (h != null) ...[
          PaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.ending == Ending.hurt
                      ? 'Stopped because it hurt'
                      : 'Said afterwards that it hurt',
                  style: Look.head.copyWith(color: Look.red),
                ),
                const SizedBox(height: 4),
                Text(hurtWords(s), style: Look.body),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        for (final (i, d) in s.items.indexed) ...[
          Text(d.asked.exercise.title, style: Look.head),
          Text(
            '${d.asked.sideText}, ${d.counted} of ${d.asked.repetitions}, '
            'goal ${d.asked.goal}°',
            style: Look.small,
          ),
          const SizedBox(height: 10),
          if (d.moves.isEmpty && h?.position != i + 1)
            const Text('Not started', style: Look.body)
          else
            MoveFans(d, hurt: h?.position == i + 1 ? h : null),
          const SizedBox(height: 24),
        ],
        const Text(
          'Degrees come from a phone camera and are rounded to 5°. They show a '
          'direction, they are not a measurement.',
          style: Look.small,
        ),
      ],
    );
  }
}

/// Writing or changing a plan. A change is always a new plan: finished
/// sessions keep what was asked then.
class PlanPage extends StatefulWidget {
  const PlanPage({required this.desk, required this.file, super.key});

  final PhysioDesk desk;
  final PatientFile file;

  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  late PatientFile _file = widget.file;
  late Set<int> _days;
  late List<PlanItem> _items;
  final _note = TextEditingController();

  /// Pressing twice is one plan. With something else in it, it is another.
  String _id = newId();
  String _sent = '';
  String? _problem;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _fill();
  }

  void _fill() {
    final p = _file.plan;
    _days = {...?p?.weekdays};
    _items = [...?p?.items];
    if (p == null) {
      _days = {1, 3, 5};
      _items = [_fresh(Exercise.arm)];
    }
    _note.text = p?.note ?? '';
  }

  static PlanItem _fresh(Exercise e) =>
      PlanItem(e, Side.right, 8, e.goals.usual);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final now = jsonEncode([
      _days.toList()..sort(),
      _note.text.trim(),
      for (final i in _items) i.toJson(),
    ]);
    if (_sent.isNotEmpty && now != _sent) _id = newId();
    _sent = now;
    try {
      await widget.desk.change(
        (c) => c.sendPlan(
          _file.id,
          id: _id,
          base: _file.plan?.version ?? 0,
          weekdays: _days.toList()..sort(),
          note: _note.text.trim(),
          items: _items,
        ),
      );
      if (mounted) Navigator.of(context).pop();
      return;
    } on Refused catch (e) {
      if (e.why == Refusal.changed) {
        final now = widget.desk.file(_file.id);
        if (now != null && !widget.desk.failed) {
          _file = now;
          _fill();
          _id = newId();
          _sent = '';
          _problem =
              'This plan was changed meanwhile, maybe by your last try. This '
              'is how it is now, your changes were not sent';
        } else {
          _problem =
              'This plan was changed meanwhile, and there is no answer now. '
              'Your changes were not sent';
        }
      } else {
        _problem = refusalWords(e.why);
      }
    } on NoAnswer {
      final all = widget.desk.failed ? null : widget.desk.file(_file.id)?.plans;
      if (mounted && (all?.any((p) => p.id == _id) ?? false)) {
        // Only the answer was lost.
        Navigator.of(context).pop();
        return;
      }
      _problem = 'No answer. Press send again: it can’t arrive twice';
    }
    if (mounted) setState(() => _busy = false);
  }

  void _set(int i, PlanItem x) => setState(() => _items[i] = x);

  @override
  Widget build(BuildContext context) => ReadingPage(
    title: 'Plan for ${firstName(_file.name)}',
    onBack: () => Navigator.of(context).pop(),
    actions: [
      if (_problem != null) Semantics(liveRegion: true, child: Note(_problem!)),
      CardButton(
        _busy
            ? 'Sending'
            : _days.isEmpty
            ? 'Choose a day first'
            : 'Send to ${firstName(_file.name)}',
        onTap: _busy || _days.isEmpty || _items.isEmpty ? null : _send,
      ),
    ],
    children: [
      Text('Days', style: Look.head.copyWith(fontSize: 20)),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var d = 1; d <= 7; d++)
            Choice(
              dayShort(d),
              on: _days.contains(d),
              onTap: () => setState(
                () => _days.contains(d) ? _days.remove(d) : _days.add(d),
              ),
            ),
        ],
      ),
      const SizedBox(height: 24),
      for (final (i, x) in _items.indexed) ...[
        _ItemForm(
          x,
          onChange: (v) => _set(i, v),
          onRemove: _items.length == 1
              ? null
              : () => setState(() => _items.removeAt(i)),
        ),
        const SizedBox(height: 12),
      ],
      if (_items.length < 6)
        CardButton.light(
          'Add an exercise',
          onTap: () => setState(() {
            final used = {for (final i in _items) i.exercise};
            _items.add(
              _fresh(
                Exercise.values.firstWhere(
                  (e) => !used.contains(e),
                  orElse: () => Exercise.arm,
                ),
              ),
            );
          }),
        ),
      const SizedBox(height: 24),
      Field('A note, if you like', _note, limit: 200, lines: 4),
      const SizedBox(height: 8),
      const Text(
        'Finished sessions stay as they were. The new plan counts from now on.',
        style: Look.small,
      ),
    ],
  );
}

class _ItemForm extends StatelessWidget {
  const _ItemForm(this.item, {required this.onChange, required this.onRemove});

  final PlanItem item;
  final ValueChanged<PlanItem> onChange;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final g = item.exercise.goals;
    PlanItem but({Exercise? e, Side? s, int? n, int? goal}) => PlanItem(
      e ?? item.exercise,
      s ?? item.side,
      n ?? item.repetitions,
      goal ?? (e == null || e == item.exercise ? item.goal : e.goals.usual),
    );
    return PaperCard(
      color: Room.of(item.exercise).wall,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in Exercise.values)
                Choice(
                  e.title,
                  on: e == item.exercise,
                  onTap: () => onChange(but(e: e)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in Side.values)
                Choice(
                  sideWords(item.exercise, s),
                  on: s == item.side,
                  onTap: () => onChange(but(s: s)),
                ),
            ],
          ),
          const SizedBox(height: 12),
          NumberRow(
            'Times',
            item.repetitions,
            '${item.repetitions}',
            from: 1,
            to: 30,
            step: 1,
            onChange: (n) => onChange(but(n: n)),
          ),
          NumberRow(
            'Goal',
            item.goal,
            '${item.goal}°',
            from: g.from,
            to: g.to,
            step: 5,
            onChange: (n) => onChange(but(goal: n)),
          ),
          if (onRemove != null)
            TextButton(
              onPressed: onRemove,
              style: TextButton.styleFrom(
                foregroundColor: Look.ink,
                minimumSize: const Size(48, 48),
                padding: EdgeInsets.zero,
                textStyle: Look.body.copyWith(
                  decoration: TextDecoration.underline,
                ),
              ),
              child: const Text('Remove this exercise'),
            ),
        ],
      ),
    );
  }
}

/// A number with less and more.
class NumberRow extends StatelessWidget {
  const NumberRow(
    this.label,
    this.value,
    this.shown, {
    required this.from,
    required this.to,
    required this.step,
    required this.onChange,
    super.key,
  });

  final String label;
  final int value;
  final String shown;
  final int from;
  final int to;
  final int step;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label, style: Look.body)),
      IconTap(
        Icons.remove,
        label: '$label, less',
        onTap: value <= from
            ? null
            : () => onChange((value - step).clamp(from, to)),
      ),
      SizedBox(
        width: 72,
        child: Semantics(
          liveRegion: true,
          label: '$label, $shown',
          excludeSemantics: true,
          child: Text(shown, textAlign: TextAlign.center, style: Look.head),
        ),
      ),
      IconTap(
        Icons.add,
        label: '$label, more',
        onTap: value >= to
            ? null
            : () => onChange((value + step).clamp(from, to)),
      ),
    ],
  );
}

class NewPatientPage extends StatefulWidget {
  const NewPatientPage({required this.desk, super.key});
  final PhysioDesk desk;

  @override
  State<NewPatientPage> createState() => _NewPatientPageState();
}

class _NewPatientPageState extends State<NewPatientPage> {
  final _name = TextEditingController();
  final _id = newId();
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final name = _name.text.trim();
    if (name.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await widget.desk.change((c) => c.addPatient(_id, name));
      if (!mounted) return;
      unawaited(
        Navigator.of(context).pushReplacement(
          FanRoute<void>((_) => PatientPage(desk: widget.desk, id: _id)),
        ),
      );
      return;
    } on Refused catch (e) {
      _problem = refusalWords(e.why);
    } on NoAnswer {
      _problem = 'No answer. Press again: nobody is added twice';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ReadingPage(
    title: 'A new patient',
    onBack: () => Navigator.of(context).pop(),
    actions: [
      CardButton(
        _busy ? 'One moment' : 'Add',
        onTap: _busy || _name.text.trim().isEmpty ? null : _add,
      ),
    ],
    children: [
      Field(
        'Name',
        _name,
        limit: 60,
        onChanged: (_) => setState(() {}),
        onDone: _add,
      ),
      if (_problem != null) ...[const SizedBox(height: 12), Note(_problem!)],
      const SizedBox(height: 12),
      const Text(
        'Next you write the plan, and get a code for the patient’s phone.',
        style: Look.small,
      ),
    ],
  );
}

class ShowCodePage extends StatelessWidget {
  const ShowCodePage(this.name, this.code, this.until, {super.key});
  final String name;
  final String code;
  final DateTime until;

  @override
  Widget build(BuildContext context) {
    final half = code.length ~/ 2;
    return ReadingPage(
      title: 'Code for ${firstName(name)}',
      under: 'They type it once, on their phone.',
      onBack: () => Navigator.of(context).pop(),
      children: [
        PaperCard(
          child: Semantics(
            label: code.split('').join(' '),
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SelectableText(
                '${code.substring(0, half)} ${code.substring(half)}',
                style: Look.title.copyWith(fontSize: 44, letterSpacing: 3),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'It works once, until ${dateWords(until.toLocal())}. A phone that is '
          'connected now is disconnected when the code is used. You can’t see '
          'the code again, only make a new one.',
          style: Look.body,
        ),
      ],
    );
  }
}

class _ForgetPage extends StatelessWidget {
  const _ForgetPage(this.name);
  final String name;

  @override
  Widget build(BuildContext context) => ReadingPage(
    title: 'Delete $name?',
    onBack: () => Navigator.of(context).pop(false),
    actions: [
      CardButton(
        'Delete everything',
        onTap: () => Navigator.of(context).pop(true),
      ),
      CardButton.light(
        'Keep the file',
        onTap: () => Navigator.of(context).pop(false),
      ),
    ],
    children: const [
      Text(
        'The plans, all sessions and everything about pain are deleted from '
        'the clinic, and the phone is disconnected. The copy on their phone '
        'goes the next time they open the app with signal. This can’t be '
        'undone.',
        style: Look.body,
      ),
    ],
  );
}

/// For a physio with an account.
class SignInPage extends StatefulWidget {
  const SignInPage({required this.onSignIn, required this.onBack, super.key});

  /// False: the two do not belong together. Throws [NoAnswer].
  final Future<bool> Function(String email, String password) onSignIn;
  final VoidCallback onBack;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  final _email = TextEditingController(), _pass = TextEditingController();
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    // The keyboard's own button also comes here.
    if (_busy || _email.text.trim().isEmpty || _pass.text.isEmpty) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      if (await widget.onSignIn(_email.text.trim(), _pass.text)) return;
      _problem = 'E-mail and password don’t match';
    } on NoAnswer {
      _problem = 'No answer. Check your connection';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ReadingPage(
    title: 'For physios',
    onBack: widget.onBack,
    actions: [CardButton('Sign in', onTap: _busy ? null : _go)],
    children: [
      Field('E-mail', _email, email: true),
      const SizedBox(height: 12),
      Field('Password', _pass, hidden: true, onDone: _go),
      if (_problem != null) ...[const SizedBox(height: 12), Note(_problem!)],
    ],
  );
}

/// The first time a physio signs in.
class ClinicPage extends StatefulWidget {
  const ClinicPage({required this.onOpen, required this.onBack, super.key});
  final Future<void> Function(String name, String clinic) onOpen;
  final VoidCallback onBack;

  @override
  State<ClinicPage> createState() => _ClinicPageState();
}

class _ClinicPageState extends State<ClinicPage> {
  final _name = TextEditingController(), _clinic = TextEditingController();
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _clinic.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    setState(() => _busy = true);
    try {
      await widget.onOpen(_name.text.trim(), _clinic.text.trim());
      return;
    } on Refused catch (e) {
      _problem = refusalWords(e.why);
    } on NoAnswer {
      _problem = 'No answer. Check your connection';
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => ReadingPage(
    title: 'Your clinic',
    under: 'Your patients see both names.',
    onBack: widget.onBack,
    actions: [
      CardButton(
        'Open',
        onTap: _busy || _name.text.trim().isEmpty || _clinic.text.trim().isEmpty
            ? null
            : _go,
      ),
    ],
    children: [
      Field('Your name', _name, limit: 60, onChanged: (_) => setState(() {})),
      const SizedBox(height: 12),
      Field('Clinic', _clinic, limit: 60, onChanged: (_) => setState(() {})),
      if (_problem != null) ...[const SizedBox(height: 12), Note(_problem!)],
    ],
  );
}
