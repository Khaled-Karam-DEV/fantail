import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

/// The page around the web demo: a shared link and the wait for the app.
void main() {
  final page = File('web/index.html').readAsStringSync();
  String? meta(String name) => RegExp(
    '<meta (?:property|name)="$name" content="([^"]+)"',
  ).firstMatch(page)?.group(1);

  test('a shared link brings a title, a line and a picture', () {
    expect(meta('og:title'), contains('Fantail'));
    expect(meta('og:description'), contains('demo'));
    expect(meta('og:url'), 'https://fantail-physio.vercel.app/');
    expect(meta('twitter:card'), 'summary_large_image');
    final picture = meta('og:image')!;
    expect(picture, startsWith(meta('og:url')!));
    final file = File('web/${picture.substring(meta('og:url')!.length)}');
    final size = ByteData.sublistView(file.readAsBytesSync(), 16, 24);
    expect('${size.getUint32(0)}', meta('og:image:width'));
    expect('${size.getUint32(4)}', meta('og:image:height'));
  });

  test('the wait has words, and works without JavaScript', () {
    expect(page, contains('<div id="wait" role="status">'));
    expect(page, contains('<noscript>'));
  });

  test('no script inside the page, the host blocks those', () {
    for (final tag in RegExp('<script[^>]*>').allMatches(page)) {
      expect(tag.group(0), contains('src='));
    }
    expect(page, isNot(contains(RegExp(r'\son\w+='))));
  });
}
