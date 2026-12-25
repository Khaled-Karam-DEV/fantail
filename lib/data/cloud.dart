import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'wire.dart';

/// The clinic's real database.
class Cloud implements Wire {
  Cloud(this._client, {this.patience = const Duration(seconds: 15)});

  final SupabaseClient _client;

  /// After this long without an answer, we do not know.
  final Duration patience;

  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Null when the app was built without a project: then there is only the demo.
  static Future<Cloud?> open() async {
    if (!complete(_url, _key)) return null;
    final s = await Supabase.initialize(url: _url, publishableKey: _key);
    return Cloud(s.client);
  }

  /// Half a setting is a mistake, and must not look like the demo.
  static bool complete(String url, String key) {
    if (url.isEmpty != key.isEmpty) {
      throw StateError(
        'SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY go together: '
        'give both, or none for the demo',
      );
    }
    return url.isNotEmpty;
  }

  bool get signedIn => _client.auth.currentSession != null;

  @override
  Future<Object?> call(String name, Map<String, Object?> args) =>
      _call(name, args);

  Future<Object?> _call(
    String name,
    Map<String, Object?> args, {
    bool again = false,
  }) async {
    try {
      return await _client.rpc<Object?>(name, params: args).timeout(patience);
    } on PostgrestException catch (e) {
      // The library judges a sign-in by the phone's clock, and a slow clock
      // calls an old one good. The server knows better: renew it, once.
      if (again || !signedIn || !_signInRanOut(e)) throw NoAnswer(e);
      try {
        await _client.auth.refreshSession().timeout(patience);
      } on Object catch (e) {
        throw NoAnswer(e);
      }
      return _call(name, args, again: true);
    } on Object catch (e) {
      // Refusals are answers. Anything thrown means: we do not know.
      throw NoAnswer(e);
    }
  }

  static bool _signInRanOut(PostgrestException e) =>
      e.code == '401' || (e.code?.startsWith('PGRST30') ?? false);

  /// A patient has no name and no password here: the code says who they are.
  Future<void> beNobody() async {
    if (signedIn) return;
    try {
      await _client.auth.signInAnonymously().timeout(patience);
    } on Object catch (e) {
      throw NoAnswer(e);
    }
  }

  /// False when the e-mail and the password do not belong together.
  Future<bool> signIn(String email, String password) async {
    try {
      await _client.auth
          .signInWithPassword(email: email, password: password)
          .timeout(patience);
      return true;
    } on AuthApiException catch (e) {
      if (e.statusCode == '400') return false;
      throw NoAnswer(e);
    } on Object catch (e) {
      throw NoAnswer(e);
    }
  }

  Future<void> signOut() async {
    try {
      await _client.auth.signOut(scope: SignOutScope.local).timeout(patience);
    } on Object {
      // Signed out on this phone in any case.
    }
  }
}
