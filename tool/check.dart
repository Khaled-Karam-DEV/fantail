// Runs what GitHub runs:  dart run tool/check.dart [part ...]
// Parts: format analyze test guard database web browser apk. No part means the
// first four. `database` needs Docker, `browser` needs Chrome and chromedriver.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

final _parts = <String, Future<bool> Function()>{
  'format': () => _run('dart', [
    'format',
    '--output=none',
    '--set-exit-if-changed',
    for (final d in [
      'film',
      'lib',
      'test',
      'tool',
      'integration_test',
      'test_driver',
    ])
      if (Directory(d).existsSync()) d,
  ]),
  'analyze': () => _run('flutter', ['analyze']),
  'test': () => _run('flutter', ['test', '--exclude-tags', 'database']),
  'guard': _guard,
  'database': _database,
  'browser': _browser,
  'web': () =>
      _run('flutter', ['build', 'web', '--release', '--no-web-resources-cdn']),
  'apk': () async =>
      await _run('flutter', [
        'build',
        'apk',
        '--release',
        // One kind of processor is enough to know that it builds.
        if (Platform.environment['CI'] == 'true') ...[
          '--target-platform',
          'android-arm64',
        ],
      ]) &&
      _permissions() &&
      _reminderIcon(),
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

Future<bool> _run(
  String cmd,
  List<String> args, [
  Map<String, String>? env,
]) async {
  final p = await Process.start(
    cmd,
    args,
    runInShell: true,
    environment: env,
    mode: ProcessStartMode.inheritStdio,
  );
  return await p.exitCode == 0;
}

/// The same cases against a real Postgres, in a container that only lives for
/// this. With FANTAIL_DB_PORT set it uses the one that is there.
Future<bool> _database() async {
  if (Platform.environment['FANTAIL_DB_PORT'] != null) return _cases();
  const name = 'fantail_check_db';
  final started = await Process.run('docker', [
    ...['run', '--rm', '-d', '--name', name, '-p', '127.0.0.1:47633:5432'],
    ...[
      '-e',
      'POSTGRES_PASSWORD=postgres',
      'postgres:17-alpine@sha256:'
          '84962f84a57fd2e6333de040999ad81cb6497e10bbf428579955fec06c5db325',
    ],
  ]);
  if (started.exitCode != 0) {
    stderr.writeln('Docker did not start a database: ${started.stderr}');
    return false;
  }
  try {
    // It starts twice: only the second one listens to the network.
    for (var i = 0; i < 60; i++) {
      final up = await Process.run('docker', [
        ...['exec', name, 'pg_isready', '-h', '127.0.0.1', '-U', 'postgres'],
      ]);
      if (up.exitCode == 0) break;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return await _cases({'FANTAIL_DB_PORT': '47633'});
  } finally {
    await Process.run('docker', ['stop', '-t', '1', name]);
  }
}

Future<bool> _cases([Map<String, String>? env]) => _run('flutter', [
  'test',
  '--tags',
  'database',
  '--exclude-tags',
  'supabase',
  'test/database',
], env);

/// The main path in a real, invisible Chrome.
Future<bool> _browser() async {
  final folder = Platform.environment['CHROMEWEBDRIVER'];
  final driver = await Process.start(
    folder == null ? 'chromedriver' : '$folder/chromedriver',
    ['--port=4444'],
  );
  try {
    return await _run('flutter', [
      'drive',
      '--driver=test_driver/integration_test.dart',
      '--target=integration_test/main_path_test.dart',
      ...['-d', 'web-server', '--browser-name=chrome', '--headless'],
      ...['--browser-dimension=400,850@1', '--profile'],
    ]);
  } finally {
    driver.kill();
  }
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
    'AKIA[0-9A-Z]{16}|gh[a-z]_[A-Za-z0-9]{20,}|github_pat_\\w{20,}'
    '|sk[-_](live|test|proj|ant)[A-Za-z0-9_-]{10,}'
    r'|sb_secret_\w+|sbp_\w{20,}|AIza[A-Za-z0-9_-]{20,}'
    r'|postgres(ql)?://[^\s:/]+:[^\s@]+@(?!127\.0\.0\.1)'
    r'|eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}|BEGIN [A-Z ]*PRIVATE KEY',
  );
  final home = RegExp(
    r'[a-z]:[\\/]+users[\\/]|/home/\w+/',
    caseSensitive: false,
  );
  final forbidden = RegExp(
    r'(^|/)(\.env(?!\.example$).*|.*\.(jks|keystore|pem|key|p12|pfx))$',
  );
  final other = RegExp(
    r'\.(js|mjs|ts|py|java|swift|c|cc|cpp|go|rb|php|sh|ps1|bat)$',
  );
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
  // Names and pain never go to a backup or to a new phone.
  const main = 'android/app/src/main';
  final manifest = File('$main/AndroidManifest.xml').readAsStringSync();
  final rules = File('$main/res/xml/no_backup.xml').readAsStringSync();
  for (final line in [
    'android:allowBackup="false"',
    'android:fullBackupContent="false"',
    'android:dataExtractionRules="@xml/no_backup"',
  ]) {
    if (!manifest.contains(line)) bad.add('AndroidManifest.xml: $line is gone');
  }
  for (final word in ['usesCleartextTraffic', 'debuggable']) {
    if (manifest.contains(word)) bad.add('AndroidManifest.xml: has $word');
  }
  for (final block in ['cloud-backup', 'device-transfer']) {
    final inside = RegExp(
      '<$block>(.*?)</$block>',
      dotAll: true,
    ).firstMatch(rules)?.group(1);
    for (final d in ['root', 'file', 'database', 'sharedpref', 'external']) {
      if (inside == null ||
          !inside.contains('<exclude domain="$d" path="."/>')) {
        bad.add('no_backup.xml: $block lets $d out');
      }
    }
  }
  bad.forEach(stderr.writeln);
  return bad.isEmpty;
}

/// Packages add permissions of their own. The built app asks for these only.
bool _permissions() {
  const wanted = {
    'INTERNET',
    'ACCESS_NETWORK_STATE',
    'CAMERA',
    'POST_NOTIFICATIONS',
    'RECEIVE_BOOT_COMPLETED',
    'VIBRATE',
    'WAKE_LOCK',
    'DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION',
  };
  final built = File(
    'build/app/intermediates/merged_manifests/release'
    '/processReleaseManifest/AndroidManifest.xml',
  ).readAsStringSync();
  final asked = RegExp(
    r'<uses-permission[^>]*android:name="([^"]+)"',
  ).allMatches(built).map((m) => m.group(1)!.split('.').last).toSet();
  final extra = asked.difference(wanted);
  if (asked.isEmpty) stderr.writeln('No permissions found: wrong file?');
  if (extra.isNotEmpty) stderr.writeln('Not agreed: ${extra.join(', ')}');
  return asked.isNotEmpty && extra.isEmpty;
}

/// Only Dart names this picture, so the release build once threw it away, and
/// no reminder rang. The table of resources lies in the APK as it is.
bool _reminderIcon() {
  final apk = File(
    'build/app/outputs/flutter-apk/app-release.apk',
  ).readAsBytesSync();
  final text = latin1.decode(apk);
  final name = text.indexOf('resources.arsc');
  final size = ByteData.sublistView(
    apk,
    name - 12,
    name - 8,
  ).getUint32(0, Endian.little);
  final found = text.substring(name, name + size).contains('ic_reminder');
  if (!found) stderr.writeln('The reminder has no icon in the release build');
  return found;
}
