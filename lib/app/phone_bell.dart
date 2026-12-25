import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_10y.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

import '../ui/look.dart';
import 'reminder.dart';

/// Reminders on Android. Not to the second: that would need a permission that
/// an exercise app should not ask for.
class PhoneBell implements Bell {
  final _plugin = FlutterLocalNotificationsPlugin();
  static const _kind = 'reminder';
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
      if (!(await _android?.requestNotificationsPermission() ?? false)) {
        return false;
      }
      // Allowed, but this kind of notification can be switched off alone.
      final kinds = await _android?.getNotificationChannels() ?? const [];
      return !kinds.any(
        (k) => k.id == _kind && k.importance == Importance.none,
      );
    } on Object {
      return false;
    }
  }

  Future<void> _last = Future.value();

  /// One after the other: the demo's last word may still be on its way.
  @override
  Future<void> ring(List<DateTime> times, String title, String text) {
    final done = _last.then((_) => _ring(times, title, text));
    _last = done.catchError((Object _) {});
    return done;
  }

  Future<void> _ring(List<DateTime> times, String title, String text) async {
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
            _kind,
            'Exercise reminders',
            channelDescription: 'On the days of your plan',
            color: Look.ink,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
