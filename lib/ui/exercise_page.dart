import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../app/demo.dart';
import '../app/outbox.dart';
import '../app/patient_desk.dart';
import '../app/run.dart';
import '../app/voice.dart';
import '../data/models.dart';
import '../motion/body.dart';
import '../motion/clips.dart';
import '../motion/counter.dart';
import '../motion/eyes.dart';
import 'fans.dart';
import 'look.dart';
import 'paper.dart';
import 'parts.dart';
import 'stage.dart';
import 'words.dart';

/// What the exercise needs from outside.
class Gear {
  const Gear({
    required this.eyes,
    this.voice = const SilentVoice(),
    this.cloth = Cloth.you,
    this.explain = false,
    this.awake,
    this.settings,
  });

  final Eyes Function(PlanItem item) eyes;
  final Voice voice;
  final Cloth cloth;

  /// Say first how to put the phone, and that nothing is recorded.
  final bool explain;

  /// Keeps the screen on.
  final void Function(bool on)? awake;

  /// Opens the phone's settings of this app.
  final VoidCallback? settings;
}

/// The one screen that matters: every movement opens a fan.
class ExercisePage extends StatefulWidget {
  const ExercisePage({
    required this.desk,
    required this.gear,
    required this.onClose,
    this.onPhysio,
    super.key,
  });

  final PatientDesk desk;
  final Gear gear;
  final VoidCallback onClose;

  /// In the demo: look at the same thing from the other side.
  final VoidCallback? onPhysio;

  @override
  State<ExercisePage> createState() => _ExercisePageState();
}

class _Flight {
  _Flight(this.from, this.pin, this.radius, this.way, this.slot);
  final double from;
  final Offset pin;
  final double radius;
  final int way;
  final int slot;
  double t = 0;
}

