import 'dart:io';
import 'dart:typed_data';

import 'package:fantail/camera/picture.dart';
import 'package:fantail/motion/body.dart';
import 'package:fantail/motion/counter.dart';
import 'package:fantail/motion/exercises.dart';
import 'package:flutter_test/flutter_test.dart';

/// A dark picture of 64 x 48 with one light corner, as the camera lies in the
/// phone.
Shot corner(int turn) {
  const w = 64, h = 48;
  final y = Uint8List(80 * h); // rows are longer than the picture
  for (var j = 0; j < 12; j++) {
    for (var i = 0; i < 12; i++) {
      y[j * 80 + i] = 250;
    }
  }
  final grey = Uint8List(80 * 24)..fillRange(0, 80 * 24, 128);
  return Shot(
    wide: w,
    high: h,
    y: y,
    u: grey,
    v: grey,
    yRow: 80,
    uvRow: 80,
    uvStep: 2,
    turn: turn,
  );
}

void main() {
  test('the picture is turned upright and keeps its shape', () {
    for (final (turn, x, y, shape) in [
      // Where the light corner has to be, in the model's square.
      (0, 24, 32 + 24, 64 / 48),
      (90, 256 - 32 - 24, 24, 48 / 64),
      (180, 256 - 24, 256 - 32 - 24, 64 / 48),
      (270, 32 + 24, 256 - 24, 48 / 64),
    ]) {
      final s = corner(turn);
      final m = toModel(s);
      int at(int i, int j) => m[(j * modelSide + i) * 3];
      expect(s.shape, shape);
      expect(at(x, y), 250, reason: '$turn');
      var light = 0;
      for (var i = 0; i < m.length; i += 3) {
        if (m[i] > 200) light++;
      }
      expect(light, closeTo(48 * 48, 100), reason: '$turn');
    }
  });

  test('colours are not mixed up', () {
    Shot plain(int u, int v) => Shot(
      wide: 4,
      high: 4,
      y: Uint8List(16)..fillRange(0, 16, 120),
      u: Uint8List(4)..fillRange(0, 4, u),
      v: Uint8List(4)..fillRange(0, 4, v),
      yRow: 4,
      uvRow: 2,
      uvStep: 1,
      turn: 90,
    );
    final red = toModel(plain(128, 200)), blue = toModel(plain(200, 128));
    expect(red[0], greaterThan(red[2] + 60));
    expect(blue[2], greaterThan(blue[0] + 60));
  });

  test('the answer is measured in picture heights, without the borders', () {
    List<double> all(double y, double x, double sure) => [
      for (var i = 0; i < 17; i++) ...[y, x, sure],
    ];
    // The middle stays the middle, and the corners are the corners.
    final tall = fromModel(all(1, .875, .9), 5, .75)!;
    expect(tall[Joint.nose].x, closeTo(.75, 1e-9));
    expect(tall[Joint.nose].y, closeTo(1, 1e-9));
    final flat = fromModel(all(.875, 1, .9), 5, 4 / 3)!;
    expect(flat[Joint.nose].x, closeTo(4 / 3, 1e-9));
    expect(flat[Joint.nose].y, closeTo(1, 1e-9));
    expect(fromModel(all(.5, .5, .05), 5, .75), isNull);
  });

  test('a real person on video: raises count, bending down does not', () {
    // Three jumping jacks, three times down to the floor, three jumping jacks.
    // They are far faster than a patient, so the video runs at a third of its
    // speed: ten pictures a second. The first one begins with the video, before
    // anybody was seen at rest, so it must not count.
    final lines = File('test/real/jumping_jacks.txt')
        .readAsLinesSync()
        .where((l) => l.isNotEmpty && !l.startsWith('#'))
        .map((l) => l.split(' ').map(int.parse).toList());
    final c = Counter(Exercise.arm, Side.left, 75);
    final counted = <double>[];
    for (final [ms, ...numbers] in lines) {
      final body = fromModel([for (final n in numbers) n / 1000], ms, 4 / 3);
      if (c.add(ms * 3, body).finished?.counted ?? false) {
        counted.add(ms / 1000);
      }
    }
    expect(counted, hasLength(5));
    expect(counted.where((t) => t > 3 && t < 10.8), isEmpty);
  });
}
