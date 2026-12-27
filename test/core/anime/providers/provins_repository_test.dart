import 'dart:convert';

import 'package:animestream/core/anime/providers/providerDetails.dart';
import 'package:animestream/core/anime/providers/provinsRepository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  group('ProvinsRepository', () {
    test('normalizes GitHub, branch, directory, and index URLs', () {
      expect(
        ProvinsRepository.parseRepository(
          'https://github.com/frostnova721/provins',
        ).toString(),
        'https://raw.githubusercontent.com/frostnova721/provins/main/',
      );
      expect(
        ProvinsRepository.parseRepository(
          'https://github.com/frostnova721/provins/blob/dev/index.json',
        ).toString(),
        'https://raw.githubusercontent.com/frostnova721/provins/dev/',
      );
      expect(
        ProvinsRepository.parseRepository(
          'https://repo.example.test/provins',
        ).toString(),
        'https://repo.example.test/provins/',
      );
      expect(
        () => ProvinsRepository.parseRepository(
          'http://repo.example.test/provins/',
        ),
        throwsFormatException,
      );
      expect(
        () => ProvinsRepository.parseRepository('https://127.0.0.1/provins/'),
        throwsFormatException,
      );
    });

    test('validates identifiers and compares release versions', () {
      expect(() => ProvinsRepository.validateIdentifier('anizone'), returnsNormally);
      expect(
        () => ProvinsRepository.validateIdentifier('anizone_inbuilt'),
        throwsFormatException,
      );
      expect(
        () => ProvinsRepository.validateIdentifier('../escape'),
        throwsFormatException,
      );
      expect(ProvinsRepository.isNewerVersion('1.10.0', '1.9.9'), isTrue);
      expect(ProvinsRepository.isNewerVersion('v1.2', '1.1.9'), isTrue);
      expect(ProvinsRepository.isNewerVersion('1.0', '1.0.0'), isFalse);
      expect(ProvinsRepository.isNewerVersion('1.0.1', 'local'), isFalse);
    });

    test('fetches Provins catalog entries and computes available updates', () async {
      final repo = ProvinsRepository(
        repository: Uri.parse('https://repo.example.test/provins/'),
        getOverride: (uri) async {
          if (uri.path.endsWith('/index.json')) {
            return http.Response(
              jsonEncode([
                {
                  'name': 'AniZone',
                  'identifier': 'anizone',
                  'version': '1.0.2',
                  'supportDownloads': true,
                  'minApiVersion': 1,
                },
              ]),
              200,
            );
          }
          if (uri.path.endsWith('/providers/anizone.eira')) {
            return http.Response('spell providerName():: Text { release "AniZone"; }', 200);
          }
          return http.Response('not found', 404);
        },
      );

      final catalog = await repo.fetchCatalog();
      expect(catalog, hasLength(1));
      expect(catalog.single.isProvins, isTrue);
      expect(catalog.single.repositoryUrl, 'https://repo.example.test/provins/');

      final code = await repo.fetchProviderCode('anizone');
      expect(code, contains('providerName'));

      final installed = ProviderDetails(
        name: 'AniZone',
        identifier: 'anizone',
        version: '1.0.1',
        scriptType: 'eira',
        repositoryUrl: 'https://repo.example.test/provins/',
      );
      final updates = repo.availableUpdates([installed], catalog);
      expect(updates.keys, ['anizone']);
    });
  });
}