class _ExercisePageState extends State<ExercisePage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  Run? _run;
  DemoEyes? _performer;
  late final Ticker _ticker;
  Duration _before = Duration.zero;

  /// Everything below moves on every frame, and only the painters look.
  final _frame = ValueNotifier(0);
  List<Spot>? _spots;
  double _opened = 0;
  Framing? _framing;
  double? _kept;
  double _snap = 1; // the flare after the goal, 0 to 1
  final _flights = <_Flight>[];

  /// Fans that have arrived in the row, and the number that is shown.
  int _landed = 0;
  int _ended = 0;
  int _index = 0;
  Place? _place;

  /// A small screen: the figure needs the room more than the number does.
  bool _tight = false;

  final _all = GlobalKey(), _stage = GlobalKey(), _row = GlobalKey();

  bool get _calm => MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Not at its first use: that could be in dispose, which is too late.
    _ticker = createTicker(_tick);
    if (!widget.gear.explain) _begin();
  }

  void _begin() {
    widget.gear.awake?.call(true);
    _run = Run(widget.desk, (item) {
      final e = widget.gear.eyes(item);
      _performer = e is DemoEyes ? e : null;
      return e;
    }, widget.gear.voice)..addListener(_news);
    _ticker.start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_run?.pause());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.gear.awake?.call(false);
    _ticker.dispose();
    _run?.dispose();
    _frame.dispose();
    super.dispose();
  }

  /// Something happened: a new picture, a finished movement, the next exercise.
  void _news() {
    final run = _run!;
    if (run.doing.index != _index) {
      _index = run.doing.index;
      _landed = 0;
      _flights.clear();
      _kept = _spots = _framing = null;
    }
    if (run.ended != _ended) {
      _ended = run.ended;
      if (run.last!.counted) _fly(run);
      _kept = null;
    } else if (run.reading.reached && _kept == null) {
      _kept = run.reading.opened;
      _snap = _calm ? 1 : 0;
    } else if (!run.reading.reached && !run.over) {
      _kept = null;
    }
    setState(() {});
  }

  void _fly(Run run) {
    final slot = run.counted - 1;
    final all = _all.currentContext?.findRenderObject() as RenderBox?;
    final stage = _stage.currentContext?.findRenderObject() as RenderBox?;
    final body = _shown;
    if (_calm || all == null || stage == null || body == null) {
      _landed = run.counted;
      return;
    }
    final p = _painter(run, body);
    final pin = p.place(
      body,
      run.item.exercise.pivot(run.item.side),
      stage.size,
    );
    _flights.add(
      _Flight(
        _kept ?? run.item.goal.toDouble(),
        stage.localToGlobal(pin, ancestor: all),
        p.fanRadius(body, stage.size),
        Framing.way(run.item.exercise, run.item.side),
        slot,
      ),
    );
  }

  Body? get _shown => _spots == null ? null : Body(0, _spots!);

  void _tick(Duration now) {
    final run = _run!;
    final dt = min(.1, (now - _before).inMicroseconds / 1e6);
    _before = now;
    // Whoever said that it hurts has walked over by now. What is shown is the
    // movement that hurt.
    final h = run.hurt;
    final target = h == null
        ? run.body
        : pose(0, run.item.exercise, run.item.side, max(12, h.degrees / 1));
    if (target != null && (h != null || !run.over)) {
      // Glide between two pictures of the camera instead of jumping.
      final t = 1 - exp(-dt / .045);
      final old = _spots;
      _spots = [
        for (final (i, s) in target.spots.indexed)
          old == null
              ? s
              : Spot(
                  old[i].x + (s.x - old[i].x) * t,
                  old[i].y + (s.y - old[i].y) * t,
                  s.sure,
                ),
      ];
      final open = h?.degrees.toDouble() ?? run.reading.opened;
      _opened += (open - _opened) * t;
      final around = Framing.around(target, run.item.exercise, run.item.side);
      _framing = _framing?.toward(around, 1 - exp(-dt / .9)) ?? around;
      if (_kept case final k?) _kept = min(178, max(k, _opened));
    }
    _snap = min(1, _snap + dt / .24);
    for (final f in [..._flights]) {
      f.t += dt / .5;
      if (f.t >= 1) {
        _flights.remove(f);
        setState(() => _landed = max(_landed, f.slot + 1));
      }
    }
    _frame.value++;
  }

  StagePainter _painter(Run run, Body? body) {
    final item = run.item;
    final nobody = body == null || run.reading.unseen is Nobody && !run.over;
    return StagePainter(
      body: nobody ? pose(0, item.exercise, item.side, 2) : body,
      ghost: nobody,
      exercise: item.exercise,
      side: item.side,
      goal: item.goal,
      cloth: widget.gear.cloth,
      opened: run.hurts ? max(_opened, 14) : _opened,
      kept: run.hurts ? null : _kept,
      flare: sin(pi * _snap),
      hurtAt: run.hurts ? max(_opened, 12) : null,
      sore: _place,
      frame: nobody
          ? Framing.around(
              pose(0, item.exercise, item.side, 2),
              item.exercise,
              item.side,
            )
          : _framing ?? const Framing(),
      showGoal: !run.hurts,
    );
  }

  @override
  Widget build(BuildContext context) {
    final run = _run;
    if (run == null) {
      return ExplainPage(
        // The file can have been closed while this was read.
        onReady: () =>
            widget.desk.canStart ? setState(_begin) : widget.onClose(),
        onClose: widget.onClose,
      );
    }
    final item = run.item;
    final room = Room.of(item.exercise);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) unawaited(_leave());
      },
      child: Scaffold(
        backgroundColor: room.wall,
        body: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth > 700 && box.maxWidth > box.maxHeight;
            _tight = box.maxHeight < 700;
            final stage = _stageBox(run, box);
            final below = run.over
                ? _after(run)
                : _controls(run, room, wide: wide);
            return Stack(
              key: _all,
              children: [
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: stage),
                      SizedBox(
                        width: min(440, box.maxWidth * .45),
                        child: ColoredBox(
                          color: room.floor,
                          child: SafeArea(
                            left: false,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (!run.over) _top(run),
                                if (!run.over)
                                  Expanded(
                                    child: SingleChildScrollView(
                                      child: _count(run),
                                    ),
                                  ),
                                if (run.over) Expanded(child: below) else below,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  SafeArea(
                    bottom: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!run.over) ...[_top(run), _count(run)],
                        if (run.over)
                          SizedBox(
                            height: max(150, box.maxHeight * .3),
                            child: stage,
                          )
                        else
                          Expanded(child: stage),
                        if (run.over) Expanded(child: below) else below,
                      ],
                    ),
                  ),
                if (!run.over)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _frame,
                        builder: (_, _) => CustomPaint(
                          painter: _FlightPainter(
                            _flights,
                            item.repetitions,
                            room,
                            _row,
                            _all,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _leave() async {
    final run = _run!;
    if (!run.over) {
      // Without a camera nobody has moved, and there is nothing to say.
      final blind = run.closed != null && run.doing.empty;
      await run.finish();
      // Whoever stops because of pain can still say so on the next page.
      if (!blind) return;
    }
    if (mounted) widget.onClose();
  }

  Widget _stageBox(Run run, BoxConstraints box) {
    final blocked = run.closed != null || run.paused;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: GestureDetector(
            onTapUp: run.hurts ? (d) => _touch(run, d.localPosition) : null,
            child: RepaintBoundary(
              child: AnimatedBuilder(
                key: _stage,
                animation: _frame,
                builder: (_, _) => CustomPaint(
                  size: Size.infinite,
                  painter: _painter(run, _shown),
                ),
              ),
            ),
          ),
        ),
        if (blocked && !run.over)
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Look.page),
              child: _Blocked(
                run.closed,
                onAgain: run.look,
                onSettings: widget.gear.settings,
              ),
            ),
          ),
      ],
    );
  }

  /// The place that was touched on the figure.
  void _touch(Run run, Offset at) {
    final body = _shown;
    final stage = _stage.currentContext?.findRenderObject() as RenderBox?;
    if (body == null || stage == null) return;
    final p = _painter(run, body);
    double far(Place x) => (p.placeOf(body, x, stage.size) - at).distance;
    final near = Place.values.reduce((a, b) => far(a) <= far(b) ? a : b);
    if (far(near) < 60) _say(run, near);
  }

  void _say(Run run, Place p) {
    if (_place != null) return;
    setState(() => _place = p);
    unawaited(widget.desk.sayWhere(run.doing.id, p));
  }

  Widget _top(Run run) => Padding(
    padding: EdgeInsets.fromLTRB(Look.page, _tight ? 0 : 8, 8, 0),
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(run.item.exercise.title, style: Look.head),
                  ),
                  Text(
                    '${run.item.sideText}, to ${run.item.goal}°',
                    style: Look.small.copyWith(color: Look.ink),
                  ),
                ],
              ),
            ),
          ),
          IconTap(
            run.muted ? Icons.volume_off_outlined : Icons.volume_up_outlined,
            label: run.muted ? 'Turn the voice on' : 'Turn the voice off',
            onTap: run.mute,
          ),
          IconTap(
            Icons.skip_next_outlined,
            label: 'Skip this exercise',
            onTap: run.skip,
          ),
          IconTap(Icons.close, label: 'Stop and save', onTap: _leave),
        ],
      ),
    ),
  );

  Widget _count(Run run) {
    final n = _landed;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Look.page),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.25,
        child: SizedBox(
          height: _tight ? 96 : 156,
          child: Row(
            children: [
              Semantics(
                label: '$n of ${run.item.repetitions}',
                excludeSemantics: true,
                child: AnimatedSwitcher(
                  duration: _calm
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  // The number turns over like a card: the old one folds away,
                  // then the new one opens.
                  switchInCurve: const Interval(.5, 1),
                  switchOutCurve: const Interval(.5, 1),
                  transitionBuilder: (child, a) => AnimatedBuilder(
                    animation: a,
                    child: child,
                    builder: (_, child) => Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..scaleByDouble(1, max(.001, a.value), 1, 1),
                      child: child,
                    ),
                  ),
                  child: MediaQuery.withNoTextScaling(
                    key: ValueKey((_index, n)),
                    child: Text(
                      '$n',
                      style: _tight
                          ? Look.huge.copyWith(fontSize: 104)
                          : Look.huge,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ExcludeSemantics(
                      child: Text(
                        'of ${run.item.repetitions}',
                        style: _tight ? Look.head : Look.title,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Flexible(
                      child: Semantics(
                        liveRegion: true,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.topLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 220),
                            child: Text(run.line, style: Look.head),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _controls(Run run, Room room, {required bool wide}) => Container(
    color: room.floor,
    padding: EdgeInsets.fromLTRB(
      Look.page,
      8,
      Look.page,
      wide ? 20 : 16 + MediaQuery.paddingOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: CustomPaint(
            key: _row,
            size: Size(
              double.infinity,
              RowPainter.heightFor(run.item.repetitions),
            ),
            painter: RowPainter(run.item.repetitions, _landed, room),
          ),
        ),
        SizedBox(height: _tight ? 8 : 12),
        if (_performer case final p?) ...[
          _Wishes(p, onWish: (c) => setState(() => p.perform(c))),
          SizedBox(height: _tight ? 8 : 12),
        ],
        CardButton(
          'It hurts',
          color: Look.red,
          height: _tight ? 84 : 112,
          size: _tight ? 28 : 34,
          onTap: () => unawaited(run.itHurts()),
        ),
      ],
    ),
  );

  Widget _after(Run run) => ListenableBuilder(
    listenable: widget.desk,
    builder: (context, _) => ColoredBox(
      color: Look.straw,
      child: run.hurts
          ? _Hurt(
              desk: widget.desk,
              run: run,
              place: _place,
              onPlace: (p) => _say(run, p),
              onClose: widget.onClose,
              onPhysio: widget.onPhysio,
            )
          : _Finished(
              desk: widget.desk,
              run: run,
              onClose: widget.onClose,
              onPhysio: widget.onPhysio,
            ),
    ),
  );
}

/// Full fans on their way from the body to the row.
class _FlightPainter extends CustomPainter {
  const _FlightPainter(this.flights, this.all, this.room, this.row, this.whole);

  final List<_Flight> flights;
  final int all;
  final Room room;
  final GlobalKey row;
  final GlobalKey whole;

  @override
  void paint(Canvas canvas, Size size) {
    if (flights.isEmpty) return;
    final r = row.currentContext?.findRenderObject() as RenderBox?;
    final w = whole.currentContext?.findRenderObject() as RenderBox?;
    if (r == null || w == null) return;
    for (final f in flights) {
      final (local, small) = RowPainter.slot(f.slot, all, r.size);
      final end = r.localToGlobal(local, ancestor: w);
      final t = Curves.easeInOutCubic.transform(f.t.clamp(0, 1));
      // Up a little first, like something thrown.
      final lift = sin(pi * t) * -46;
      Fan(
        pin: Offset.lerp(f.pin, end, t)! + Offset(0, lift),
        radius: f.radius + (small - f.radius) * t,
        sweep: f.from + (RowPainter.sweep - f.from) * t,
        start: (180 - RowPainter.sweep / 2) * t,
        way: f.way,
        room: room,
        blades: 8,
      ).paint(canvas);
    }
  }

  @override
  bool shouldRepaint(_FlightPainter o) => true;
}

/// In the demo the visitor says what the invented patient does next.
class _Wishes extends StatelessWidget {
  const _Wishes(this.performer, {required this.onWish});

  final DemoEyes performer;
  final ValueChanged<Clip> onWish;

  static const _words = {
    Clip.good: 'Good',
    Clip.half: 'Too low',
    Clip.fast: 'Too fast',
    Clip.slow: 'Slow',
    Clip.shaky: 'Shaky',
    Clip.away: 'Walk off',
  };

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.2,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: ui.Clip.none,
      child: Row(
        children: [
          for (final MapEntry(key: clip, value: words) in _words.entries) ...[
            if (clip != Clip.good) const SizedBox(width: 8),
            Choice(
              words,
              on: performer.asked == clip,
              onTap: () => onWish(clip),
            ),
          ],
        ],
      ),
    ),
  );
}

class _Blocked extends StatelessWidget {
  const _Blocked(this.why, {required this.onAgain, this.onSettings});

  /// Null: only paused.
  final WhyClosed? why;
  final VoidCallback onAgain;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final (head, text) = switch (why) {
      null => ('Paused', 'The camera is off. Nothing you did is lost.'),
      WhyClosed.refused => (
        'The camera is not allowed',
        'Fantail needs it to count. The pictures stay on this phone and are '
            'never saved or sent.',
      ),
      WhyClosed.broken => (
        'The camera doesn’t open',
        'Maybe another app is using it. Close that app and try again.',
      ),
      WhyClosed.notHere => (
        'No counting on the web',
        'Counting with a camera works in the Android app. Here you can use '
            'the demo.',
      ),
    };
    return PaperCard(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(head, style: Look.head),
          const SizedBox(height: 8),
          Text(text, style: Look.body),
          const SizedBox(height: 16),
          if (why == WhyClosed.refused && onSettings != null) ...[
            CardButton('Open settings', onTap: onSettings),
            const SizedBox(height: 8),
            CardButton.light('Try again', onTap: onAgain),
          ] else if (why != WhyClosed.notHere)
            CardButton(why == null ? 'Go on' : 'Try again', onTap: onAgain),
        ],
      ),
    );
  }
}

class _Hurt extends StatelessWidget {
  const _Hurt({
    required this.desk,
    required this.run,
    required this.place,
    required this.onPlace,
    required this.onClose,
    this.onPhysio,
  });

  final PatientDesk desk;
  final Run run;
  final Place? place;
  final ValueChanged<Place> onPlace;
  final VoidCallback onClose;
  final VoidCallback? onPhysio;

  @override
  Widget build(BuildContext context) {
    final who = desk.me.physioFirst;
    final told = desk.outbox.trip(run.doing.id) == Trip.arrived;
    return Sheet(
      actions: [
        if (onPhysio != null)
          CardButton('See what $who sees', onTap: told ? onPhysio : null),
        if (onPhysio == null)
          CardButton('Back to today', onTap: onClose)
        else
          CardButton.light('Back to today', onTap: onClose),
      ],
      children: [
        Semantics(
          header: true,
          child: const Text('Stopped. Rest now', style: Look.title),
        ),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            tripWords(desk.outbox, run.doing.id, who, pain: true),
            style: Look.body,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          place == null
              ? 'Where did it hurt? You can also touch the figure'
              : '${placeWords(place!)}. Thank you',
          style: Look.head.copyWith(fontSize: 20),
        ),
        if (place == null) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in Place.values)
                Choice(placeWords(p), onTap: () => onPlace(p)),
            ],
          ),
        ],
        const SizedBox(height: 20),
        const Text(
          'Fantail can’t tell what is wrong. If it is bad or doesn’t stop, '
          'call the clinic or a doctor.',
          style: Look.small,
        ),
      ],
    );
  }
}

