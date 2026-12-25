/// The one door to the data. No screen knows what is behind it: the demo on
/// this device, or a clinic's own database.
abstract interface class Backend {
  /// The demo says so on every screen.
  bool get isDemo;

  /// Who is using this phone.
  Future<Me> whoAmI();
}

sealed class Me {
  const Me();
}

class Stranger extends Me {
  const Stranger();
}

class PatientMe extends Me {
  const PatientMe({
    required this.id,
    required this.name,
    required this.physio,
    required this.clinic,
  });

  final String id;
  final String name;
  final String physio;
  final String clinic;
}
