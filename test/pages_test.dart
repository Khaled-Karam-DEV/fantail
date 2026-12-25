import 'package:fantail/app/patient_desk.dart';
import 'package:fantail/app/physio_desk.dart';
import 'package:fantail/app/reminder.dart';
import 'package:fantail/app/store.dart';
import 'package:fantail/app/voice.dart';
import 'package:fantail/data/clinic.dart';
import 'package:fantail/data/models.dart';
import 'package:fantail/data/wire.dart';
import 'package:fantail/main.dart';
import 'package:fantail/motion/body.dart';
import 'package:fantail/motion/counter.dart';
import 'package:fantail/motion/exercises.dart';
import 'package:fantail/ui/exercise_page.dart';
import 'package:fantail/ui/patient_pages.dart';
import 'package:fantail/ui/physio_pages.dart';
import 'package:fantail/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kit.dart';

class Spoken implements Voice {
  final words = <String>[];
  @override
  void say(String w) => words.add(w);
  @override
  void stop() {}
}

class FakeBell implements Bell {
  FakeBell({this.ok = true});
  final bool ok;
  List<DateTime> times = const [];
  @override
  Future<bool> allow() async => ok;
  @override
  Future<void> ring(List<DateTime> t, String title, String text) async =>
      times = t;
}

/// One file, until the clinic closes it.
class _Closing implements Wire {
  bool closed = false;

  /// The newest plan is from a later version.
  bool odd = false;

  /// And there is no older one.
  bool alone = false;
  @override
  Future<Object?> call(String name, Json args) async {
    if (closed) throw const Refused(Refusal.notYours);
    final f = {
      ...PatientFile(
        id: 'a',
        name: 'Rosa',
        connected: true,
        today: DateTime.utc(2026, 12, 15),
        sessions: const [],
        plans: [
          Plan(
            id: 'p',
            version: 1,
            weekdays: const [1],
            note: '',
            day: DateTime.utc(2026, 12, 13),
            items: const [PlanItem(Exercise.arm, Side.right, 2, 95)],
          ),
        ],
      ).toJson(),
    };
    if (odd) {
      f['plans'] = [
        if (!alone) ...f['plans']! as List<Object?>,
        {'id': 'x', 'kind': 'new'},
      ];
    }
    return name == 'patient_files' ? [f] : f;
  }
}

/// The app with an open demo.
Future<void> openDemo(
  WidgetTester t, {
  Store? store,
  Voice voice = const SilentVoice(),
  Bell? bell,
}) async {
  await t.pumpWidget(
    RepaintBoundary(
      key: whole,
      child: FantailApp(
        Parts(store: store ?? MemoryStore(), voice: voice, bell: bell),
        key: UniqueKey(),
      ),
    ),
  );
  await pass(t, 1600);
  await t.tap(find.text('Try it, no sign-up'));
  await pass(t, 1500);
}

Future<void> tap(WidgetTester t, Finder f, [int ms = 700]) async {
  // Lists only build what is near.
  for (var i = 0; i < 12 && f.evaluate().isEmpty; i++) {
    final list = find.byType(ListView).hitTestable().last;
    await t.drag(list, const Offset(0, -300));
    await pass(t, 300);
  }
  await t.ensureVisible(f);
  await pass(t, 100);
  await t.tap(f);
  await pass(t, ms);
}

/// Waits until [f] is there, at most [seconds].
Future<void> until(WidgetTester t, Finder f, {int seconds = 60}) async {
  for (var i = 0; i < seconds * 10 && f.evaluate().isEmpty; i++) {
    await pass(t, 100);
  }
  expect(f, findsWidgets);
}