class _Finished extends StatelessWidget {
  const _Finished({
    required this.desk,
    required this.run,
    required this.onClose,
    this.onPhysio,
  });

  final PatientDesk desk;
  final Run run;
  final VoidCallback onClose;
  final VoidCallback? onPhysio;

  @override
  Widget build(BuildContext context) {
    final d = run.doing;
    final who = desk.me.physioFirst;
    final items = d.plan.items;
    final all = [
      for (var i = 0; i < items.length; i++)
        d.counted(i) >= items[i].repetitions,
    ].every((x) => x);
    final told = desk.outbox.trip(d.id) == Trip.arrived;
    return Sheet(
      actions: [
        if (onPhysio != null)
          CardButton(
            'See what $who sees',
            onTap: told && !d.empty ? onPhysio : null,
          ),
        if (onPhysio == null)
          CardButton('Back to today', onTap: onClose)
        else
          CardButton.light('Back to today', onTap: onClose),
      ],
      // Whoever stood two metres away can't be here in the same moment.
      always: CardButton(
        'It hurts',
        color: Look.red,
        onTap: () => unawaited(run.itHurts()),
      ),
      children: [
        Semantics(
          header: true,
          child: Text(
            all
                ? 'Done for today'
                : d.empty
                ? 'Nothing done yet'
                : 'Saved as far as you got',
            style: Look.title,
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text(
            d.empty
                ? 'Your exercises are still there when you want them.'
                : tripWords(desk.outbox, d.id, who),
            style: Look.body,
          ),
        ),
        const SizedBox(height: 20),
        for (final (i, item) in items.indexed) ...[
          MergeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${item.exercise.title}, ${item.side.name}',
                    style: Look.body,
                  ),
                ),
                Text(
                  '${d.counted(i)} of ${item.repetitions}',
                  style: Look.head.copyWith(fontSize: 20),
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          ExcludeSemantics(
            child: CustomPaint(
              size: Size(
                double.infinity,
                RowPainter.heightFor(item.repetitions),
              ),
              painter: RowPainter(
                item.repetitions,
                min(d.counted(i), item.repetitions),
                Room.of(item.exercise),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ],
    );
  }
}

/// Before the first time with the camera.
class ExplainPage extends StatelessWidget {
  const ExplainPage({required this.onReady, required this.onClose, super.key});

  final VoidCallback onReady;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => ReadingPage(
    title: 'Before you start',
    onBack: onClose,
    actions: [CardButton('I’m ready', onTap: onReady)],
    children: const [
      Text(
        'Lean the phone against something at the height of a table, with the '
        'screen towards you.',
        style: Look.body,
      ),
      SizedBox(height: 16),
      Text(
        'Step back two or three metres, until you see yourself as a paper '
        'figure from head to feet. You need to be alone in the picture.',
        style: Look.body,
      ),
      SizedBox(height: 16),
      Text(
        'Move calmly: about one and a half seconds or more for each movement.',
        style: Look.body,
      ),
      SizedBox(height: 24),
      PaperCard(
        child: Text(
          'The camera only finds your joints. No photo or video is saved or '
          'sent, and there is no sound.',
          style: Look.body,
        ),
      ),
      SizedBox(height: 16),
      Text(promise, style: Look.small),
    ],
  );
}
