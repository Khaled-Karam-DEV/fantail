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
  LicenseRegistry.addLicense(licences);
  final parts = Parts(
    store: DeviceStore(),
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

/// The packages bring their own. These two came as files.
Stream<LicenseEntry> licences() async* {
  for (final (name, file) in [
    ('Atkinson Hyperlegible Next', 'assets/fonts/OFL.txt'),
    ('MoveNet Thunder, Google', 'assets/model/LICENSE.txt'),
  ]) {
    yield LicenseEntryWithLineBreaks([name], await rootBundle.loadString(file));
  }
}

class FantailApp extends StatefulWidget {
  const FantailApp(this.parts, {super.key});

  final Parts parts;

  @override
  State<FantailApp> createState() => _FantailAppState();
}

class _FantailAppState extends State<FantailApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    // Before the one of [MaterialApp], which would put a second page on top.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// There is one page. An address changed by hand changes nothing.
  @override
  Future<bool> didPushRouteInformation(RouteInformation _) async => true;

  Route<void> _start(RouteSettings? _) =>
      MaterialPageRoute(builder: (_) => Shell(widget.parts));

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
      // An address with more in it leads to the same page.
      onGenerateRoute: _start,
      onGenerateInitialRoutes: (_) => [_start(null)],
    ),
  );
}
