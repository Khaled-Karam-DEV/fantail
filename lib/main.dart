import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/backend.dart';
import 'data/demo_backend.dart';
import 'ui/look.dart';
import 'ui/start_page.dart';

void main() {
  runApp(FantailApp(backend: DemoBackend()));
  // The wall goes to the edges of the phone. Before the first frame Android
  // has no window yet, and forgets it.
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
  );
}

class FantailApp extends StatelessWidget {
  const FantailApp({required this.backend, super.key});

  final Backend backend;

  @override
  Widget build(BuildContext context) => AnnotatedRegion(
    value: const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    ),
    child: MaterialApp(
      title: 'Fantail',
      debugShowCheckedModeBanner: false,
      theme: Look.theme,
      home: StartPage(onDemo: () {}),
    ),
  );
}
