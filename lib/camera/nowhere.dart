import '../app/reminder.dart';
import '../data/models.dart';
import '../motion/eyes.dart';

/// The web has no camera tracking and no reminders. The app says so.
Eyes Function(PlanItem)? get camera => null;

Bell? bell() => null;

void settings() {}

void awake(bool on) {}

Future<String> zone() async => 'UTC';
