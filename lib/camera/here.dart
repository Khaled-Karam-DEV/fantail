import 'dart:async';
import 'dart:io';

import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app/phone_bell.dart';
import '../app/reminder.dart';
import '../data/models.dart';
import '../motion/eyes.dart';
import 'camera_eyes.dart';

/// What only the phone app can do. The web has the empty twin, nowhere.dart.
Eyes Function(PlanItem)? get camera =>
    Platform.isAndroid ? (_) => CameraEyes() : null;

Bell? bell() => Platform.isAndroid ? PhoneBell() : null;

void settings() => unawaited(openAppSettings());

void awake(bool on) =>
    unawaited(WakelockPlus.toggle(enable: on).catchError((Object _) {}));

Future<String> zone() async {
  try {
    return (await FlutterTimezone.getLocalTimezone()).identifier;
  } on Object {
    return 'UTC';
  }
}
