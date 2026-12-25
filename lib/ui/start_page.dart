import 'dart:math';

import 'package:flutter/material.dart';

import '../motion/body.dart';
import '../motion/clips.dart';
import '../motion/exercises.dart';
import 'look.dart';
import 'paper.dart';
import 'parts.dart';
import 'stage.dart';

/// The first screen: what this is, shown by doing it once.
class StartPage extends StatefulWidget {
  const StartPage({
    required this.onDemo,
    this.onCode,
    this.onPhysio,
    this.note,
    super.key,
  });

  final VoidCallback onDemo;

  /// Null when the app was built without a clinic behind it.
  final VoidCallback? onCode;
  final VoidCallback? onPhysio;

  /// What this version can't do.
  final String? note;

  @override
  State<StartPage> createState() => _StartPageState();
}

class _StartPageState extends State<StartPage>
    with SingleTickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _open.value = 1;
    } else if (_open.value == 0) {
      _open.forward();
    }
  }

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Room.arm.wall,
    body: SafeArea(
      bottom: false,
      child: Poster(
        above: Padding(
          padding: const EdgeInsets.fromLTRB(Look.page, 24, Look.page, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Fantail',
                  style: Look.title.copyWith(fontSize: 56),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Your physio sends the exercises. Your phone counts them.',
                style: Look.head.copyWith(fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
        picture: ExcludeSemantics(
          child: AnimatedBuilder(
            animation: _open,
            builder: (context, _) {
              final t = Curves.easeInOutCubic.transform(_open.value);
              final degrees = 6 + 116 * t;
              return CustomPaint(
                size: Size.infinite,
                painter: StagePainter(
                  body: pose(0, Exercise.arm, Side.right, degrees),
                  exercise: Exercise.arm,
                  side: Side.right,
                  goal: 120,
                  cloth: Cloth.rosa,
                  opened: degrees,
                  flare: sin(pi * ((_open.value - .88) / .12).clamp(0, 1)),
                ),
              );
            },
          ),
        ),
        below: Container(
          color: Room.arm.floor,
          padding: EdgeInsets.fromLTRB(
            Look.page,
            8,
            Look.page,
            20 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.onCode != null) ...[
                CardButton('I have a code', onTap: widget.onCode),
                const SizedBox(height: 8),
                CardButton.light('Try the demo', onTap: widget.onDemo),
                const SizedBox(height: 8),
                CardButton.light('I am a physio', onTap: widget.onPhysio),
              ] else
                CardButton('Try it, no sign-up', onTap: widget.onDemo),
              if (widget.note case final note?) ...[
                const SizedBox(height: 8),
                Text(note, style: Look.small),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
