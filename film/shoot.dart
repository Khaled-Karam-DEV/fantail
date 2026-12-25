// Films the real app at 60 pictures a second, without a camera:
//   FFMPEG=path/to/ffmpeg FOOTAGE=folder flutter test film/shoot.dart
import 'dart:convert';
import 'dart:io';

import 'package:fantail/app/store.dart';
import 'package:fantail/main.dart';
import 'package:fantail/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/kit.dart';

const _frame = Duration(microseconds: 16667);
final _env = Platform.environment;

/// Writes every picture of the app straight into a film, and where a finger
/// was.
class Film {
  Film(this.t, this.name, this.ratio);
  final WidgetTester t;
  final String name;
  final double ratio;
  late final Process _ffmpeg;
  int n = 0;
  final marks = <String, int>{};
  final touches = <String, List<int>>{};

  Future<void> roll() => t.runAsync(() async {
    final s = t.view.physicalSize / t.view.devicePixelRatio * ratio;
    _ffmpeg = await Process.start(_env['FFMPEG']!, [
      ...'-v error -y -f rawvideo -pix_fmt rgba'.split(' '),
      ...['-s', '${s.width.ceil()}x${s.height.ceil()}'],
      ...'-r 60 -i - -vf'.split(' '),
      'pad=ceil(iw/2)*2:ceil(ih/2)*2,'
          'scale=out_color_matrix=bt709:out_range=tv,format=yuv420p',
      ...'-colorspace bt709 -color_primaries bt709 -color_trc bt709'.split(' '),
      ...'-c:v libx264 -preset fast -crf 12 -g 10'.split(' '),
      '${_env['FOOTAGE']}/$name.mp4',
    ]);
    _ffmpeg.stderr.transform(utf8.decoder).listen(stdout.write);
  });

  Future<void> shoot(int pictures) async {
    final b = t.renderObject<RenderRepaintBoundary>(find.byKey(whole));
    for (var i = 0; i < pictures; i++) {
      await t.pump(_frame);
      await t.runAsync(() async {
        final im = await b.toImage(pixelRatio: ratio);
        final d = await im.toByteData();
        im.dispose();
        _ffmpeg.stdin.add(d!.buffer.asUint8List());
        if (n % 8 == 0) await _ffmpeg.stdin.flush();
      });
      n++;
    }
  }

  Future<void> tap(Finder f, String mark) async {
    final at = t.getCenter(f);
    touches[mark] = [n, at.dx.round(), at.dy.round()];
    final g = await t.startGesture(at);
    await shoot(6);
    await g.up();
  }

  Future<void> until(Finder f, String mark) async {
    for (var i = 0; i < 1800 && f.evaluate().isEmpty; i++) {
      await shoot(1);
    }
    expect(f, findsWidgets);
    marks[mark] = n;
  }

  Future<void> done() => t.runAsync(() async {
    await _ffmpeg.stdin.close();
    if (await _ffmpeg.exitCode != 0) throw StateError('ffmpeg stopped');
    File('${_env['FOOTAGE']}/$name.json').writeAsStringSync(
      jsonEncode({'frames': n, 'marks': marks, 'touches': touches}),
    );
  });
}

Future<void> _demo(WidgetTester t) async {
  await phone(t);
  t.view.devicePixelRatio = 3;
  t.view.physicalSize = const Size(393, 852) * 3;
  t.view.padding = t.view.viewPadding = const FakeViewPadding(
    top: 50 * 3,
    bottom: 20 * 3,
  );
  await t.pumpWidget(
    RepaintBoundary(
      key: whole,
      child: FantailApp(Parts(store: MemoryStore())),
    ),
  );
  await pass(t, 1600);
}

Future<void> _in(WidgetTester t) async {
  await t.tap(find.text('Try it, no sign-up'));
  await pass(t, 1500);
}

Future<void> _tap(WidgetTester t, Finder f, [int ms = 900]) async {
  await t.tap(f);
  await pass(t, ms);
}

