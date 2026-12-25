import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final whole = GlobalKey();

/// A phone of [size] with the app's real letters.
Future<void> phone(
  WidgetTester t, {
  Size size = const Size(393, 852),
  double text = 1,
  bool still = false,
}) async {
  await t.runAsync(() async {
    final f = File(
      'assets/fonts/AtkinsonHyperlegibleNext.ttf',
    ).readAsBytesSync();
    await (FontLoader(
      'Atkinson',
    )..addFont(Future.value(ByteData.sublistView(f)))).load();
    // Flutter's own copy of the icons.
    final root = Platform.environment['FLUTTER_ROOT'];
    final icons = File(
      '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (icons.existsSync()) {
      final bytes = ByteData.sublistView(icons.readAsBytesSync());
      await (FontLoader('MaterialIcons')..addFont(Future.value(bytes))).load();
    }
  });
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = size * 2;
  t.platformDispatcher.textScaleFactorTestValue = text;
  t.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: still);
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearAllTestValues);
}

/// Lets the app move for [ms].
Future<void> pass(WidgetTester t, [int ms = 1000]) async {
  for (var i = 0; i < ms ~/ 50; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// A picture for people to look at, in build/pictures.
Future<void> picture(WidgetTester t, String name) async {
  final b = whole.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final i = await b.toImage(pixelRatio: 1.5);
    final d = await i.toByteData(format: ui.ImageByteFormat.png);
    i.dispose();
    File('build/pictures/$name.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(d!.buffer.asUint8List());
  });
}
