// Runs what GitHub runs:  dart run tool/check.dart [part ...]
// Parts: format analyze test guard web apk. No part means the first four.
import 'dart:io';

final _parts = <String, Future<bool> Function()>{
  'format': () => _run('dart', [
    'format',
    '--output=none',
    '--set-exit-if-changed',
    for (final d in ['lib', 'test', 'tool', 'integration_test'])
      if (Directory(d).existsSync()) d,
  ]),
  'analyze': () => _run('flutter', ['analyze']),
  'test': () => _run('flutter', ['test']),
  'guard': _guard,
  'web': () =>
      _run('flutter', ['build', 'web', '--release', '--no-web-resources-cdn']),
  'apk': () => _run('flutter', ['build', 'apk', '--release']),
};

Future<void> main(List<String> wanted) async {
  final unknown = wanted.where((w) => !_parts.containsKey(w));
  if (unknown.isNotEmpty) {
    stderr.writeln('No such part: ${unknown.join(', ')}');
    exit(2);
  }
  final list = wanted.isEmpty ? _parts.keys.take(4) : wanted;
  final failed = <String>[];
  for (final p in list) {
    stdout.writeln('--- $p');
    if (!await _parts[p]!()) failed.add(p);
  }
  stdout.writeln(failed.isEmpty ? 'All good.' : 'Failed: ${failed.join(', ')}');
  exit(failed.isEmpty ? 0 : 1);
}

Future<bool> _run(String cmd, List<String> args) async {
  final p = await Process.start(
    cmd,
    args,
    runInShell: true,
    mode: ProcessStartMode.inheritStdio,
  );
  return await p.exitCode == 0;
}

/// Things that must never be in this repo, and languages it did not agree to.
Future<bool> _guard() async {
  final out = await Process.run('git', [
    'ls-files',
    '-z',
    '--cached',
    '--others',
    '--exclude-standard',
  ]);
  if (out.exitCode != 0) return false;
  final files = (out.stdout as String).split('\x00').where((f) => f.isNotEmpty);
  final secret = RegExp(
    'AKIA[0-9A-Z]{16}|ghp_[A-Za-z0-9]{20,}|sk[-_](live|test|proj)[A-Za-z0-9_-]{10,}'
    r'|sb_secret_\w+|AIza[A-Za-z0-9_-]{20,}'
    r'|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}|BEGIN [A-Z ]*PRIVATE KEY',
  );
  final home = RegExp(
    r'[a-z]:[\\/]+users[\\/]|/home/\w+/',
    caseSensitive: false,
  );
  final forbidden = RegExp(
    r'(^|/)(\.env(?!\.example$).*|.*\.(jks|keystore|pem|key))$',
  );
  final other = RegExp(r'\.(js|mjs|ts|py|java|swift|c|cc|cpp|go|rb|php)$');
  final bad = <String>[];
  for (final f in files) {
    if (forbidden.hasMatch(f)) bad.add('$f: must not be in the repo');
    if (other.hasMatch(f)) bad.add('$f: not Dart or SQL');
    final file = File(f);
    if (!file.existsSync()) continue;
    final bytes = file.readAsBytesSync();
    if (bytes.contains(0)) continue;
    final text = String.fromCharCodes(bytes);
    if (f != 'tool/check.dart' && secret.hasMatch(text)) {
      bad.add('$f: looks like a secret');
    }
    if (f != 'tool/check.dart' && home.hasMatch(text)) {
      bad.add('$f: a path from somebody\'s computer');
    }
  }
  final manifest = File(
    'android/app/src/main/AndroidManifest.xml',
  ).readAsStringSync();
  if (!manifest.contains('android:allowBackup="false"')) {
    bad.add('AndroidManifest.xml: backup must stay off');
  }
  bad.forEach(stderr.writeln);
  return bad.isEmpty;
}
