/// What the clinic's data sits behind: Supabase, the demo on this device, or a
/// plain Postgres in the tests. All three take the same names and answer with
/// the same JSON, so everything above this line exists once.
abstract interface class Wire {
  /// Throws [NoAnswer] when it is not known whether the call arrived.
  Future<Object?> call(String name, Map<String, Object?> args);
}

/// No signal, too slow, busy, or a sign-in that ran out. Never a "no".
class NoAnswer implements Exception {
  const NoAnswer([this.why]);
  final Object? why;

  @override
  String toString() => 'NoAnswer($why)';
}

/// The clinic said no, and says why.
class Refused implements Exception {
  const Refused(this.why);
  final Refusal why;

  @override
  String toString() => 'Refused(${why.name})';
}

enum Refusal {
  wrong('wrong'),
  expired('expired'),
  wait('wait'),
  isPhysio('is_physio'),
  isPatient('is_patient'),
  notYours('not_yours'),
  different('different'),
  bad('bad'),
  changed('changed'),
  full('full'),

  /// Too many sessions in one day. The phone keeps it and asks again.
  later('later');

  const Refusal(this.code);
  final String code;

  static Refusal of(String code) => values.firstWhere((r) => r.code == code);
}
