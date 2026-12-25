import 'dart:async';

import 'package:fantail/data/wire.dart';
import 'package:fantail/ui/look.dart';
import 'package:fantail/ui/parts.dart';
import 'package:fantail/ui/patient_pages.dart';
import 'package:fantail/ui/physio_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kit.dart';

/// The doors of the app: a patient's code, a physio's sign-in, a new clinic.
void main() {
  Future<void> show(WidgetTester t, Widget page) async {
    await phone(t);
    await t.pumpWidget(
      RepaintBoundary(
        key: whole,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: Look.theme,
          home: page,
        ),
      ),
    );
    await pass(t);
  }

  testWidgets('a code: every no has its words, and it is asked once', (
    t,
  ) async {
    final asked = <String>[];
    var next = Completer<void>();
    await show(
      t,
      CodePage(
        onBack: () {},
        onCode: (c) {
          asked.add(c);
          return next.future;
        },
      ),
    );
    Future<void> enter() async {
      // The button of the keyboard, twice, and the button on the page.
      await t.showKeyboard(find.byType(TextField));
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await pass(t, 100);
    }

    await enter();
    expect(asked, isEmpty, reason: 'nothing was typed');
    await t.enterText(find.byType(TextField), 'hq77e m1zwd');
    await pass(t, 100);
    await enter();
    expect(asked, ['hq77e m1zwd']);
    expect(find.text('One moment'), findsOneWidget);
    for (final (Object error, words) in [
      (const Refused(Refusal.wrong), 'doesn’t match'),
      (const Refused(Refusal.expired), 'too old'),
      (const Refused(Refusal.wait), 'Too many tries'),
      (const Refused(Refusal.isPhysio), 'signed in as a physio'),
      (const Refused(Refusal.isPatient), 'already belongs'),
      (const NoAnswer(), 'You need signal once'),
    ]) {
      next.completeError(error);
      next = Completer<void>();
      await pass(t, 200);
      expect(find.textContaining(words), findsOneWidget);
      if (error is Refused && error.why == Refusal.expired) {
        await picture(t, 'code-too-old');
      }
      await t.tap(find.text('Connect'));
      await pass(t, 100);
    }
    expect(asked, hasLength(7));
  });

  testWidgets('a physio signs in: a wrong password is not a lost signal', (
    t,
  ) async {
    var asked = 0;
    Object answer = false;
    await show(
      t,
      SignInPage(
        onBack: () {},
        onSignIn: (e, p) async {
          asked++;
          expect((e, p), ('ines@millrace.test', ' two words '));
          return answer is bool ? answer : throw answer;
        },
      ),
    );
    await t.tap(find.text('Sign in'));
    expect(asked, 0);
    await t.enterText(find.byType(TextField).first, ' ines@millrace.test ');
    await t.enterText(find.byType(TextField).last, ' two words ');
    await t.tap(find.text('Sign in'));
    await pass(t, 200);
    expect(find.text('E-mail and password don’t match'), findsOneWidget);
    await picture(t, 'sign-in');
    answer = const NoAnswer();
    await t.tap(find.text('Sign in'));
    await pass(t, 200);
    expect(find.text('No answer. Check your connection'), findsOneWidget);
    expect(find.text('E-mail and password don’t match'), findsNothing);
    expect(asked, 2);
  });

  testWidgets('a new clinic needs both names', (t) async {
    final asked = <(String, String)>[];
    await show(
      t,
      ClinicPage(
        onBack: () {},
        onOpen: (n, c) async {
          asked.add((n, c));
          throw const NoAnswer();
        },
      ),
    );
    await t.enterText(find.byType(TextField).first, ' Ines Calloway ');
    await pass(t, 100);
    await t.tap(find.text('Open'));
    expect(asked, isEmpty);
    await t.enterText(find.byType(TextField).last, 'Millrace Physio');
    await pass(t, 100);
    await t.tap(find.text('Open'));
    await pass(t, 200);
    expect(asked, [('Ines Calloway', 'Millrace Physio')]);
    expect(find.textContaining('No answer'), findsOneWidget);
    await picture(t, 'clinic');
  });

  testWidgets('a button answers the keyboard, in a browser too', (t) async {
    var asked = 0;
    await show(t, Scaffold(body: CardButton('Start', onTap: () => asked++)));
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await pass(t, 100);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(asked, 1);
    // There Enter has a name of its own.
    Actions.invoke(primaryFocus!.context!, const ButtonActivateIntent());
    expect(asked, 2);
  });
}
