import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';

/// Reads numbers and hints aloud, because the phone stands two metres away.
abstract interface class Voice {
  void say(String words);
  void stop();
}

class SilentVoice implements Voice {
  const SilentVoice();
  @override
  void say(String words) {}
  @override
  void stop() {}
}

/// The phone's own voice. Without one the app is silent, never broken.
class PhoneVoice implements Voice {
  late final _tts = _start();

  static Future<FlutterTts?> _start() async {
    try {
      final t = FlutterTts();
      await t.setLanguage('en-GB');
      await t.setSpeechRate(.5);
      return t;
    } on Object {
      return null;
    }
  }

  @override
  void say(String words) => _do((t) async {
    // The newest thing is the only one that matters.
    await t.stop();
    await t.speak(words);
    return null;
  });

  @override
  void stop() => _do((t) => t.stop());

  void _do(Future<Object?> Function(FlutterTts) f) => unawaited(
    _tts
        .then((t) async => t == null ? null : await f(t))
        .catchError((Object _) => null),
  );
}
