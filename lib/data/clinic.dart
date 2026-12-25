import 'dart:math';

import 'models.dart';
import 'wire.dart';

/// Everything the app can ask of a clinic. It does not know what is behind the
/// [Wire]. Every call throws [Refused] for a no and [NoAnswer] for silence.
class Clinic {
  Clinic(this._wire);

  final Wire _wire;

  Future<Json> _ask(String name, [Json args = const {}]) async {
    final answer = await _wire.call(name, args);
    if (answer is! Map) throw NoAnswer('$name answered $answer');
    final json = answer.cast<String, Object?>();
    if (json['refused'] case final String why) throw Refused(Refusal.of(why));
    return json;
  }

  Future<Me> whoAmI() async => Me.read(await _ask('who'));

  Future<PatientFile> file(String patient, {DateTime? since}) async {
    final j = await _wire.call('patient_file', {
      'p_patient': patient,
      'p_since': dayText(since ?? DateTime.utc(2000)),
    });
    if (j == null) throw const Refused(Refusal.notYours);
    return PatientFile.read((j as Map).cast());
  }

  /// All patients of this physio with their sessions since [since].
  Future<List<PatientFile>> files(DateTime since) async => listOf(
    await _wire.call('patient_files', {'p_since': dayText(since)}),
    PatientFile.read,
  );

  Future<void> openClinic(String name, String clinic, String zone) =>
      _ask('open_clinic', {'p_name': name, 'p_clinic': clinic, 'p_zone': zone});

  /// [id] is made by the form, so pressing twice adds one patient.
  Future<void> addPatient(String id, String name) =>
      _ask('add_patient', {'p_id': id, 'p_name': name});

  Future<({String code, DateTime until})> newCode(String patient) async {
    final j = await _ask('new_code', {'p_patient': patient});
    return (
      code: j['code']! as String,
      until: DateTime.parse(j['until']! as String),
    );
  }

  Future<void> useCode(String code) => _ask('use_code', {'p_code': code});

  /// [base] is the version the form was opened with, 0 for a first plan.
  Future<void> sendPlan(
    String patient, {
    required String id,
    required int base,
    required List<int> weekdays,
    required String note,
    required List<PlanItem> items,
  }) => _ask('send_plan', {
    'p_id': id,
    'p_patient': patient,
    'p_base': base,
    'p_weekdays': weekdays,
    'p_note': note,
    'p_items': [for (final i in items) i.toJson()],
  });

  /// [session] is what the phone wrote down when it ended. It is sent as it is,
  /// every time, because the clinic compares it.
  Future<void> finish(Json session) => _ask('finish_session', {'p': session});

  /// It hurt after all, when the session was already finished.
  Future<void> sayHurt(String session, Hurt hurt) =>
      _ask('say_hurt', {'p_session': session, 'p_hurt': hurt.sent});

  Future<void> sayWhere(String session, Place place) =>
      _ask('say_where', {'p_session': session, 'p_place': place.name});

  Future<void> sawHurt(String session) =>
      _ask('saw_hurt', {'p_session': session});

  Future<void> forgetPatient(String patient) =>
      _ask('forget_patient', {'p_patient': patient});
}

final _dice = Random.secure();

/// A random id (UUID version 4).
String newId() {
  final b = List.generate(16, (_) => _dice.nextInt(256));
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final h = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}'
      '-${h.substring(16, 20)}-${h.substring(20)}';
}
