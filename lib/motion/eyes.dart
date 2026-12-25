import 'body.dart';

/// Where bodies come from: the camera, or the prepared movements of the demo.
abstract interface class Eyes {
  /// Starts looking, in the time of [watch]: one watch runs for the whole
  /// session, also while the eyes are closed, because the counter only believes
  /// a time that goes forward. Throws [EyesClosed] when that is not possible.
  Future<void> open(Stopwatch watch, void Function(int ms, Body? body) seen);

  /// Good for every exercise, so they stay open in between.
  bool get stays;

  Future<void> close();
}

enum WhyClosed {
  /// The person said no to the camera.
  refused,

  /// No camera, or another app holds it.
  broken,

  /// This device can't track a body: the web version.
  notHere,
}

class EyesClosed implements Exception {
  const EyesClosed(this.why);
  final WhyClosed why;
}
