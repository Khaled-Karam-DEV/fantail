import 'dart:math';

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
          // What Enter means in a browser.
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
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
                color: _focus ? widget.ink : Colors.transparent,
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

/// A piece of paper for one thing that belongs together.
class PaperCard extends StatelessWidget {
  const PaperCard({
    required this.child,
    this.color = Look.paper,
    this.onTap,
    super.key,
  });

  final Widget child;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = Material(
      color: color,
      borderRadius: BorderRadius.circular(Look.radius),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? Padding(padding: const EdgeInsets.all(16), child: child)
          : InkWell(
              onTap: onTap,
              hoverColor: const Color(0x0F34143C),
              highlightColor: const Color(0x1F34143C),
              focusColor: const Color(0x2934143C),
              child: Padding(padding: const EdgeInsets.all(16), child: child),
            ),
    );
    return onTap == null
        ? card
        : MergeSemantics(child: Semantics(button: true, child: card));
  }
}

/// A picture as a button, 56 pixels large.
class IconTap extends StatelessWidget {
  const IconTap(
    this.icon, {
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onTap,
    tooltip: label,
    icon: Icon(icon),
    iconSize: 28,
    style: IconButton.styleFrom(
      foregroundColor: Look.ink,
      disabledForegroundColor: const Color(0x6634143C),
      minimumSize: const Size.square(56),
      hoverColor: const Color(0x1434143C),
      highlightColor: const Color(0x2934143C),
      focusColor: const Color(0x3334143C),
    ),
  );
}

/// One of a few answers.
class Choice extends StatelessWidget {
  const Choice(this.label, {required this.onTap, this.on, super.key});

  final String label;
  final VoidCallback? onTap;

  /// Null: a plain button that is not on or off.
  final bool? on;

  @override
  Widget build(BuildContext context) {
    final lit = on ?? false;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: lit ? Look.ink : Look.paper,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          hoverColor: const Color(0x1434143C),
          highlightColor: const Color(0x2934143C),
          focusColor: const Color(0x3334143C),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  style: Look.body.copyWith(
                    color: lit ? Look.paper : Look.ink,
                    fontWeight: FontWeight.w600,
                    fontVariations: const [FontVariation.weight(600)],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Text that scrolls, with the buttons always in reach below it.
class Sheet extends StatelessWidget {
  const Sheet({
    required this.children,
    this.actions = const [],
    this.always,
    this.top = 20,
    super.key,
  });

  final List<Widget> children;
  final List<Widget> actions;

  /// A button that never scrolls away.
  final Widget? always;
  final double top;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final below = MediaQuery.paddingOf(context).bottom;
      final letter = MediaQuery.textScalerOf(context).scale(20);
      // Large words on a narrow phone need a second line.
      final line = letter * (letter * 9 > box.maxWidth - 80 ? 2.6 : 1.3);
      // On a small phone with large text the buttons would cover everything:
      // there they come after the text.
      final fixed =
          actions.isNotEmpty &&
          (actions.length + (always == null ? 0 : 1)) * (max(line, 28) + 36) <
              box.maxHeight * 0.5;
      final buttons = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, a) in actions.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            a,
          ],
        ],
      );
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    Look.page,
                    top,
                    Look.page,
                    24 + (fixed || always != null ? 0 : below),
                  ),
                  children: [
                    ...children,
                    if (!fixed && actions.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      buttons,
                    ],
                  ],
                ),
              ),
              if (fixed || always != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    Look.page,
                    8,
                    Look.page,
                    16 + below,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (fixed) buttons,
                      if (fixed && always != null) const SizedBox(height: 8),
                      ?always,
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// A page on straw with a title, for everything that is read up close.
class ReadingPage extends StatelessWidget {
  const ReadingPage({
    required this.title,
    required this.children,
    this.onBack,
    this.under,
    this.actions = const [],
    this.corner,
    super.key,
  });

  final String title;
  final String? under;
  final List<Widget> children;
  final VoidCallback? onBack;
  final List<Widget> actions;
  final Widget? corner;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Look.straw,
    body: SafeArea(
      bottom: false,
      child: Sheet(
        top: 8,
        actions: actions,
        children: [
          if (onBack != null || corner != null)
            Row(
              children: [
                if (onBack != null)
                  Transform.translate(
                    offset: const Offset(-14, 0),
                    child: IconTap(
                      Icons.arrow_back,
                      label: 'Back',
                      onTap: onBack,
                    ),
                  ),
                const Spacer(),
                ?corner,
              ],
            )
          else
            const SizedBox(height: 16),
          Semantics(header: true, child: Text(title, style: Look.title)),
          if (under != null) ...[
            const SizedBox(height: 4),
            Text(under!, style: Look.body.copyWith(color: Look.inkSoft)),
          ],
          const SizedBox(height: 20),
          ...children,
        ],
      ),
    ),
  );
}

