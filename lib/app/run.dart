import 'dart:async';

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
  bool muted = false;

  /// What stands large on the screen.
  String line = '';
  String _said = '';
  int _saidAt = -100000;
  int _lineUntil = 0;

  /// Stays here after the end, for the last screen.
  late final Doing doing;
  PlanItem get item => doing.item;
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
    final turn = ++_turn;
    _seeing = false;
    closed = null;
    paused = false;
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
      }
    } on EyesClosed catch (x) {
      if (turn == _turn) {
        closed = x.why;
        line = '';
      }
    }
    _changed();
  }

  /// The app went to the background: the camera must not stay on.
  Future<void> pause() async {
    if (over || paused) return;
    paused = true;
    _turn++;
    _seeing = false;
    line = '';
    voice.stop();
    await _open?.close();
    _changed();
  }

  void _see(int ms, Body? b) {
    if (over || between) {
      body = b;
      return _changed();
    }
    final was = reading;
    reading = _counter.add(ms, b);
    if (reading.unseen is! Nobody && b != null) body = b;
    if (reading.finished case final m?) {
      unawaited(desk.add(m));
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
    _next = Timer(const Duration(milliseconds: 2600), () {
      if (d.lastItem) {
        unawaited(finish());
      } else {
        desk.next();
        _begin();
      }
    });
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

  /// Ends everything now. [hurt]: it hurts, at the place where the limb is.
  Future<void> finish({bool hurt = false}) async {
    if (over) return;
    over = true;
    hurts = hurt;
    _next?.cancel();
    final at = reading.opened.round();
    final kept = desk.finish(hurtAt: hurt ? at : null);
    if (hurt) _speak('Stop. Rest now');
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
    unawaited(_open?.close());
    voice.stop();
    super.dispose();
  }
}
