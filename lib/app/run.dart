import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../motion/body.dart';
import '../motion/counter.dart';
import '../motion/eyes.dart';
import '../ui/words.dart';
import 'doing.dart';
import 'patient_desk.dart';
import 'voice.dart';

/// One session in front of the phone: bodies in, repetitions out. Hands-free:
/// after the last repetition the next exercise begins by itself.
class Run extends ChangeNotifier {
  Run(this.desk, this.eyes, this.voice) {
    desk.start();
    doing = desk.doing!;
    _begin();
  }

  final PatientDesk desk;

  /// Can be exchanged: the demo needs a new performer for each exercise.
  Eyes Function(PlanItem item) eyes;
  final Voice voice;

  late Counter _counter;
  Eyes? _open;
  bool _seeing = false; // they are open, and nobody closes them
  int _turn = 0; // which opening of the eyes is the valid one
  final _watch = clock.stopwatch()..start();
  Timer? _next;
  Timer? _guard;
  int _pictureAt = 0; // when the newest one came, or the eyes opened
  bool _anyPicture = false;

  /// The newest body that was seen, for drawing.
  Body? body;
  Reading reading = const Reading();
  WhyClosed? closed;
  bool paused = false;

  /// The movement that ended last, and how many have ended: a picture of the
  /// screen changes when this changes.
  Move? last;
  int ended = 0;

  /// The exercise is done, and the next one is announced.
  bool between = false;
  bool over = false;
  bool hurts = false;

  /// Where the last real movement was: the exercise, which one, and how far.
  /// The phone stands metres away, so whoever says that it hurts has already
  /// let go and walked over.
  Hurt? _lastMove;
  Hurt? _nowMove;

  /// Set together with [hurts].
  Hurt? hurt;
  bool muted = false;

  /// What stands large on the screen.
  String line = '';
  String _said = '';
  int _saidAt = -100000;
  int _lineUntil = 0;

  /// Stays here after the end, for the last screen.
  late final Doing doing;
  PlanItem get item =>
      hurt == null ? doing.item : doing.plan.items[hurt!.position - 1];
  int get counted => doing.counted(doing.index);

  void _begin() {
    _counter = Counter(item.exercise, item.side, item.goal);
    last = null;
    between = false;
    reading = const Reading();
    line = item.exercise.setup;
    _speak('${item.exercise.title}. ${item.sideText}. ${item.exercise.setup}');
    // The camera stays open from one exercise to the next.
    if (!(_seeing && _open!.stays)) unawaited(look());
  }

  /// Opens the eyes, also again after the person allowed the camera.
  Future<void> look() async {
    closed = null;
    paused = false;
    if (between) return _goOn();
    final turn = ++_turn;
    _seeing = false;
    await _open?.close();
    if (turn != _turn || over) return;
    final e = _open = eyes(item);
    try {
      await e.open(_watch, (ms, b) {
        if (turn == _turn) _see(ms, b);
      });
      if (turn != _turn) {
        await e.close();
      } else {
        _seeing = true;
        _watchOver(turn);
      }
    } on EyesClosed catch (x) {
      if (turn == _turn) {
        closed = x.why;
        line = '';
      }
    }
    _changed();
  }

  /// A camera can stop without a word, when another app takes it.
  void _watchOver(int turn) {
    _anyPicture = false;
    _pictureAt = _watch.elapsedMilliseconds;
    _guard?.cancel();
    _guard = Timer.periodic(const Duration(seconds: 1), (t) {
      if (turn != _turn || over) return t.cancel();
      final still = _watch.elapsedMilliseconds - _pictureAt;
      if (still < (_anyPicture ? 3000 : 10000)) return;
      t.cancel();
      _turn++;
      _seeing = false;
      closed = WhyClosed.broken;
      line = '';
      unawaited(_open?.close());
      _changed();
    });
  }

  /// The app went to the background: the camera must not stay on.
  Future<void> pause() async {
    if (over || paused) return;
    // Everything is done, only the last page is missing.
    if (between && doing.lastItem) return finish();
    _next?.cancel();
    paused = true;
    _turn++;
    _seeing = false;
    line = '';
    voice.stop();
    await _open?.close();
    _changed();
  }

