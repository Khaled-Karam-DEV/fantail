import 'backend.dart';

/// An invented clinic that lives on this device only.
class DemoBackend implements Backend {
  @override
  bool get isDemo => true;

  @override
  Future<Me> whoAmI() async => const PatientMe(
    id: 'rosa',
    name: 'Rosa Lindqvist',
    physio: 'Ines Calloway',
    clinic: 'Millrace Physio',
  );
}
