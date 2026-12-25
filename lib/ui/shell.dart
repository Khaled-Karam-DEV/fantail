import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/demo.dart';
import '../app/patient_desk.dart';
import '../app/physio_desk.dart';
import '../app/reminder.dart';
import '../app/store.dart';
import '../app/voice.dart';
import '../data/clinic.dart';
import '../data/cloud.dart';
import '../data/models.dart';
import '../data/wire.dart';
import '../motion/body.dart';
import '../motion/eyes.dart';
import 'exercise_page.dart';
import 'look.dart';
import 'paper.dart';
import 'parts.dart';
import 'patient_pages.dart';
import 'physio_pages.dart';
import 'start_page.dart';
import 'words.dart';

/// What the app gets from the phone. The tests give it something else.
class Parts {
  const Parts({
    required this.store,
    this.cloud,
    this.bell,
    this.voice = const SilentVoice(),
    this.camera,
    this.awake,
    this.settings,
    this.zone = _utc,
  });

  final Store store;

  final Cloud? cloud;
  final Bell? bell;
  final Voice voice;
  final Eyes Function(PlanItem)? camera;
  final void Function(bool on)? awake;
  final VoidCallback? settings;

  /// The phone's time zone, like Europe/London.
  final Future<String> Function() zone;

  static Future<String> _utc() async => 'UTC';
}

/// Decides who is looking: nobody yet, a visitor of the demo, a patient or a
/// physio.
class Shell extends StatefulWidget {
  const Shell(this.parts, {super.key});
  final Parts parts;

  @override
  State<Shell> createState() => _ShellState();
}