/// One line that tells how things stand.
class Note extends StatelessWidget {
  const Note(this.text, {this.icon = Icons.info_outline, super.key});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Look.strawDeep,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: Look.ink),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: Look.small.copyWith(color: Look.ink)),
        ),
      ],
    ),
  );
}

/// The app's way to a new page: it opens like a fan from the lower corner.
class FanRoute<T> extends PageRouteBuilder<T> {
  FanRoute(WidgetBuilder page, {super.settings})
    : super(
        transitionDuration: Look.turn,
        reverseTransitionDuration: const Duration(milliseconds: 280),
        pageBuilder: (context, _, _) => page(context),
        transitionsBuilder: (context, a, _, child) =>
            MediaQuery.disableAnimationsOf(context) || a.isCompleted
            ? child
            : AnimatedBuilder(
                animation: a,
                child: child,
                builder: (_, child) => ClipPath(
                  clipper: _FanClipper(
                    Curves.easeInOutCubic.transform(a.value),
                  ),
                  child: child,
                ),
              ),
      );
}

class _FanClipper extends CustomClipper<Path> {
  const _FanClipper(this.t);
  final double t;

  @override
  Path getClip(Size size) {
    final r = size.width + size.height;
    return Path()
      ..moveTo(size.width, size.height)
      ..arcTo(
        Rect.fromCircle(center: Offset(size.width, size.height), radius: r),
        pi,
        pi / 2 * t.clamp(.001, 1),
        false,
      )
      ..close();
  }

  @override
  bool shouldReclip(_FanClipper o) => o.t != t;
}

/// A line to write on.
class Field extends StatelessWidget {
  const Field(
    this.label,
    this.controller, {
    this.onChanged,
    this.onDone,
    this.limit,
    this.lines = 1,
    this.code = false,
    this.email = false,
    this.hidden = false,
    super.key,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onDone;
  final int? limit;
  final int lines;
  final bool code;
  final bool email;
  final bool hidden;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    onChanged: onChanged,
    onSubmitted: onDone == null ? null : (_) => onDone!(),
    maxLength: limit,
    minLines: 1,
    maxLines: lines,
    obscureText: hidden,
    autocorrect: !(code || email || hidden),
    enableSuggestions: !(code || email || hidden),
    keyboardType: email ? TextInputType.emailAddress : null,
    autofillHints: email
        ? const [AutofillHints.username]
        : hidden
        ? const [AutofillHints.password]
        : null,
    textCapitalization: code
        ? TextCapitalization.characters
        : TextCapitalization.sentences,
    style: code ? Look.title.copyWith(letterSpacing: 2) : Look.head,
    decoration: InputDecoration(
      labelText: label,
      labelStyle: Look.body.copyWith(color: Look.inkSoft),
      floatingLabelStyle: Look.small.copyWith(color: Look.ink),
      counterStyle: Look.small.copyWith(fontSize: 14),
      filled: true,
      fillColor: Look.paper,
      contentPadding: const EdgeInsets.all(16),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Look.radius),
        borderSide: const BorderSide(color: Look.inkSoft, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Look.radius),
        borderSide: const BorderSide(color: Look.ink, width: 3),
      ),
    ),
  );
}

/// Whose work this is built on: the letters, the model, the packages.
class LicencesLink extends StatelessWidget {
  const LicencesLink({super.key});

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () =>
        showLicensePage(context: context, applicationName: 'Fantail'),
    style: TextButton.styleFrom(
      foregroundColor: Look.ink,
      minimumSize: const Size(48, 48),
      padding: EdgeInsets.zero,
      textStyle: Look.small,
    ),
    child: const Text('Licences'),
  );
}
