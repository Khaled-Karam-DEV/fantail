import 'package:fantail/ui/parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kit.dart';
import 'pages_test.dart' show openDemo, tap, until;

/// Two touches before the app could draw anything.
Future<void> twice(WidgetTester t, Finder f, [int ms = 900]) async {
  for (var i = 0; i < 12 && f.evaluate().isEmpty; i++) {
    final list = find.byType(ListView).hitTestable().last;
    await t.drag(list, const Offset(0, -300));
    await pass(t, 300);
  }
  await t.ensureVisible(f);
  await pass(t, 100);
  final at = t.getCenter(f);
  await t.tapAt(at);
  await t.tapAt(at);
  await pass(t, ms);
}

/// The phone's own back button.
Future<void> back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await pass(t, 900);
}

/// Fast fingers, the wrong moment, and words nobody expected.
void main() {
  testWidgets('everything touched twice happens once', (t) async {
    await phone(t);
    await openDemo(t);
    await twice(t, find.byTooltip('Your weeks'));
    await back(t);
    await twice(t, find.text('Start'), 2500);
    await twice(t, find.text('It hurts'));
    await tap(t, find.text('Shoulder'));
    await twice(t, find.text('Back to today'));
    expect(find.text('Start').hitTestable(), findsOneWidget);

    await tap(t, find.text('Ines, physio'));
    await twice(t, find.text('Rosa Lindqvist'));
    await twice(t, find.text('Mark as seen'));
    await twice(t, find.text('Change the plan'));
    await twice(t, find.textContaining('Send'), 1500);
    expect(find.text('Change the plan').hitTestable(), findsOneWidget);
    await back(t);
    expect(find.text('Add a patient').hitTestable(), findsOneWidget);

    await twice(t, find.text('Add a patient'));
    await t.enterText(find.byType(TextField).hitTestable(), 'Noor');
    await pass(t, 100);
    await twice(t, find.byType(CardButton).hitTestable().last, 1500);
    for (
      var i = 0;
      i < 4 && find.text('Add a patient').hitTestable().evaluate().isEmpty;
      i++
    ) {
      await back(t);
    }
    await tap(t, find.text('Noor'));
    expect(t.takeException(), isNull);
  });

  testWidgets('back in the middle saves, and never leaves the app', (t) async {
    await phone(t);
    await openDemo(t);
    // While it still says where to stand.
    await tap(t, find.text('Start'), 100);
    await back(t);
    expect(find.text('Nothing done yet'), findsOneWidget);
    await back(t);
    expect(find.text('Start').hitTestable(), findsOneWidget);
    // After one repetition.
    await tap(t, find.text('Start'), 100);
    await until(t, find.bySemanticsLabel('1 of 4'));
    await back(t);
    expect(find.text('Saved as far as you got'), findsOneWidget);
    await tap(t, find.text('It hurts'), 900);
    await back(t);
    expect(find.text('Start').hitTestable(), findsOneWidget);
    await tap(t, find.byTooltip('About this demo'));
    await back(t);
    expect(find.text('Start').hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('focus goes back to the button that opened the menu', (t) async {
    await phone(t);
    await openDemo(t);
    final menu = find.byTooltip('About this demo');
    bool on() {
      final at = primaryFocus?.context;
      return at != null &&
          find
              .descendant(
                of: menu,
                matching: find.byElementPredicate((e) => e == at),
              )
              .evaluate()
              .isNotEmpty;
    }

    for (var i = 0; i < 15 && !on(); i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await pass(t, 50);
    }
    expect(on(), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await pass(t, 700);
    expect(find.byType(Switch), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await pass(t, 700);
    expect(find.byType(Switch), findsNothing);
    expect(on(), isTrue);
  });

  testWidgets('long, short and foreign words fit', (t) async {
    await phone(t, size: const Size(320, 568));
    await openDemo(t);
    await tap(t, find.text('Ines, physio'));
    for (final name in ['W' * 60, 'محمد عبد الرحمن', '👩🏽‍🦽 O']) {
      await tap(t, find.text('Add a patient'));
      await t.enterText(find.byType(TextField).hitTestable(), name);
      await pass(t, 100);
      await tap(t, find.byType(CardButton).hitTestable().last, 1200);
      await picture(t, 'odd-${name.length}');
      for (
        var i = 0;
        i < 4 && find.text('Add a patient').hitTestable().evaluate().isEmpty;
        i++
      ) {
        await back(t);
      }
      await tap(t, find.text(name));
      await picture(t, 'odd-page-${name.length}');
      await back(t);
      expect(t.takeException(), isNull, reason: name);
    }
  });

  testWidgets('the whole way with nothing but the keyboard', (t) async {
    await phone(t);
    await openDemo(t);

    /// Tab until the words of [name] have the focus, then Enter.
    Future<void> press(String name, [int ms = 1000]) async {
      bool on() {
        final at = primaryFocus?.context;
        final inside = find.byElementPredicate((e) => e == at);
        Iterable<Element> words(Finder f) =>
            find.descendant(of: inside, matching: f).evaluate();
        // A whole page can have the focus too.
        return words(find.text(name)).isNotEmpty &&
            words(find.byType(CardButton)).isEmpty &&
            words(find.byType(Choice)).isEmpty;
      }

      for (var i = 0; i < 40 && !on(); i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await pass(t, 50);
      }
      expect(on(), isTrue, reason: 'no way to "$name"');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await pass(t, ms);
    }

    await press('Start', 3000);
    await press('It hurts');
    await press('Shoulder');
    await press('See what Ines sees');
    await press('Rosa Lindqvist');
    await press('Mark as seen');
    expect(find.text('Mark as seen'), findsNothing);
    await press('Change the plan');
    expect(find.text('Plan for Rosa'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(t.takeException(), isNull);
  });

  testWidgets('every width of a browser window', (t) async {
    for (final (w, h) in const [
      (320.0, 640.0), (375.0, 667.0), (600.0, 900.0), (768.0, 1024.0), //
      (820.0, 1180.0), (1024.0, 768.0), (1280.0, 720.0), (1440.0, 900.0),
    ]) {
      await phone(t, size: Size(w, h));
      await openDemo(t);
      await tap(t, find.text('Start'), 2500);
      await tap(t, find.text('It hurts'), 900);
      await tap(t, find.text('Shoulder'));
      await tap(t, find.text('Back to today'));
      await tap(t, find.byTooltip('Your weeks').first);
      expect(t.takeException(), isNull, reason: '$w');
    }
  });
}
