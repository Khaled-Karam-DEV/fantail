import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Small pieces of JSON that stay on this device.
abstract class Store {
  Future<String?> readText(String key);
  Future<void> writeText(String key, String? value);

  Future<void> _tail = Future.value();

  /// Null also when what is there is broken: better an empty start than none.
  Future<Object?> read(String key) async {
    await _tail;
    final text = await readText(key);
    if (text == null) return null;
    try {
      return jsonDecode(text);
    } on FormatException {
      return null;
    }
  }

  /// Writes go one after the other, in the order they were asked for. The
  /// value is taken now. Null removes it.
  Future<void> write(String key, Object? value) {
    final text = value == null ? null : jsonEncode(value);
    final done = _tail.then((_) => writeText(key, text));
    _tail = done.catchError((Object _) {});
    return done;
  }
}

class DeviceStore extends Store {
  DeviceStore([this.prefix = 'fantail.']);

  final String prefix;
  final _prefs = SharedPreferencesAsync();

  @override
  Future<String?> readText(String key) => _prefs.getString('$prefix$key');

  @override
  Future<void> writeText(String key, String? value) => value == null
      ? _prefs.remove('$prefix$key')
      : _prefs.setString('$prefix$key', value);
}

/// The part of [store] that belongs to one patient. A phone that is given to
/// somebody else shows them nothing from before, and what still waits for the
/// clinic is there when the first one comes back.
class OwnStore extends Store {
  OwnStore(this.store, this.owner);

  final Store store;
  final String owner;

  @override
  Future<String?> readText(String key) => store.readText('$owner.$key');

  @override
  Future<void> writeText(String key, String? value) =>
      store.writeText('$owner.$key', value);
}

class MemoryStore extends Store {
  final data = <String, String>{};

  @override
  Future<String?> readText(String key) async => data[key];

  @override
  Future<void> writeText(String key, String? value) async =>
      value == null ? data.remove(key) : data[key] = value;
}
