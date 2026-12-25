import 'dart:math';

/// The 17 points the tracking model finds, in the model's own order.
/// Left and right are the person's own.
enum Joint {
  nose,
  leftEye,
  rightEye,
  leftEar,
  rightEar,
  leftShoulder,
  rightShoulder,
  leftElbow,
  rightElbow,
  leftWrist,
  rightWrist,
  leftHip,
  rightHip,
  leftKnee,
  rightKnee,
  leftAnkle,
  rightAnkle,
}

enum Side {
  left,
  right;

  Joint get shoulder => _of(Joint.leftShoulder, Joint.rightShoulder);
  Joint get elbow => _of(Joint.leftElbow, Joint.rightElbow);
  Joint get wrist => _of(Joint.leftWrist, Joint.rightWrist);
  Joint get hip => _of(Joint.leftHip, Joint.rightHip);
  Joint get knee => _of(Joint.leftKnee, Joint.rightKnee);
  Joint get ankle => _of(Joint.leftAnkle, Joint.rightAnkle);
  Joint get ear => _of(Joint.leftEar, Joint.rightEar);

  Joint _of(Joint l, Joint r) => this == left ? l : r;
}

/// A point in the picture. Both axes are measured in picture heights, so an
/// angle is the same in a wide and in a tall picture. `y` grows downwards.
class Spot {
  const Spot(this.x, this.y, [this.sure = 1]);

  final double x;
  final double y;

  /// How sure the model is, 0 to 1.
  final double sure;

  double to(Spot o) => sqrt(pow(o.x - x, 2) + pow(o.y - y, 2));
  Spot mid(Spot o) => Spot((x + o.x) / 2, (y + o.y) / 2, min(sure, o.sure));
}

/// One body at one moment, as the camera sees it (not mirrored).
class Body {
  const Body(this.ms, this.spots, {this.wide = .75});

  /// Milliseconds on a clock that never goes back.
  final int ms;
  final List<Spot> spots;

  /// Width of the picture, in picture heights.
  final double wide;

  Spot operator [](Joint j) => spots[j.index];

  Spot get shoulders => this[Joint.leftShoulder].mid(this[Joint.rightShoulder]);
  Spot get hips => this[Joint.leftHip].mid(this[Joint.rightHip]);
}

/// The angle at [at] between the lines to [a] and [b], 0 to 180 degrees.
double angleAt(Spot at, Spot a, Spot b) {
  final one = atan2(a.y - at.y, a.x - at.x);
  final two = atan2(b.y - at.y, b.x - at.x);
  final d = (one - two).abs() % (2 * pi);
  return (d > pi ? 2 * pi - d : d) * 180 / pi;
}

/// How far the line from [top] to [bottom] is from hanging straight down.
/// Positive when the bottom end is to the right in the picture.
double tilt(Spot top, Spot bottom) =>
    atan2(bottom.x - top.x, bottom.y - top.y) * 180 / pi;
