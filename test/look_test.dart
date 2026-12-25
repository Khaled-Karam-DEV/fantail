import 'dart:math';

import 'package:fantail/data/backend.dart';
import 'package:fantail/data/demo_backend.dart';
import 'package:fantail/main.dart';
import 'package:fantail/ui/look.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kit.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + .05) / (min(x, y) + .05);
}

void main() {
  test('the demo is an invented patient, and says it is a demo', () async {
    final demo = DemoBackend();
    expect(demo.isDemo, isTrue);
    expect(await demo.whoAmI(), isA<PatientMe>());
  });
  test('every text can be read on its ground', () {
    final pairs = {
      'ink on straw': (Look.ink, Look.straw),
      'soft ink on straw': (Look.inkSoft, Look.straw),
      'soft ink on paper': (Look.inkSoft, Look.paper),
      'soft ink on deep straw': (Look.inkSoft, Look.strawDeep),
      'paper on ink': (Look.paper, Look.ink),
      'paper on red': (Look.paper, Look.red),
      'red on straw': (Look.red, Look.straw),
      'red on paper': (Look.red, Look.paper),
      for (final r in [Room.arm, Room.leg, Room.knee]) ...{
        'ink on wall ${r.wall}': (Look.ink, r.wall),
        'ink on floor ${r.floor}': (Look.ink, r.floor),
      },
    };
    pairs.forEach(
      (name, p) =>
          expect(contrast(p.$1, p.$2), greaterThanOrEqualTo(4.5), reason: name),
    );
  });

  testWidgets('the start screen fits every phone, also with very large text', (
    t,
  ) async {
    for (final (size, text) in [
      (const Size(320, 568), 1.0),
      (const Size(393, 852), 1.0),
      (const Size(320, 640), 2.0),
    ]) {
      await phone(t, size: size, text: text);
      await t.pumpWidget(
        RepaintBoundary(
          key: whole,
          child: FantailApp(key: UniqueKey(), backend: DemoBackend()),
        ),
      );
      await pass(t, 1600);
      expect(t.takeException(), isNull, reason: '$size x$text');
      await picture(t, 'start-${size.width.toInt()}-$text');
    }
  });
}
