import 'package:flutter/material.dart';

import '../motion/exercises.dart';

/// Every colour, size and text style of the app lives here.
abstract final class Look {
  static const ink = Color(0xFF34143C);
  static const inkSoft = Color(0xFF674470);
  static const straw = Color(0xFFFBE7B8);
  static const strawDeep = Color(0xFFF3D793);
  static const paper = Color(0xFFFFF7EA);
  static const paperShade = Color(0xFFF1DFC5);
  static const saffron = Color(0xFFF5B52E);
  static const teal = Color(0xFF2F7F79);
  static const tealDark = Color(0xFF256560);
  static const pink = Color(0xFFF3A3B4);
  static const wood = Color(0xFF7B3F1D);
  static const brass = Color(0xFFFFD97A);

  /// Pain. Nothing else in the app is red.
  static const red = Color(0xFFC92614);
  static const redDark = Color(0xFFA51B0C);

  static const page = 20.0;
  static const radius = 16.0;
  static const swing = Curves.easeOutCubic;
  static const quick = Duration(milliseconds: 160);
  static const turn = Duration(milliseconds: 420);

  static const _font = 'Atkinson';
  static const huge = TextStyle(
    fontFamily: _font,
    fontSize: 168,
    height: .92,
    fontVariations: [FontVariation.weight(700)],
    fontWeight: FontWeight.w700,
    letterSpacing: -5,
    color: ink,
  );
  static const title = TextStyle(
    fontFamily: _font,
    fontSize: 34,
    height: 1.08,
    fontVariations: [FontVariation.weight(700)],
    fontWeight: FontWeight.w700,
    letterSpacing: -.4,
    color: ink,
  );
  static const head = TextStyle(
    fontFamily: _font,
    fontSize: 23,
    height: 1.2,
    fontVariations: [FontVariation.weight(650)],
    fontWeight: FontWeight.w600,
    letterSpacing: 0,
    color: ink,
  );
  static const body = TextStyle(
    fontFamily: _font,
    fontSize: 18,
    height: 1.38,
    fontVariations: [FontVariation.weight(450)],
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    color: ink,
  );
  static const small = TextStyle(
    fontFamily: _font,
    fontSize: 16,
    height: 1.35,
    fontVariations: [FontVariation.weight(500)],
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
    color: inkSoft,
  );

  static ThemeData get theme => ThemeData(
    fontFamily: _font,
    scaffoldBackgroundColor: straw,
    colorScheme: const ColorScheme.light(
      primary: ink,
      onPrimary: paper,
      secondary: teal,
      surface: straw,
      onSurface: ink,
      error: red,
    ),
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: ink,
      selectionColor: Color(0x5534143C),
      selectionHandleColor: ink,
    ),
  );
}

/// The colours of one exercise: the wall, the floor and the paper of its fan.
class Room {
  const Room(this.wall, this.floor, this.goal, this.band, this.edge);

  final Color wall;
  final Color floor;

  /// The part of the wall that the fan still has to cover.
  final Color goal;
  final Color band;
  final Color edge;

  static Room of(Exercise e) => switch (e) {
    Exercise.arm => arm,
    Exercise.leg => leg,
    Exercise.knee => knee,
  };

  static const arm = Room(
    Look.saffron,
    Color(0xFFE8A21A),
    Color(0xFFE59E13),
    Look.teal,
    Look.pink,
  );
  static const leg = Room(
    Color(0xFFF4AEBB),
    Color(0xFFE997A7),
    Color(0xFFEA9AAA),
    Look.saffron,
    Look.teal,
  );
  static const knee = Room(
    Color(0xFF8CCBBF),
    Color(0xFF74B8AB),
    Color(0xFF74BAAD),
    Color(0xFF5B2A66),
    Look.saffron,
  );
}
