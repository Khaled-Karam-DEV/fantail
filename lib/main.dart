import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app/store.dart';
import 'app/voice.dart';
import 'camera/nowhere.dart' if (dart.library.io) 'camera/here.dart' as phone;
import 'data/cloud.dart';
import 'ui/look.dart';
import 'ui/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Atkinson Hyperlegible Next',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final parts = Parts(
    store: DeviceStore(),
    demoStore: DeviceStore('fantail.demo.'),
    cloud: await Cloud.open(),
    bell: phone.bell(),
    voice: PhoneVoice(),
    camera: phone.camera,
    awake: phone.awake,
    settings: phone.settings,
    zone: phone.zone,
  );
  runApp(FantailApp(parts));
  // The wall goes to the edges of the phone. Before the first frame Android
  // has no window yet, and forgets it.
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
  );
}

class FantailApp extends StatelessWidget {
  const FantailApp(this.parts, {super.key});

  final Parts parts;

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
      home: Shell(parts),
    ),
  );
}
