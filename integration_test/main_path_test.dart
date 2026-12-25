import 'package:fantail/app/store.dart';
import 'package:fantail/main.dart';
import 'package:fantail/ui/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// The main path in a real browser or on a real phone, with the real clock and
/// the device's own storage: open the demo, do repetitions, it hurts, and the
/// physio sees it, also after the app was closed.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('from the first tap to the physio', (t) async {
    Future<void> until(Finder f) async {
      final end = DateTime.now().add(const Duration(seconds: 40));
      while (f.evaluate().isEmpty) {
        if (DateTime.now().isAfter(end)) fail('Never came: $f');
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.pump(const Duration(milliseconds: 500));
    }

    Future<void> tap(Finder f) async {
      await until(f);
      await t.ensureVisible(f.first);
      await t.pump(const Duration(milliseconds: 100));
      await t.tap(f.first);
      await t.pump(const Duration(milliseconds: 600));
    }

    final store = DeviceStore('fantail.test.');
    await store.write('clinic', null);
    Future<void> open() async {
      await t.pumpWidget(FantailApp(Parts(store: store), key: UniqueKey()));
      await tap(find.text('Try it, no sign-up'));
    }

    await open();
    await tap(find.text('Start'));
    await until(find.bySemanticsLabel('2 of 4'));
    await tap(find.text('It hurts'));
    await until(find.text('Ines can see it now.'));
    await tap(find.text('Shoulder'));

    await open();
    final tab = find.text('Ines, physio');
    if (tab.evaluate().isNotEmpty) await tap(tab);
    await until(find.text('It hurt today, shoulder'));
    await store.write('clinic', null);
  });
}