void main() {
  void film(
    String name,
    Future<void> Function(WidgetTester t, Film f) act, {
    double ratio = 2.5,
  }) => testWidgets(
    name,
    (t) => act(t, Film(t, name, ratio)),
    timeout: const Timeout(Duration(minutes: 9)),
  );
  Finder label(String s) => find.bySemanticsLabel(s);

  film('open', (t, f) async {
    await _demo(t);
    await f.roll();
    await f.shoot(50);
    await f.tap(find.text('Try it, no sign-up'), 'try');
    await f.shoot(110);
    await f.tap(find.text('Start'), 'start');
    await f.shoot(60);
    await f.done();
  });

  // Full, full, too low, full: the whole rule in one take.
  film('arm', (t, f) async {
    await _demo(t);
    await _in(t);
    await t.tap(find.text('Start'));
    await pass(t, 700);
    await f.roll();
    await f.until(label('1 of 4'), 'one');
    await f.until(label('2 of 4'), 'two');
    await f.until(find.text('Too low, not counted'), 'low');
    await f.until(label('3 of 4'), 'three');
    await f.until(label('4 of 4'), 'four');
    await f.shoot(120);
    await f.done();
  }, ratio: 3);

  film('hurt', (t, f) async {
    await _demo(t);
    await _in(t);
    await _tap(t, find.text('Start'), 2150);
    await f.roll();
    await f.shoot(64);
    await f.tap(find.text('It hurts'), 'hurts');
    await f.shoot(84);
    await f.tap(find.text('Shoulder'), 'shoulder');
    await f.shoot(80);
    await f.done();
  }, ratio: 3);

  film('knows', (t, f) async {
    await _demo(t);
    await _in(t);
    await _tap(t, find.text('Start'), 3200);
    await _tap(t, find.text('It hurts'), 1200);
    await _tap(t, find.text('Shoulder'));
    await _tap(t, find.text('Back to today'));
    await _tap(t, find.text('Ines, physio'));
    await f.roll();
    await f.shoot(40);
    await f.tap(find.text('Rosa Lindqvist'), 'rosa');
    await f.shoot(80);
    await f.tap(find.text('Mark as seen'), 'seen');
    await f.shoot(90);
    await f.done();
  });

  film('weeks', (t, f) async {
    await _demo(t);
    await _in(t);
    await f.roll();
    await f.shoot(20);
    await f.tap(find.byTooltip('Your weeks'), 'weeks');
    await f.shoot(70);
    f.marks['scroll'] = f.n;
    await t.fling(find.byType(ListView).last, const Offset(0, -420), 900);
    await f.shoot(110);
    await f.done();
  });

  film('plan', (t, f) async {
    await _demo(t);
    await _in(t);
    await _tap(t, find.text('Ines, physio'));
    await t.drag(find.byType(ListView).last, const Offset(0, -500));
    await pass(t);
    await _tap(t, find.text('Rosa Lindqvist'));
    await _tap(t, find.text('Change the plan'));
    await f.roll();
    await f.shoot(24);
    for (var i = 0; i < 3; i++) {
      await f.tap(find.byTooltip('Goal, more').first, 'more$i');
      await f.shoot(18);
    }
    await f.shoot(20);
    await f.tap(find.text('Send to Rosa'), 'send');
    await f.shoot(90);
    await f.done();
  });

  film('rest', (t, f) async {
    await _demo(t);
    await _in(t);
    await t.tap(find.text('Start'));
    await pass(t, 500);
    await _tap(t, find.byTooltip('Skip this exercise'), 400);
    await f.roll();
    await f.until(label('1 of 3'), 'leg');
    await f.shoot(90);
    f.marks['skip'] = f.n;
    await t.tap(find.byTooltip('Skip this exercise'));
    // Until the old number has gone with its page.
    await f.shoot(70);
    await f.until(label('1 of 3'), 'knee');
    await f.until(label('3 of 3'), 'all');
    await f.until(find.textContaining('can see it now'), 'finished');
    await f.shoot(60);
    await f.done();
  });
}
