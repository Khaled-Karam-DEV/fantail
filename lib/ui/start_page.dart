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

  Widget _words(double size) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('Fantail', style: Look.title.copyWith(fontSize: size)),
      ),
      const SizedBox(height: 8),
      Text(
        'Your physio sends the exercises. Your phone counts them.',
        style: Look.head.copyWith(fontWeight: FontWeight.w500),
      ),
    ],
  );

  Widget get _picture => ExcludeSemantics(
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
  );

  Widget get _doors => Column(
    mainAxisSize: MainAxisSize.min,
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
      const Align(alignment: Alignment.centerLeft, child: LicencesLink()),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Room.arm.wall,
    body: LayoutBuilder(
      builder: (context, box) =>
          box.maxWidth >= 900 ? _wide(box.biggest) : _tall(context),
    ),
  );

  /// The words beside the picture. The room goes on behind them.
  Widget _wide(Size size) => ClipRect(
    child: Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: size.width * 1.4,
          child: _picture,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(size.width * .07, 24, 0, 24),
            child: SizedBox(
              width: min(size.width * .36, 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [_words(96), const SizedBox(height: 32), _doors],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _tall(BuildContext context) => SafeArea(
    bottom: false,
    child: Poster(
      above: Padding(
        padding: const EdgeInsets.fromLTRB(Look.page, 24, Look.page, 0),
        child: _words(56),
      ),
      picture: _picture,
      below: Container(
        color: Room.arm.floor,
        padding: EdgeInsets.fromLTRB(
          Look.page,
          8,
          Look.page,
          20 + MediaQuery.paddingOf(context).bottom,
        ),
        child: _doors,
      ),
    ),
  );
}