void main() {
  testWidgets('pain: stopped at once, and the physio sees where', (t) async {
    await phone(t);
    final voice = Spoken();
    await openDemo(t, voice: voice);
    await picture(t, 'today');
    await tap(t, find.text('Start'), 3000);
    await t.tap(find.text('It hurts'));
    // The second tap in the same moment changes nothing.
    await t.tap(find.text('It hurts'), warnIfMissed: false);
    await pass(t, 1200);
    expect(voice.words.last, 'Stop. Rest now');
    expect(find.text('Ines can see it now.'), findsOneWidget);
    await picture(t, 'hurt');
    await tap(t, find.text('Shoulder'));
    await picture(t, 'hurt-place');
    await tap(t, find.text('See what Ines sees'), 1200);
    expect(find.text('It hurt today, shoulder'), findsOneWidget);
    await picture(t, 'patients');
    await tap(t, find.text('Rosa Lindqvist'));
    await picture(t, 'patient');
    await tap(t, find.text('Open the session'));
    expect(find.textContaining('went to about'), findsOneWidget);
    await picture(t, 'session');
    await tap(t, find.byTooltip('Back').last);
    await tap(t, find.text('Mark as seen'));
    expect(find.text('Mark as seen'), findsNothing);
  });

  testWidgets('a whole session by itself, with the half ones not counted', (
    t,
  ) async {
    await phone(t);
    final voice = Spoken();
    await openDemo(t, voice: voice);
    await tap(t, find.text('Start'), 100);
    await until(t, find.text('Too low, not counted'));
    await picture(t, 'too-low');
    await until(t, find.text('Next: Side leg raise'));
    expect(voice.words, contains('4. Next: Side leg raise'));
    await pass(t, 7600);
    await picture(t, 'leg');
    await until(t, find.text('Next: Knee straighten'));
    await pass(t, 6700);
    await picture(t, 'knee');
    await until(t, find.text('Done for today'));
    await pass(t, 1000);
    expect(find.text('Ines can see it now.'), findsOneWidget);
    expect(find.text('4 of 4'), findsOneWidget);
    expect(find.text('3 of 3'), findsNWidgets(2));
    await picture(t, 'finished');
    await tap(t, find.text('Back to today'));
    expect(find.text('Do them anyway'), findsOneWidget);
    expect(find.text('Done 3 of 3 days'), findsOneWidget);
    await picture(t, 'today-done');
    await tap(t, find.byTooltip('Your weeks'));
    await picture(t, 'weeks');
    await t.drag(find.text('Your weeks'), const Offset(0, -620));
    await pass(t);
    await picture(t, 'weeks-2');
  }, skip: false);

  testWidgets('each wish of the visitor gets its own answer', (t) async {
    await phone(t);
    await openDemo(t);
    await tap(t, find.text('Start'), 1000);
    for (final (wish, answer) in [
      ('Too fast', 'Too fast, not counted'),
      ('Too low', 'Too low, not counted'),
      ('Slow', 'That’s it'),
      ('Shaky', 'That’s it'),
    ]) {
      await tap(t, find.text(wish), 100);
      await until(t, find.text(answer), seconds: 20);
    }
    await tap(t, find.text('Walk off'), 100);
    await until(t, find.textContaining('I can’t see your'), seconds: 12);
    await picture(t, 'walked-off');
    await tap(t, find.byTooltip('Turn the voice off'), 100);
    expect(find.byTooltip('Turn the voice on'), findsOneWidget);
    await tap(t, find.byTooltip('Skip this exercise'), 100);
    expect(find.text('Side leg raise'), findsWidgets);
    await tap(t, find.byTooltip('Stop and save'));
    expect(find.text('Saved as far as you got'), findsOneWidget);
    // Stopping may have had a reason.
    expect(find.text('It hurts'), findsOneWidget);
    await tap(t, find.text('Back to today'));
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('without signal nothing is lost and nothing is promised', (
    t,
  ) async {
    await phone(t);
    await openDemo(t);
    await tap(t, find.byTooltip('About this demo'));
    await picture(t, 'demo-menu');
    await tap(t, find.byType(Switch));
    await t.tapAt(const Offset(200, 60));
    await pass(t, 600);
    await tap(t, find.text('Start'), 2500);
    await tap(t, find.text('It hurts'), 1000);
    expect(find.textContaining('Ines doesn’t know yet'), findsOneWidget);
    await picture(t, 'hurt-offline');
    await tap(t, find.text('Back to today'));
    expect(find.textContaining('1 session waiting for signal'), findsOneWidget);
    await picture(t, 'today-offline');
    await tap(t, find.byTooltip('About this demo'));
    await tap(t, find.byType(Switch));
    await t.tapAt(const Offset(200, 60));
    await pass(t, 31000);
    expect(find.textContaining('waiting for signal'), findsNothing);
    await tap(t, find.text('Ines, physio'));
    expect(find.text('It hurt today'), findsOneWidget);
  });

  testWidgets('the physio writes a plan, and the patient has it', (t) async {
    await phone(t);
    await openDemo(t);
    await tap(t, find.text('Ines, physio'));
    await tap(t, find.text('Rosa Lindqvist'));
    await tap(t, find.text('Change the plan'));
    await picture(t, 'plan');
    await tap(t, find.byTooltip('Times, more').first, 100);
    await tap(t, find.byTooltip('Goal, less').first, 100);
    await tap(t, find.text('Remove this exercise').last, 100);
    await t.enterText(find.byType(TextField), 'New note');
    await tap(t, find.text('Send to Rosa'), 1200);
    expect(
      find.text('Side arm raise, right: 5 times, to 115°'),
      findsOneWidget,
    );
    await tap(t, find.text('Rosa, patient'), 900);
    expect(find.text('Right arm, 5 times, to 115°'), findsOneWidget);
    expect(find.text('New note'), findsOneWidget);
    expect(find.text('Knee straighten'), findsNothing);
  });

  testWidgets('a new patient, a code, and gone again', (t) async {
    await phone(t);
    await openDemo(t);
    await tap(t, find.text('Ines, physio'));
    await tap(t, find.text('Add a patient'));
    await t.enterText(
      find.byType(TextField),
      'Maximiliane-Alexandra von Hohenstein-Rothenburg',
    );
    await pass(t, 100);
    await tap(t, find.text('Add'), 900);
    await picture(t, 'new-patient');
    await tap(t, find.text('Code for a phone'), 900);
    expect(find.textContaining('It works once'), findsOneWidget);
    await picture(t, 'code');
    await tap(t, find.byTooltip('Back').last);
    await tap(t, find.text('Delete this patient'));
    await picture(t, 'delete');
    await tap(t, find.text('Delete everything'), 1200);
    expect(find.text('Add a patient'), findsOneWidget);
    expect(find.textContaining('Maximiliane'), findsNothing);
  });

  testWidgets('"Keep the file" keeps the file', (t) async {
    await phone(t);
    await openDemo(t);
    await tap(t, find.text('Ines, physio'));
    await tap(t, find.text('Tobias Adeyemi'));
    await tap(t, find.text('Delete this patient'));
    await tap(t, find.text('Keep the file'), 1500);
    expect(find.text('Delete this patient'), findsOneWidget);
    await t.binding.handlePopRoute();
    await pass(t, 900);
    expect(find.text('Tobias Adeyemi'), findsOneWidget);
  });

  testWidgets('the demo keeps its things apart, and stops reminding', (
    t,
  ) async {
    await phone(t);
    final store = MemoryStore();
    final bell = FakeBell();
    await openDemo(t, store: store, bell: bell);
    await tap(t, find.byTooltip('Reminder'));
    await tap(t, find.text('19:00'));
    expect(bell.times, isNotEmpty);
    expect(store.data, isNotEmpty);
    expect(store.data.keys.where((k) => !k.startsWith('demo.')), isEmpty);
    await t.binding.handlePopRoute();
    await pass(t, 900);
    await tap(t, find.byTooltip('About this demo'));
    await tap(t, find.text('Leave the demo'));
    expect(find.text('Try it, no sign-up'), findsOneWidget);
    expect(bell.times, isEmpty);
    expect(store.data['demo.reminder'], isNull);
  });

  testWidgets('a session shows the goal it had, not the one of today', (
    t,
  ) async {
    await phone(t);
    const asked = PlanItem(Exercise.arm, Side.right, 2, 95);
    final day = DateTime.utc(2026, 12, 9);
    await t.pumpWidget(
      MaterialApp(
        home: SessionPage(
          name: 'Rosa',
          session: Session(
            id: 'a',
            plan: 'b',
            day: day,
            ending: Ending.left,
            started: day,
            finished: day,
            items: const [
              DoneItem(asked, [Move(97, 2000, MoveKind.full)]),
            ],
          ),
        ),
      ),
    );
    expect(find.textContaining('1 of 2, goal 95°'), findsOneWidget);
  });

  testWidgets('a week counts from the day of the first plan', (t) async {
    await phone(t);
    PatientFile file(DateTime sent) => PatientFile(
      id: 'a',
      name: 'Rosa',
      connected: true,
      today: DateTime.utc(2026, 12, 15),
      sessions: const [],
      plans: [
        Plan(
          id: 'p',
          version: 1,
          weekdays: const [1],
          note: '',
          day: sent,
          items: const [PlanItem(Exercise.arm, Side.right, 2, 95)],
        ),
      ],
    );
    for (final (sent, last) in [(13, findsOneWidget), (14, findsNothing)]) {
      await t.pumpWidget(
        MaterialApp(
          home: Material(
            child: ListView(
              children: progress(file(DateTime.utc(2026, 12, sent))),
            ),
          ),
        ),
      );
      expect(find.text('This week'), findsOneWidget);
      expect(find.text('Last week'), last);
    }
  });

  testWidgets('a screen reader finds both sides and the menu', (t) async {
    final on = t.ensureSemantics();
    await phone(t);
    await openDemo(t);
    expect(find.semantics.byLabel('Rosa, patient'), findsOne);
    expect(find.semantics.byLabel('Ines, physio'), findsOne);
    expect(
      find.semantics.byPredicate((n) => n.tooltip == 'About this demo'),
      findsOne,
    );
    expect(find.semantics.byLabel('Start'), findsOne);
    // Next to each other, no side hides the other one.
    await phone(t, size: const Size(1280, 800));
    await pass(t, 900);
    expect(find.semantics.byLabel('Start'), findsOne);
    expect(find.semantics.byLabel('Add a patient'), findsOne);
    on.dispose();
  });

  testWidgets('a patient who is deleted while their weeks are open', (t) async {
    await phone(t);
    await openDemo(t);
    await tap(t, find.byTooltip('Your weeks'));
    await tap(t, find.text('Ines, physio'));
    await tap(t, find.text('Rosa Lindqvist'));
    await tap(t, find.text('Delete this patient'));
    await tap(t, find.text('Delete everything'), 1500);
    await tap(t, find.text('Rosa, patient'), 1500);
    expect(t.takeException(), isNull);
    expect(find.text('This phone is not connected any more'), findsOneWidget);
    await t.binding.handlePopRoute();
    await pass(t, 900);
    expect(find.text('This phone is not connected any more'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a file that is closed before "I’m ready"', (t) async {
    await phone(t);
    final wire = _Closing();
    final desk = PatientDesk(
      Clinic(wire),
      MemoryStore(),
      const PatientMe(
        id: 'a',
        name: 'Rosa',
        physio: 'Ines Calloway',
        clinic: 'Millrace Physio',
      ),
    );
    addTearDown(desk.dispose);
    await desk.open();
    expect(desk.canStart, isTrue);
    var closed = 0;
    await t.pumpWidget(
      MaterialApp(
        home: ExercisePage(
          desk: desk,
          gear: Gear(
            eyes: (_) => fail('no camera for a closed file'),
            explain: true,
          ),
          onClose: () => closed++,
        ),
      ),
    );
    wire.closed = true;
    await desk.refresh();
    await tap(t, find.text('I’m ready'));
    expect(closed, 1);
    expect(t.takeException(), isNull);
  });

  for (final alone in [false, true]) {
    testWidgets('a plan from a newer app asks for an update, alone $alone', (
      t,
    ) async {
      await phone(t);
      final bell = FakeBell();
      final desk = PatientDesk(
        Clinic(
          _Closing()
            ..odd = true
            ..alone = alone,
        ),
        MemoryStore(),
        const PatientMe(
          id: 'a',
          name: 'Rosa',
          physio: 'Ines Calloway',
          clinic: 'Millrace Physio',
        ),
      );
      addTearDown(desk.dispose);
      await desk.open();
      void no() {}
      await t.pumpWidget(
        MaterialApp(
          home: TodayPage(desk: desk, onStart: no, onWeeks: no, onReminder: no),
        ),
      );
      expect(find.text('Update the app'), findsOneWidget);
      expect(find.text('Start'), findsNothing);
      expect(desk.canStart, isFalse);
      final reminder = Reminder(desk, MemoryStore(), bell);
      addTearDown(reminder.dispose);
      await reminder.open();
      await reminder.choose(1140);
      expect(bell.times, isEmpty);
    });
  }

  testWidgets('the physio hears what can’t be shown', (t) async {
    await phone(t);
    final desk = PhysioDesk(
      Clinic(_Closing()..odd = true),
      const PhysioMe('Ines Calloway', 'Millrace Physio'),
    );
    addTearDown(desk.dispose);
    await desk.refresh();
    await t.pumpWidget(MaterialApp(home: PatientsPage(desk: desk)));
    expect(find.text('1 entry can’t be shown. Update the app'), findsOneWidget);
  });

  testWidgets('an address changed while the app is open changes nothing', (
    t,
  ) async {
    await phone(t);
    await openDemo(t);
    await t.binding.handlePushRoute('/nonsense/7');
    await pass(t, 900);
    expect(find.byType(Shell, skipOffstage: false), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('a wrong address leads to the start', (t) async {
    t.platformDispatcher.defaultRouteNameTestValue = '/nonsense/7?x=1';
    await phone(t);
    await t.pumpWidget(FantailApp(Parts(store: MemoryStore())));
    await pass(t, 1600);
    expect(find.text('Try it, no sign-up'), findsOneWidget);
    expect(find.byType(Shell, skipOffstage: false), findsOneWidget);
  });

  testWidgets('the licences name the model and the letters', (t) async {
    final names = {await for (final l in licences()) ...l.packages};
    expect(names, hasLength(2));
    await phone(t);
    await t.pumpWidget(FantailApp(Parts(store: MemoryStore())));
    await pass(t, 1600);
    await tap(t, find.text('Licences'));
    expect(find.byType(LicensePage), findsOneWidget);
  });

  testWidgets('the demo starts again as it was', (t) async {
    await phone(t);
    await openDemo(t);
    await tap(t, find.text('Start'), 2500);
    await tap(t, find.text('It hurts'), 1000);
    await tap(t, find.text('Back to today'));
    await tap(t, find.byTooltip('About this demo'));
    await tap(t, find.text('Start the demo again'), 2500);
    expect(find.text('Start'), findsOneWidget);
    await tap(t, find.text('Ines, physio'));
    expect(find.text('It hurt today'), findsNothing);
    await tap(t, find.byTooltip('About this demo'));
    await tap(t, find.text('Leave the demo'), 1000);
    expect(find.text('Try it, no sign-up'), findsOneWidget);
  });

  testWidgets('reminders follow the plan, and a no is explained', (t) async {
    await phone(t);
    final bell = FakeBell();
    await openDemo(t, bell: bell);
    await tap(t, find.byTooltip('Reminder'));
    expect(bell.times, isEmpty);
    await tap(t, find.text('19:00'));
    expect(find.text('At 19:00'), findsOneWidget);
    expect(bell.times.length, inInclusiveRange(11, 16));
    expect(bell.times.every((x) => x.hour == 19), isTrue);
    await picture(t, 'reminder');
    await tap(t, find.text('Off'));
    expect(bell.times, isEmpty);

    await openDemo(t, bell: FakeBell(ok: false));
    await tap(t, find.byTooltip('Reminder'));
    await tap(t, find.text('19:00'));
    expect(find.text('No reminder'), findsOneWidget);
    expect(find.textContaining('doesn’t let Fantail'), findsOneWidget);

    await openDemo(t);
    await tap(t, find.byTooltip('Reminder'));
    expect(find.textContaining('work in the Android app'), findsOneWidget);
  });

  testWidgets('every page fits small phones, large text and wide windows', (
    t,
  ) async {
    for (final (name, size, text) in [
      ('small', const Size(320, 568), 1.0),
      ('large-text', const Size(360, 740), 2.0),
      ('wide', const Size(1280, 800), 1.0),
      ('lying', const Size(844, 390), 1.0),
    ]) {
      await phone(t, size: size, text: text);
      await openDemo(t);
      await picture(t, '$name-today');
      final both = size.width >= 900;
      await tap(t, find.byTooltip('Your weeks'));
      await tap(t, find.byTooltip('Back').first);
      await tap(t, find.text('Start'), 3900);
      await picture(t, '$name-exercise');
      await tap(t, find.text('It hurts'), 1000);
      await picture(t, '$name-hurt');
      await tap(t, find.text('Back to today'));
      if (!both) await tap(t, find.text('Ines, physio'));
      await picture(t, '$name-patients');
      await tap(t, find.text('Rosa Lindqvist'));
      await tap(t, find.text('Change the plan'));
      await picture(t, '$name-plan');
      expect(t.takeException(), isNull, reason: name);
    }
  });

  testWidgets('a small phone with the largest text shows words first', (
    t,
  ) async {
    for (final size in const [Size(320, 568), Size(360, 740)]) {
      await phone(t, size: size, text: 2);
      await openDemo(t);
      await tap(t, find.text('Start'), 2500);
      await tap(t, find.byTooltip('Stop and save'));
      await picture(t, 'smallest-finished');
      expect(find.text('Nothing done yet').hitTestable(), findsOneWidget);
      expect(find.text('It hurts').hitTestable(), findsOneWidget);
      await tap(t, find.text('It hurts'), 1000);
      await picture(t, 'smallest-hurt');
      expect(find.text('Stopped. Rest now').hitTestable(), findsOneWidget);
      await tap(t, find.text('Back to today'));
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('with reduced motion nothing is missing', (t) async {
    await phone(t, still: true);
    await openDemo(t);
    await tap(t, find.text('Start'), 100);
    await until(t, find.text('That’s it'));
    // No flight: the number is there at once.
    expect(find.bySemanticsLabel('1 of 4'), findsOneWidget);
  });

  testWidgets('"It hurts" is there after the end, for one more word', (
    t,
  ) async {
    await phone(t);
    await openDemo(t);
    await tap(t, find.text('Start'), 100);
    await until(t, find.text('Side arm raise'));
    await until(t, find.bySemanticsLabel('1 of 4'));
    for (var i = 0; i < 3; i++) {
      await tap(t, find.byTooltip('Skip this exercise'));
    }
    await pass(t);
    expect(find.text('Ines can see it now.'), findsOneWidget);
    await picture(t, 'finished-hurts');
    await tap(t, find.text('It hurts'), 1500);
    await picture(t, 'hurt-after');
    await tap(t, find.text('Shoulder'));
    await tap(t, find.text('See what Ines sees'), 1200);
    expect(find.text('It hurt today, shoulder'), findsOneWidget);
    await tap(t, find.text('Rosa Lindqvist'));
    await tap(t, find.text('Open the session'));
    expect(find.text('Said afterwards that it hurt'), findsOneWidget);
    await picture(t, 'session-after');
  });

  testWidgets('the demo opens again after Rosa was deleted', (t) async {
    await phone(t);
    final store = MemoryStore();
    await openDemo(t, store: store);
    await tap(t, find.text('Ines, physio'));
    await tap(t, find.text('Rosa Lindqvist'));
    await tap(t, find.text('Delete this patient'));
    await tap(t, find.text('Delete everything'), 1200);
    await openDemo(t, store: store);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('the back button belongs to the side in front', (t) async {
    await phone(t);
    await openDemo(t);
    await tap(t, find.byTooltip('Your weeks'));
    await tap(t, find.text('Ines, physio'));
    await tap(t, find.text('Rosa Lindqvist'));
    await t.binding.handlePopRoute();
    await pass(t);
    expect(find.text('Add a patient'), findsOneWidget);
    await tap(t, find.text('Rosa, patient'));
    expect(find.text('Your weeks'), findsOneWidget);
    await t.binding.handlePopRoute();
    await pass(t);
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('side by side, back belongs to the side touched last', (t) async {
    await phone(t, size: const Size(1280, 800));
    await openDemo(t);
    await tap(t, find.byTooltip('Your weeks'));
    await tap(t, find.text('Rosa Lindqvist'));
    expect(find.text('Change the plan'), findsOneWidget);
    await t.binding.handlePopRoute();
    await pass(t);
    expect(find.text('Change the plan'), findsNothing);
    expect(find.text('Your weeks'), findsOneWidget);
  });

  testWidgets('the keyboard reaches both sides and the menu', (t) async {
    await phone(t);
    await openDemo(t);
    final seen = <String>{};
    for (var i = 0; i < 12; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await pass(t, 100);
      final at = primaryFocus!.context!;
      for (final name in ['Start', 'Ines, physio', 'Rosa, patient']) {
        final f = find.descendant(
          of: find.byElementPredicate((e) => e == at),
          matching: find.text(name),
        );
        if (f.evaluate().isNotEmpty) seen.add(name);
      }
    }
    expect(seen, {'Start', 'Ines, physio', 'Rosa, patient'});
  });
}
