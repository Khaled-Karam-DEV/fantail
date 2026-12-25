import 'dart:async';
import 'dart:typed_data';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:fantail/camera/camera_eyes.dart';
import 'package:fantail/motion/eyes.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// These live as long as the test.
// ignore_for_file: close_sinks

/// A phone's camera, without the phone.
class _Phone extends CameraPlatform {
  final log = <String>[];
  final _ready = StreamController<CameraInitializedEvent>.broadcast();
  final frames = StreamController<CameraImageData>.broadcast();
  final _errors = StreamController<CameraErrorEvent>.broadcast();
  final _turns = StreamController<DeviceOrientationChangedEvent>.broadcast();
  String? fails;

  /// Opening waits for this.
  Completer<void>? slow;

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'back',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 90,
    ),
    CameraDescription(
      name: 'front',
      lensDirection: CameraLensDirection.front,
      sensorOrientation: 270,
    ),
  ];

  @override
  Future<int> createCameraWithSettings(
    CameraDescription camera,
    MediaSettings? settings,
  ) async {
    log.add('${camera.name}${settings!.enableAudio ? ' with sound' : ''}');
    return 1;
  }

  @override
  Future<void> initializeCamera(
    int id, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    await slow?.future;
    if (fails case final why?) throw CameraException(why, '');
    scheduleMicrotask(
      () => _ready.add(
        CameraInitializedEvent(
          id,
          64,
          48,
          ExposureMode.auto,
          false,
          FocusMode.auto,
          false,
        ),
      ),
    );
  }

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int id) => _ready.stream;
  @override
  Stream<CameraErrorEvent> onCameraError(int id) => _errors.stream;
  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      _turns.stream;
  @override
  bool supportsImageStreaming() => true;
  @override
  Stream<CameraImageData> onStreamedFrameAvailable(
    int id, {
    CameraImageStreamOptions? options,
  }) => frames.stream;
  @override
  Future<void> dispose(int id) async => log.add('off');
}

CameraImageData get _grey {
  CameraImagePlane plane(int size, int row) => CameraImagePlane(
    bytes: Uint8List(size)..fillRange(0, size, 128),
    bytesPerRow: row,
    bytesPerPixel: 1,
  );
  return CameraImageData(
    format: const CameraImageFormat(ImageFormatGroup.yuv420, raw: 35),
    planes: [plane(64 * 48, 64), plane(32 * 24, 32), plane(32 * 24, 32)],
    height: 48,
    width: 64,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Phone camera;
  late Stopwatch watch;
  setUp(() {
    CameraPlatform.instance = camera = _Phone();
    watch = Stopwatch()..start();
  });

  test(
    'looks with the front camera, without sound, and then lets go',
    () async {
      final eyes = CameraEyes();
      final seen = Completer<void>();
      await eyes.open(watch, (ms, body) {
        expect(body, isNull, reason: 'nobody is there');
        seen.complete();
      });
      camera.frames.add(_grey);
      await seen.future;
      await eyes.close();
      expect(camera.log, ['front', 'off']);
      expect(camera.frames.hasListener, isFalse);
    },
  );

  test('closed while it opens, nothing stays on', () async {
    camera.slow = Completer();
    final eyes = CameraEyes();
    final opening = eyes.open(watch, (_, _) => fail('it looked'));
    await pumpEventQueue();
    final closing = eyes.close();
    camera.slow!.complete();
    await Future.wait([opening, closing]);
    await pumpEventQueue();
    expect(camera.log.last, 'off');
    expect(camera.frames.hasListener, isFalse);
  });

  test('an answer that comes after closing is not heard', () async {
    final eyes = CameraEyes();
    var closed = false;
    await eyes.open(watch, (_, _) {
      if (closed) fail('it spoke after closing');
    });
    camera.frames.add(_grey);
    await Future<void>.delayed(Duration.zero);
    closed = true;
    await eyes.close();
    await Future<void>.delayed(const Duration(milliseconds: 800));
  });

  for (final (code, why) in [
    ('CameraAccessDenied', WhyClosed.refused),
    ('CameraAccessDeniedWithoutPrompt', WhyClosed.refused),
    ('cameraInUse', WhyClosed.broken),
  ]) {
    test('$code is ${why.name}', () async {
      camera.fails = code;
      await expectLater(
        CameraEyes().open(watch, (_, _) {}),
        throwsA(isA<EyesClosed>().having((e) => e.why, 'why', why)),
      );
      expect(camera.log.last, 'off');
    });
  }
}
