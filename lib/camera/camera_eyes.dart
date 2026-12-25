import 'dart:async';
import 'dart:math';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';

import '../motion/body.dart';
import '../motion/eyes.dart';
import 'picture.dart';
import 'tracker.dart';

/// The front camera of the phone. Every picture is looked at once and thrown
/// away: nothing is written, nothing is sent, and there is no microphone.
class CameraEyes implements Eyes {
  CameraController? _camera;
  Tracker? _tracker;
  bool _closed = false;
  bool _busy = false;

  @override
  bool get stays => true;

  @override
  Future<void> open(
    Stopwatch watch,
    void Function(int ms, Body? body) seen,
  ) async {
    try {
      // The turning below is right for a phone that stands upright.
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
      final all = await availableCameras();
      if (all.isEmpty) throw const EyesClosed(WhyClosed.broken);
      final front = all.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => all.first,
      );
      final camera = _camera = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );
      await camera.initialize();
      if (_closed) return await _free();
      final model = await rootBundle.load(
        'assets/model/movenet_thunder_int8.tflite',
      );
      _tracker = await Tracker.open(Uint8List.sublistView(model));
      if (_closed) return await _free();
      await camera.startImageStream(
        (i) => _look(i, front, watch.elapsedMilliseconds, seen),
      );
    } on CameraException catch (e) {
      await close();
      throw EyesClosed(
        e.code.startsWith('CameraAccess')
            ? WhyClosed.refused
            : WhyClosed.broken,
      );
    } on EyesClosed {
      await close();
      rethrow;
    } on Object {
      await close();
      throw const EyesClosed(WhyClosed.broken);
    }
  }

  Future<void> _look(
    CameraImage i,
    CameraDescription camera,
    int ms,
    void Function(int, Body?) seen,
  ) async {
    // While the model works, the pictures in between are dropped.
    if (_busy || _closed || i.planes.length < 3) return;
    _busy = true;
    try {
      final [y, u, v, ...] = i.planes;
      final shot = Shot(
        wide: i.width,
        high: i.height,
        y: y.bytes,
        u: u.bytes,
        v: v.bytes,
        yRow: y.bytesPerRow,
        uvRow: u.bytesPerRow,
        uvStep: max(1, u.bytesPerPixel ?? 1),
        turn: camera.sensorOrientation % 360,
      );
      final answer = await _tracker?.look(shot);
      if (_closed) return;
      seen(ms, answer == null ? null : fromModel(answer, ms, shot.shape));
    } finally {
      _busy = false;
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _free();
  }

  Future<void> _free() async {
    final c = _camera, t = _tracker;
    _camera = null;
    _tracker = null;
    try {
      if (c != null && c.value.isStreamingImages) await c.stopImageStream();
      await c?.dispose();
    } on Object {
      // It is gone already.
    }
    await t?.close();
    await SystemChrome.setPreferredOrientations([]);
  }
}
