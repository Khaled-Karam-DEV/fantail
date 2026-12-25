import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui/look.dart';
import 'ui/start_page.dart';

void main() {
  runApp(const FantailApp());
  // The wall goes to the edges of the phone. Before the first frame Android
  // has no window yet, and forgets it.
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
  );
}

class FantailApp extends StatelessWidget {
  const FantailApp({super.key});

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
