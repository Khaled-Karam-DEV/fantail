import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_10y.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

import 'reminder.dart';

/// Reminders on Android. Not to the second: that would need a permission that
/// an exercise app should not ask for.
class PhoneBell implements Bell {
  final _plugin = FlutterLocalNotificationsPlugin();
  late final Future<void> _ready = _open();

  Future<void> _open() async {
    zones.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } on Object {
      // An unknown zone: the times below are moments, so they still fit.
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_reminder'),
      ),
    );
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<bool> allow() async {
    try {
      await _ready;
      return await _android?.requestNotificationsPermission() ?? false;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> ring(List<DateTime> times, String title, String text) async {
    await _ready;
    await _plugin.cancelAll();
    for (final (i, t) in times.indexed) {
      await _plugin.zonedSchedule(
        id: i,
        title: title,
        body: text,
        scheduledDate: tz.TZDateTime.from(t, tz.local),
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'reminder',
            'Exercise reminders',
            channelDescription: 'On the days of your plan',
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
