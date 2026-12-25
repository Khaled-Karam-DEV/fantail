import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/backend.dart';
import 'data/demo_backend.dart';
import 'ui/look.dart';
import 'ui/start_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // The wall goes to the edges of the phone.
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
      systemNavigationBarContrastEnforced: false,
    ),
  );
  runApp(FantailApp(backend: DemoBackend()));
}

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
