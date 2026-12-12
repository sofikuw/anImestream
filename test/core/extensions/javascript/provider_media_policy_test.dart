import 'package:animestream/core/extensions/javascript/provider_media_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ProviderMediaPolicy.requireRemoteUrl', () {
    test('accepts public http(s) URLs untouched', () {
      const urls = <String>[
        'https://cdn.example.org/page/1.jpg?token=a+b',
        'http://media.example.org/episode.m3u8',
        'https://api.example.org:8443/search',
      ];
      for (final url in urls) {
        expect(
          ProviderMediaPolicy.requireRemoteUrl(url, 'page url'),
          url,
        );
      }
    });

    test('rejects non-http schemes and local or literal hosts', () {
      const urls = <String>[
        'file:///data/user/0/animestream/files/secret',
        'data:image/png;base64,AAAA',
        'javascript:alert(1)',
        'http://127.0.0.1/page',
        'http://localhost/page',
        'http://service.local/page',
        'http://nas.internal/page',
        'http://[::1]/page',
        'https://user:pass@cdn.example.org/page',
      ];
      for (final url in urls) {
        expect(
          () => ProviderMediaPolicy.requireRemoteUrl(url, 'page url'),
          throwsA(isA<FormatException>()),
          reason: url,
        );
      }
    });

    test('rejects non-strings, blanks, and control characters', () {
      for (final value in <Object?>[null, 42, '', ' https://cdn.example.org/p', 'https://cdn.example.org/a\nb']) {
        expect(
          () => ProviderMediaPolicy.requireRemoteUrl(value, 'page url'),
          throwsA(isA<FormatException>()),
        );
      }
    });
  });

  group('ProviderMediaPolicy.sanitizeHeaders', () {
    test('keeps ordinary request headers', () {
      expect(
        ProviderMediaPolicy.sanitizeHeaders(
          const <String, String>{
            'Referer': 'https://cdn.example.org/',
            'Cookie': 'gate=abc',
          },
          'page headers',
        ),
        const <String, String>{
          'Referer': 'https://cdn.example.org/',
          'Cookie': 'gate=abc',
        },
      );
    });

    test('rejects CR/LF and framing headers', () {
      final blocked = <Map<String, String>>[
        <String, String>{'X-Test': 'a\r\nHost: evil'},
        <String, String>{'Host': 'evil.example.org'},
        <String, String>{'Content-Length': '1'},
        <String, String>{'Connection': 'close'},
        <String, String>{'A B': 'value'},
      ];
      for (final headers in blocked) {
        expect(
          () => ProviderMediaPolicy.sanitizeHeaders(headers, 'page headers'),
          throwsA(isA<FormatException>()),
          reason: headers.toString(),
        );
      }
    });

    test('returns null for absent or empty headers', () {
      expect(ProviderMediaPolicy.sanitizeHeaders(null, 'page headers'), isNull);
      expect(
        ProviderMediaPolicy.sanitizeHeaders(
          const <String, String>{},
          'page headers',
        ),
        isNull,
      );
    });

    test('rejects too many entries', () {
      final headers = <String, String>{
        for (var index = 0; index <= ProviderMediaPolicy.maxHeaderCount; index++)
          'x-$index': 'v',
      };
      expect(
        () => ProviderMediaPolicy.sanitizeHeaders(headers, 'page headers'),
        throwsA(isA<FormatException>()),
      );
    });
  });
}
