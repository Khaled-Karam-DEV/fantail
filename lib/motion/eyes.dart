import 'body.dart';

/// Where bodies come from: the camera, or the prepared movements of the demo.
abstract interface class Eyes {
  /// Starts looking. Throws [EyesClosed] when that is not possible.
  Future<void> open(void Function(int ms, Body? body) seen);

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
