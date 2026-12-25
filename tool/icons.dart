// Draws the app's icons with the app's own fan:  flutter test tool/icons.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:fantail/ui/look.dart';
import 'package:fantail/ui/paper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _icon(
  String path,
  int size, {
  double fan = .8,
  bool wall = true,
  double round = 0,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final s = size.toDouble();
  if (wall) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & Size(s, s),
        Radius.circular(s * round),
      ),
      Paint()..color = Look.saffron,
    );
  }
  final radius = s * fan / 2;
  Fan(
    pin: Offset(s / 2, s / 2 + radius * .5),
    radius: radius,
    sweep: 160,
    start: 100,
    room: Room.arm,
    blades: 9,
  ).paint(canvas);
  canvas.drawCircle(
    Offset(s / 2, s / 2 + radius * .5),
    radius * .09,
    Paint()..color = Look.ink,
  );
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(data!.buffer.asUint8List());
}

void main() => test('icons', () async {
  const res = 'android/app/src/main/res';
  for (final (dir, size) in [
    ('mdpi', 48),
    ('hdpi', 72),
    ('xhdpi', 96),
    ('xxhdpi', 144),
    ('xxxhdpi', 192),
  ]) {
    await _icon('$res/mipmap-$dir/ic_launcher.png', size, round: .22);
    await _icon(
      '$res/mipmap-$dir/ic_front.png',
      size * 108 ~/ 48,
      wall: false,
      fan: .54,
    );
  }
  await _icon('web/favicon.png', 64, round: .22, fan: .9);
  for (final size in [192, 512]) {
    await _icon('web/icons/Icon-$size.png', size, round: .2);
    await _icon('web/icons/Icon-maskable-$size.png', size, fan: .62);
  }
});
