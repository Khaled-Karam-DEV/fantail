import 'package:fantail/app/store.dart';
import 'package:fantail/data/clinic.dart';
import 'package:fantail/data/cloud.dart';
import 'package:fantail/data/demo_wire.dart';
import 'package:fantail/data/wire.dart';
import 'package:fantail/ui/look.dart';
import 'package:fantail/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cases.dart';
import 'kit.dart';

/// Signing in and out, over the clinic of the demo.
class _Clinic implements Cloud {
  _Clinic(this.clinic);
  final DemoClinic clinic;
  Wire? _in;

  @override
  Duration get patience => Duration.zero;
  @override
  bool get signedIn => _in != null;
  @override
  Future<Object?> call(String name, Map<String, Object?> args) =>
      _in!.call(name, args);
  @override
  Future<void> beNobody() async =>
      _in ??= clinic.as('somebody', anonymous: true);
  @override
  Future<bool> signIn(String email, String password) async {
    _in = clinic.as(email);
    return true;
  }

  @override
  Future<void> signOut() async => _in = null;
}

/// The whole way through the doors, in and out again.
void main() {
  late _Clinic cloud;

  Future<void> open(WidgetTester t) async {
    await phone(t);
    cloud = _Clinic(DemoClinic(clock: () => DateTime.now().toUtc()));
    await t.pumpWidget(
      MaterialApp(
        theme: Look.theme,
        home: Shell(Parts(store: MemoryStore(), cloud: cloud)),
      ),
    );
    await pass(t);
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await pass(t);
  }

  Future<void> signIn(WidgetTester t) async {
    await tap(t, find.text('I am a physio'));
    await t.enterText(find.byType(TextField).first, 'ines@millrace.test');
    await t.enterText(find.byType(TextField).last, 'words');
    await tap(t, find.text('Sign in'));
  }

  testWidgets('signing out leads to the first page, also on the first day', (
    t,
  ) async {
    await open(t);
    await signIn(t);
    expect(find.text('Your clinic'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'Ines Calloway');
    await t.enterText(find.byType(TextField).last, 'Millrace Physio');
    await pass(t, 100);
    await tap(t, find.text('Open'));
    expect(find.text('Millrace Physio'), findsOneWidget);
    await tap(t, find.byTooltip('Sign out'));
    expect(find.text('I have a code'), findsOneWidget);

    await signIn(t);
    expect(find.text('Millrace Physio'), findsOneWidget);
    await tap(t, find.byTooltip('Sign out'));
    expect(find.text('I have a code'), findsOneWidget);
  });

  testWidgets('the phone’s back button leads from every door to the first '
      'page', (t) async {
    await open(t);
    for (final door in ['I have a code', 'I am a physio']) {
      await tap(t, find.text(door));
      expect(find.text(door), findsNothing);
      await t.binding.handlePopRoute();
      await pass(t);
      expect(find.text(door), findsOneWidget, reason: door);
    }
    await signIn(t);
    expect(find.text('Your clinic'), findsOneWidget);
    await t.binding.handlePopRoute();
    await pass(t);
    expect(find.text('I am a physio'), findsOneWidget);
    expect(cloud.signedIn, isFalse);
  });

  testWidgets('a patient comes in with a code', (t) async {
    await open(t);
    final ines = Clinic(cloud.clinic.as('ines@millrace.test'));
    await ines.openClinic('Ines Calloway', 'Millrace Physio', 'UTC');
    final rosa = await addPatient(ines, 'Rosa Lindqvist');
    await sendPlan(ines, rosa, weekdays: [1, 2, 3, 4, 5, 6, 7]);
    final code = await ines.newCode(rosa);
    await tap(t, find.text('I have a code'));
    await t.enterText(find.byType(TextField), code.code.toLowerCase());
    await pass(t, 100);
    await tap(t, find.text('Connect'));
    expect(find.textContaining('2 exercises'), findsOneWidget);
  });
}
