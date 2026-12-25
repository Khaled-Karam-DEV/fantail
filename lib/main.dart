import 'package:flutter/material.dart';

import 'data/backend.dart';
import 'data/demo_backend.dart';
import 'ui/look.dart';
import 'ui/start_page.dart';

void main() => runApp(FantailApp(backend: DemoBackend()));

class FantailApp extends StatelessWidget {
  const FantailApp({required this.backend, super.key});

  final Backend backend;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Fantail',
    debugShowCheckedModeBanner: false,
    theme: Look.theme,
    home: StartPage(onDemo: () {}),
  );
}
