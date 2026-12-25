import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_litert/flutter_litert.dart' hide Point;

import 'picture.dart';

/// Finds the joints in a picture, away from the screen's thread so that the
/// fans stay smooth. The pictures never leave the memory of this phone.
class Tracker {
  Tracker._(this._isolate, this._to, this._answers);

  final Isolate _isolate;
  final SendPort _to;
  final StreamIterator<Object?> _answers;
  Future<Object?>? _asked;
  bool _closed = false;

  static Future<Tracker> open(Uint8List model) async {
    final port = ReceivePort();
    final isolate = await Isolate.spawn(_work, (port.sendPort, model));
    final answers = StreamIterator<Object?>(port);
    await answers.moveNext();
    final first = answers.current;
    if (first is! SendPort) {
      port.close();
      throw StateError('The model does not run here: $first');
    }
    return Tracker._(isolate, first, answers);
  }

  /// One at a time: ask again when the answer is there. Null after an error.
  Future<List<double>?> look(Shot s) async {
    if (_closed) return null;
    _to.send(s);
    return await (_asked = _answer()) as List<double>?;
  }

  Future<Object?> _answer() async =>
      await _answers.moveNext() ? _answers.current : null;

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _to.send(null);
    // The picture it is looking at comes first. Then it says goodbye, after it
    // has freed the model.
    await Future.any([
      (_asked ?? Future<void>.value()).then((_) => _answer()),
      Future<void>.delayed(const Duration(seconds: 1)),
    ]);
    await _answers.cancel();
    _isolate.kill();
  }

  static Future<void> _work((SendPort, Uint8List) start) async {
    final (back, model) = start;
    final Interpreter net;
    try {
      net = Interpreter.fromBuffer(
        model,
        options: InterpreterOptions()
          ..addDelegate(
            XNNPackDelegate(options: XNNPackDelegateOptions(numThreads: 4)),
          ),
      )..allocateTensors();
    } on Object catch (e) {
      back.send('$e');
      return;
    }
    final port = ReceivePort();
    back.send(port.sendPort);
    await for (final m in port) {
      if (m is! Shot) break;
      try {
        net.getInputTensor(0).data = toModel(m);
        net.invoke();
        final bytes = Uint8List.fromList(net.getOutputTensor(0).data);
        back.send(bytes.buffer.asFloat32List(0, 51).toList());
      } on Object {
        back.send(null);
      }
    }
    net.close();
    port.close();
    back.send(null);
  }
}
