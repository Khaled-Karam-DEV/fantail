import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The rules the host sends with every page of the web demo.
void main() {
  final json = jsonDecode(File('web/vercel.json').readAsStringSync()) as Map;
  final all = (json['headers'] as List).cast<Map<String, Object?>>().single;
  final headers = {
    for (final h in (all['headers']! as List).cast<Map<String, Object?>>())
      (h['key']! as String).toLowerCase(): h['value']! as String,
  };
  final csp = {
    for (final rule in headers['content-security-policy']!.split(';'))
      rule.trim().split(' ').first: rule.trim().split(' ').skip(1).toList(),
  };

  test('every address gets them', () {
    expect(all['source'], '/(.*)');
  });

  test('the page talks to its own server only', () {
    expect(csp['default-src'], ["'none'"]);
    expect(csp['connect-src'], ["'self'"]);
    expect(csp['script-src'], ["'self'", "'wasm-unsafe-eval'"]);
    for (final from in csp.values.expand((v) => v)) {
      expect(from, anyOf(startsWith("'"), 'data:', 'blob:'));
    }
  });

  test('nobody can put the page into theirs', () {
    expect(csp['frame-ancestors'], ["'none'"]);
    expect(csp['base-uri'], ["'self'"]);
    expect(csp['form-action'], ["'none'"]);
  });

  test('no camera, no guessing of types, no address told to others', () {
    expect(headers['permissions-policy'], contains('camera=()'));
    expect(headers['permissions-policy'], contains('microphone=()'));
    expect(headers['x-content-type-options'], 'nosniff');
    expect(headers['referrer-policy'], 'no-referrer');
  });
}