enum _Ask { nothing, code, signIn, clinic }

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  Demo? _demo;
  PatientDesk? _patient;
  Reminder? _reminder;
  PhysioDesk? _physio;
  _Ask _ask = _Ask.nothing;
  bool _busy = true;

  Parts get _p => widget.parts;

  /// Kept apart, so the demo never touches a real patient's things.
  late final Store _demoStore = OwnStore(_p.store, 'demo');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_open());
  }

  /// Goes on as whoever used this phone last, also without signal.
  Future<void> _open() async {
    final cloud = _p.cloud;
    if (cloud != null && cloud.signedIn) {
      final kept = await _p.store.read('me');
      if (kept is Map) {
        await _bePatient(cloud, Me.read(kept.cast()) as PatientMe);
      } else {
        try {
          await _enter(cloud);
        } on NoAnswer {
          // The start page is there, and signing in again works.
        }
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _enter(Cloud cloud) async {
    final me = await Clinic(cloud).whoAmI();
    switch (me) {
      case PatientMe():
        await _p.store.write('me', me.toJson());
        await _bePatient(cloud, me);
      case PhysioMe():
        // The patient who had this phone before is not coming back by itself.
        await _p.store.write('me', null);
        try {
          await _p.bell?.ring(const [], '', '');
        } on Object {
          // A phone without reminders.
        }
        _physio = PhysioDesk(Clinic(cloud), me);
        // Or signing out would lead back to the door they came through.
        _ask = _Ask.nothing;
        unawaited(_physio!.refresh());
      case Stranger():
        _ask = _ask == _Ask.signIn ? _Ask.clinic : _Ask.nothing;
    }
    if (mounted) setState(() {});
  }

  Future<void> _bePatient(Wire wire, PatientMe me) async {
    final own = OwnStore(_p.store, me.id);
    final desk = PatientDesk(Clinic(wire), own, me);
    unawaited(desk.open());
    final r = Reminder(desk, own, _p.bell);
    unawaited(r.open());
    if (mounted) {
      setState(() {
        _patient = desk;
        _reminder = r;
        _ask = _Ask.nothing;
      });
    }
  }

  Future<void> _startDemo() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _openDemo();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openDemo() async {
    final demo = await Demo.open(_demoStore);
    final patient = PatientDesk(
      demo.patientSide,
      _demoStore,
      await demo.patientSide.whoAmI() as PatientMe,
    );
    final physio = PhysioDesk(
      demo.physioSide,
      await demo.physioSide.whoAmI() as PhysioMe,
    );
    await patient.open();
    await physio.refresh();
    final r = Reminder(patient, _demoStore, _p.bell);
    await r.open();
    demo.onChange = () {
      unawaited(physio.refresh());
      unawaited(patient.refresh());
    };
    if (!mounted) return;
    setState(() {
      _demo = demo;
      _patient = patient;
      _physio = physio;
      _reminder = r;
    });
  }

  Future<void> _endDemo({bool again = false}) async {
    final demo = _demo!..onChange = null;
    _close();
    setState(() {
      _demo = null;
      _you = false;
    });
    if (again) {
      await demo.startAgain();
      await _startDemo();
    } else {
      // Nobody wants to be reminded by a demo.
      await _demoStore.write('reminder', null);
      try {
        await _p.bell?.ring(const [], '', '');
      } on Object {
        // Nothing was planned.
      }
    }
  }

  void _close() {
    _reminder?.dispose();
    _patient?.dispose();
    _physio?.dispose();
    _reminder = null;
    _patient = null;
    _physio = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_patient?.outbox.send());
    unawaited(_patient?.refresh());
    unawaited(_physio?.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _demo?.onChange = null;
    _close();
    super.dispose();
  }

  /// The visitor of the demo stands in front of the phone, instead of Rosa.
  bool _you = false;

  Gear get _gear => _demo != null && !_you
      ? Gear(
          eyes: DemoEyes.new,
          voice: _p.voice,
          cloth: Cloth.rosa,
          awake: _p.awake,
        )
      : Gear(
          eyes: _p.camera ?? (_) => const NoEyes(),
          voice: _p.voice,
          explain: _p.camera != null,
          awake: _p.awake,
          settings: _p.settings,
        );

  Widget _door({
    required VoidCallback onBack,
    required Widget Function(VoidCallback back) page,
  }) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (popped, _) => popped ? null : onBack(),
    child: page(onBack),
  );

  void _toStart() => setState(() => _ask = _Ask.nothing);

  @override
  Widget build(BuildContext context) {
    final cloud = _p.cloud;
    if (_demo case final demo?) {
      return DemoFrame(
        key: ObjectKey(demo),
        demo: demo,
        patient: (onPhysio, onBusy) => PatientSide(
          desk: _patient!,
          reminder: _reminder!,
          gear: _gear,
          onPhysio: onPhysio,
          onBusy: onBusy,
        ),
        physio: PageStack(child: PatientsPage(desk: _physio!)),
        you: _you,
        onYou: _p.camera == null ? null : (v) => setState(() => _you = v),
        onAgain: () => _endDemo(again: true),
        onLeave: _endDemo,
      );
    }
    if (_ask == _Ask.code && cloud != null) {
      return _door(
        onBack: _toStart,
        page: (back) => CodePage(
          onBack: back,
          onCode: (code) async {
            await cloud.beNobody();
            try {
              await Clinic(cloud).useCode(code);
            } on Refused {
              // It may have worked the last time, and only the answer was lost.
              if (await Clinic(cloud).whoAmI() is! PatientMe) rethrow;
            }
            _close();
            await _enter(cloud);
          },
        ),
      );
    }
    if (_patient case final desk?) {
      return PatientSide(
        desk: desk,
        reminder: _reminder!,
        gear: _gear,
        onNewCode: () => setState(() => _ask = _Ask.code),
      );
    }
    if (_physio case final desk?) {
      return PageStack(
        child: PatientsPage(
          desk: desk,
          onLeave: () {
            // The names go first. The server may take its time.
            setState(_close);
            unawaited(cloud!.signOut());
          },
        ),
      );
    }
    return switch (_ask) {
      _Ask.signIn => _door(
        onBack: _toStart,
        page: (back) => SignInPage(
          onBack: back,
          onSignIn: (email, password) async {
            if (!await cloud!.signIn(email, password)) return false;
            await _enter(cloud);
            return true;
          },
        ),
      ),
      _Ask.clinic => _door(
        onBack: () {
          _toStart();
          unawaited(cloud!.signOut());
        },
        page: (back) => ClinicPage(
          onBack: back,
          onOpen: (name, clinic) async {
            await Clinic(cloud!).openClinic(name, clinic, await _p.zone());
            await _enter(cloud);
          },
        ),
      ),
      _ => StartPage(
        onDemo: _startDemo,
        note: _p.camera == null ? cameraIsInTheApp : null,
        onCode: cloud == null ? null : () => setState(() => _ask = _Ask.code),
        onPhysio: cloud == null
            ? null
            : () => setState(() => _ask = _Ask.signIn),
      ),
    };
  }
}

/// Nothing that could see: this build has no camera.
class NoEyes implements Eyes {
  const NoEyes();
  @override
  bool get stays => true;
  @override
  Future<void> open(
    Stopwatch watch,
    void Function(int ms, Body? body) seen,
  ) async => throw const EyesClosed(WhyClosed.notHere);
  @override
  Future<void> close() async {}
}

/// One side of the app with its own pages on top of each other.
class PageStack extends StatefulWidget {
  const PageStack({required this.child, super.key});
  final Widget child;

  @override
  State<PageStack> createState() => _PageStackState();
}

class _PageStackState extends State<PageStack> {
  final _nav = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => NavigatorPopHandler(
    enabled: _InFront.of(context),
    onPopWithResult: (_) {
      // Every side hears the button, also one that does not want it.
      if (_InFront.of(context)) unawaited(_nav.currentState?.maybePop());
    },
    // A page hides everything before it from a screen reader. This keeps that
    // inside: the demo's tabs and its other side are next to these pages.
    child: Semantics(
      container: true,
      explicitChildNodes: true,
      child: ClipRect(
        child: Navigator(
          key: _nav,
          // From the last button on to what is around these pages.
          routeTraversalEdgeBehavior: TraversalEdgeBehavior.parentScope,
          pages: [MaterialPage<void>(child: widget.child)],
          onDidRemovePage: (_) {},
        ),
      ),
    ),
  );
}

/// Which side of the demo the phone's back button belongs to.
class _InFront extends InheritedWidget {
  const _InFront({required this.yes, required super.child});
  final bool yes;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InFront>()?.yes ?? true;

  @override
  bool updateShouldNotify(_InFront o) => o.yes != yes;
}

class PatientSide extends StatelessWidget {
  const PatientSide({
    required this.desk,
    required this.reminder,
    required this.gear,
    this.onPhysio,
    this.onBusy,
    this.onNewCode,
    super.key,
  });

  final PatientDesk desk;
  final Reminder reminder;
  final Gear gear;
  final VoidCallback? onPhysio;

  /// While exercising nothing else should be on the screen.
  final ValueChanged<bool>? onBusy;
  final VoidCallback? onNewCode;

  @override
  Widget build(BuildContext context) => PageStack(
    child: Builder(
      builder: (context) {
        final nav = Navigator.of(context);
        return TodayPage(
          desk: desk,
          onNewCode: onNewCode,
          onWeeks: () => nav.push(
            FanRoute<void>((_) => WeeksPage(desk: desk, onBack: nav.pop)),
          ),
          onReminder: () => nav.push(
            FanRoute<void>(
              (_) => ReminderPage(reminder: reminder, onBack: nav.pop),
            ),
          ),
          onStart: () async {
            onBusy?.call(true);
            await nav.push(
              FanRoute<void>(
                (_) => ExercisePage(
                  desk: desk,
                  gear: gear,
                  onClose: nav.pop,
                  onPhysio: onPhysio == null
                      ? null
                      : () {
                          nav.pop();
                          onPhysio!();
                        },
                ),
              ),
            );
            onBusy?.call(false);
          },
        );
      },
    ),
  );
}

/// The demo shows both sides: next to each other when there is room, and one
/// tap apart on a phone.
class DemoFrame extends StatefulWidget {
  const DemoFrame({
    required this.demo,
    required this.patient,
    required this.physio,
    required this.you,
    required this.onYou,
    required this.onAgain,
    required this.onLeave,
    super.key,
  });

  final Demo demo;
  final Widget Function(VoidCallback? onPhysio, ValueChanged<bool> onBusy)
  patient;
  final Widget physio;

  /// The camera counts the visitor. [onYou] is null where there is no camera.
  final bool you;
  final ValueChanged<bool>? onYou;
  final VoidCallback onAgain;
  final VoidCallback onLeave;

  @override
  State<DemoFrame> createState() => _DemoFrameState();
}

class _DemoFrameState extends State<DemoFrame> {
  bool _physio = false;
  bool _busy = false;
  final _one = GlobalKey(), _two = GlobalKey();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final both = box.maxWidth >= 900;
      final bar = !_busy || both;
      final patient = KeyedSubtree(
        key: _one,
        child: _side(
          false,
          widget.patient(
            both ? null : () => setState(() => _physio = true),
            (b) => setState(() => _busy = b),
          ),
        ),
      );
      final physio = KeyedSubtree(key: _two, child: _side(true, widget.physio));
      return Material(
        color: Look.straw,
        child: Column(
          children: [
            if (bar) _bar(both),
            Expanded(
              // The bar already stands below the clock.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: bar,
                child: both
                    ? Row(
                        children: [
                          Expanded(child: patient),
                          Container(width: 2, color: Look.strawDeep),
                          Expanded(child: physio),
                        ],
                      )
                    : IndexedStack(
                        index: _physio ? 1 : 0,
                        sizing: StackFit.expand,
                        children: [
                          ExcludeFocus(
                            excluding: _physio,
                            child: HeroMode(enabled: !_physio, child: patient),
                          ),
                          ExcludeFocus(
                            excluding: !_physio,
                            child: HeroMode(enabled: _physio, child: physio),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      );
    },
  );

  /// The side that was touched last is in front, also next to each other.
  Widget _side(bool physio, Widget child) => Listener(
    onPointerDown: (_) {
      if (_physio != physio) setState(() => _physio = physio);
    },
    child: _InFront(yes: _physio == physio, child: child),
  );

  Widget _bar(bool both) => AnnotatedRegion(
    value: const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
    child: Material(
      color: Look.ink,
      child: SafeArea(
        bottom: false,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                if (both) ...[
                  Expanded(child: _name('Rosa, a patient')),
                  Expanded(child: _name('Ines, the physio')),
                ] else ...[
                  Expanded(child: _tab('Rosa, patient', false)),
                  Expanded(child: _tab('Ines, physio', true)),
                ],
                IconButton(
                  tooltip: 'About this demo',
                  focusColor: const Color(0x55FFF7EA),
                  icon: const Icon(Icons.more_vert, color: Look.paper),
                  constraints: const BoxConstraints.tightFor(
                    width: 56,
                    height: 56,
                  ),
                  onPressed: _more,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _name(String s) => Padding(
    padding: const EdgeInsets.only(left: Look.page),
    child: Text(s, maxLines: 1, style: Look.body.copyWith(color: Look.paper)),
  );

  Widget _tab(String s, bool physio) {
    final on = physio == _physio;
    return Semantics(
      button: true,
      selected: on,
      child: InkWell(
        onTap: () => setState(() => _physio = physio),
        focusColor: const Color(0x55FFF7EA),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: on ? Look.saffron : Colors.transparent,
                width: 4,
              ),
            ),
          ),
          child: Text(
            s,
            maxLines: 1,
            style: Look.body.copyWith(
              color: on ? Look.paper : const Color(0xFFD9C7DC),
            ),
          ),
        ),
      ),
    );
  }

  Widget _switch(
    String title,
    String text,
    bool on,
    ValueChanged<bool> onChanged,
  ) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title, style: Look.head),
    subtitle: Text(text, style: Look.small),
    activeThumbColor: Look.paper,
    activeTrackColor: Look.teal,
    inactiveThumbColor: Look.ink,
    inactiveTrackColor: Look.strawDeep,
    value: on,
    onChanged: onChanged,
  );

  void _more() {
    var you = widget.you;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: Look.straw,
        isScrollControlled: true,
        constraints: const BoxConstraints(maxWidth: 600),
        builder: (sheet) => StatefulBuilder(
          builder: (_, set) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Look.page),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('A demo', style: Look.title),
                  const SizedBox(height: 8),
                  const Text(
                    'The clinic and everybody in it are invented. Rosa moves from '
                    'prepared movements, and they are counted by the same code '
                    'that counts the camera. Everything stays on this device.',
                    style: Look.body,
                  ),
                  const SizedBox(height: 8),
                  if (widget.onYou case final on?)
                    _switch(
                      'Count me',
                      'Your own camera instead of Rosa. No picture is saved or '
                          'sent',
                      you,
                      (v) {
                        set(() => you = v);
                        on(v);
                      },
                    )
                  else
                    const Text(cameraIsInTheApp, style: Look.body),
                  _switch(
                    'Rosa has signal',
                    'Turn it off, finish a session, and turn it on again',
                    widget.demo.signal,
                    (v) => set(() => widget.demo.signal = v),
                  ),
                  const SizedBox(height: 12),
                  CardButton(
                    'Start the demo again',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      widget.onAgain();
                    },
                  ),
                  const SizedBox(height: 8),
                  CardButton.light(
                    'Leave the demo',
                    onTap: () {
                      Navigator.of(sheet).pop();
                      widget.onLeave();
                    },
                  ),
                  const SizedBox(height: 8),
                  const LicencesLink(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