  void _see(int ms, Body? b) {
    _pictureAt = _watch.elapsedMilliseconds;
    _anyPicture = true;
    if (over || between) {
      body = b;
      return _changed();
    }
    final was = reading;
    reading = _counter.add(ms, b);
    if (reading.unseen is! Nobody && b != null) body = b;
    _follow();
    if (reading.finished case final m?) {
      unawaited(desk.add(m));
      _lastMove = Hurt(
        doing.index + 1,
        doing.moves[doing.index].length,
        m.peak,
      );
      last = m;
      ended++;
      line = moveWords(m, item);
      _lineUntil = ms + 2200;
      _speak(m.counted ? '$counted' : line);
      if (doing.itemDone) _done();
    } else if (reading.unseen case final u?) {
      final words = unseenWords(u, item);
      // The setup stays until the person had time to walk back.
      line = u is Nobody && doing.moves[doing.index].isEmpty
          ? item.exercise.setup
          : words;
      _hint(ms, words, after: u is Nobody ? 8000 : 2500);
    } else if (reading.notBack) {
      line = notBackWords;
      _hint(ms, notBackWords, after: 0);
    } else if (reading.reached && !was.reached) {
      line = 'And back';
      _lineUntil = ms + 1500;
    } else if (was.unseen != null) {
      line = 'I see you. Go ahead';
      _lineUntil = ms + 2500;
      _speak(line);
    } else if (ms > _lineUntil) {
      line = '';
    }
    _changed();
  }

  /// Remembers the movement that is going on, also after the limb is let go or
  /// the person has left the picture.
  void _follow() {
    final at = reading.unseen == null ? reading.opened : 0.0;
    final now = _nowMove;
    if (at >= item.exercise.rest) {
      final far = max(at.round().clamp(0, 180), now?.degrees ?? 0);
      _nowMove = Hurt(
        doing.index + 1,
        doing.moves[doing.index].length + 1,
        far,
      );
    } else if (now != null && !(reading.unseen == null && reading.reached)) {
      _nowMove = null;
      if (_lastMove == null || _real(now)) _lastMove = now;
    }
  }

  /// A twitch on the way to the phone is not what hurt.
  bool _real(Hurt h) {
    final e = item.exercise;
    return h.degrees >= e.rest + (item.goal - e.rest) / 4;
  }

  String _wait = '';
  int _waitSince = 0;

  /// Says a hint aloud when it has been true for a while, and not all the time.
  void _hint(int ms, String words, {required int after}) {
    if (words != _wait) {
      _wait = words;
      _waitSince = ms;
    }
    final again = words == _said ? 9000 : 2500;
    if (ms - _waitSince >= after && ms - _saidAt >= again) {
      _saidAt = ms;
      _speak(words);
    }
  }

  void _speak(String words) {
    _said = words;
    if (!muted) voice.say(words);
  }

  void mute() {
    muted = !muted;
    if (muted) voice.stop();
    _changed();
  }

  void _done() {
    between = true;
    final d = doing;
    if (d.lastItem) {
      line = 'All done';
      _speak('$counted. All done. Well done');
    } else {
      line = 'Next: ${d.plan.items[d.index + 1].exercise.title}';
      _speak('$counted. $line');
    }
    _next = Timer(const Duration(milliseconds: 2600), _goOn);
  }

  void _goOn() {
    _next?.cancel();
    if (doing.lastItem) {
      unawaited(finish());
    } else {
      desk.next();
      _begin();
    }
  }

  void skip() {
    if (over || between) return;
    if (doing.lastItem) {
      unawaited(finish());
    } else {
      desk.next();
      _begin();
    }
    _changed();
  }

  Hurt _pain() {
    final now = _nowMove, last = _lastMove;
    hurts = true;
    return hurt = now != null && (last == null || _real(now))
        ? now
        : last ?? Hurt(doing.index + 1, 0, 0);
  }

  /// "It hurts": at any time, also when everything is already done.
  Future<void> itHurts() async {
    if (hurts) return;
    if (!over) return finish(pain: true);
    final h = _pain();
    _speak('Stop. Rest now');
    _changed();
    await desk.hurtAfter(doing, h);
  }

  /// Ends everything now.
  Future<void> finish({bool pain = false}) async {
    if (over) return;
    over = true;
    _next?.cancel();
    _guard?.cancel();
    final kept = desk.finish(hurt: pain ? _pain() : null);
    if (pain) _speak('Stop. Rest now');
    _changed();
    _turn++;
    await _open?.close();
    await kept;
  }

  bool _gone = false;
  void _changed() {
    if (!_gone) notifyListeners();
  }

  @override
  void dispose() {
    _gone = true;
    _turn++;
    _next?.cancel();
    _guard?.cancel();
    unawaited(_open?.close());
    voice.stop();
    super.dispose();
  }
}
