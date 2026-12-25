import 'package:flutter/material.dart';

import 'look.dart';

/// The one button of the app: a strip of card. It answers the finger at once.
class CardButton extends StatefulWidget {
  const CardButton(
    this.label, {
    required this.onTap,
    this.color = Look.ink,
    this.ink = Look.paper,
    this.height = 64,
    this.size = 21,
    super.key,
  });

  /// The quieter one, for the second choice.
  const CardButton.light(
    this.label, {
    required this.onTap,
    this.height = 64,
    this.size = 21,
    super.key,
  }) : color = Look.paper,
       ink = Look.ink;

  final String label;
  final VoidCallback? onTap;
  final Color color;
  final Color ink;
  final double height;
  final double size;

  @override
  State<CardButton> createState() => _CardButtonState();
}

class _CardButtonState extends State<CardButton> {
  bool _down = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    void press(bool v) => setState(() => _down = v && on);
    return Semantics(
      button: true,
      enabled: on,
      label: widget.label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: on,
        mouseCursor: on ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (v) => setState(() => _focus = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onTap?.call(),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => press(true),
          onTapUp: (_) => press(false),
          onTapCancel: () => press(false),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            constraints: BoxConstraints(minHeight: widget.height),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _down
                  ? Color.lerp(widget.color, Look.wood, .28)
                  : widget.color,
              borderRadius: BorderRadius.circular(Look.radius),
              border: Border.all(
                color: _focus ? Look.teal : Colors.transparent,
                width: 4,
              ),
            ),
            child: Text(
              widget.label,
              textAlign: TextAlign.center,
              style: Look.head.copyWith(
                fontSize: widget.size,
                color: on
                    ? widget.ink
                    : Color.lerp(widget.ink, widget.color, .4),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Words above, a picture that takes the room that is left, buttons below.
/// With very large text or a tiny phone it scrolls, and the buttons stay.
class Poster extends StatelessWidget {
  const Poster({
    required this.above,
    required this.picture,
    required this.below,
    this.least = 220,
    super.key,
  });

  final Widget above;
  final Widget picture;
  final Widget below;

  /// The picture never gets lower than this.
  final double least;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: above),
            SliverFillRemaining(
              hasScrollBody: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: least),
                child: picture,
              ),
            ),
          ],
        ),
      ),
      below,
    ],
  );
}
