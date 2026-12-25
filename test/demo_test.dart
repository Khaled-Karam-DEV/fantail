import 'package:fantail/data/clinic.dart';
import 'package:fantail/data/demo_wire.dart';
import 'package:flutter_test/flutter_test.dart';

import 'cases.dart';

class DemoWorld implements World {
  var _ahead = Duration.zero;
  late final clinic = DemoClinic(clock: () => now);

  @override
  DateTime get now => DateTime.now().toUtc().add(_ahead);

  @override
  Clinic as(String who, {bool anonymous = false}) =>
      Clinic(clinic.as(who, anonymous: anonymous));

  @override
  Future<void> later(Duration d) async => _ahead += d;
}

void main() => group('the demo', () => cases(() async => DemoWorld()));
