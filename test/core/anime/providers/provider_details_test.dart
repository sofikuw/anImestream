import 'package:animestream/core/anime/providers/providerDetails.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ProviderDetails', () {
    test('reads older saved records without an allowedHosts field', () {
      final details = ProviderDetails.fromMap(<String, dynamic>{
        'name': 'Legacy',
        'identifier': 'legacy',
        'version': '1',
        'code': 'module.exports = {};',
      });

      expect(details.allowedHosts, isEmpty);
      expect(details.scriptType, 'dart');
      expect(details.enabled, isTrue);
    });

    test('round trips exact allowed hosts and keeps list equality', () {
      final details = ProviderDetails(
        name: 'Example',
        identifier: 'example',
        version: '1',
        code: 'module.exports = {};',
        allowedHosts: const <String>['api.example.test'],
      );

      final restored = ProviderDetails.fromJson(details.toJson());

      expect(restored, details);
      expect(restored.allowedHosts, const <String>['api.example.test']);
      expect(restored.hashCode, details.hashCode);
    });

    test('round trips repository, digest, and disabled state', () {
      final details = ProviderDetails(
        name: 'Example',
        identifier: 'example',
        version: '1.0.0',
        code: 'module.exports = {};',
        scriptType: 'javascript',
        enabled: false,
        repositoryUrl: 'https://repo.example.test/index.json',
        sourceSha256: List<String>.filled(64, 'a').join(),
      );

      final restored = ProviderDetails.fromJson(details.toJson());

      expect(restored, details);
      expect(restored.enabled, isFalse);
      expect(restored.repositoryUrl, details.repositoryUrl);
      expect(restored.sourceSha256, details.sourceSha256);
    });

    test('round trips the catalog NSFW flag', () {
      final details = ProviderDetails(
        name: 'Adult',
        identifier: 'adult',
        version: '1.0.0',
        code: 'module.exports = {};',
        nsfw: true,
      );

      final restored = ProviderDetails.fromMap(details.toMap());

      expect(restored.nsfw, isTrue);
      expect(restored, details);
    });

    test('treats records saved before the NSFW flag as safe', () {
      final details = ProviderDetails.fromMap(<String, dynamic>{
        'name': 'Legacy',
        'identifier': 'legacy',
        'version': '1',
      });

      expect(details.nsfw, isFalse);
      expect(details.minApiVersion, 1);
      expect(details.changelog, isNull);
    });

    test('round trips Provins metadata and checks API compatibility', () {
      final details = ProviderDetails(
        name: 'AniZone',
        identifier: 'anizone',
        version: '1.0.1',
        scriptType: 'eira',
        minApiVersion: 1,
        changelog: 'Initial release',
      );

      final restored = ProviderDetails.fromJson(details.toJson());
      expect(restored, details);
      expect(restored.isProvins, isTrue);
      expect(restored.isJavaScript, isFalse);
      expect(restored.compatibilityIssue, isNull);

      final newer = details.copyWith(minApiVersion: 99);
      expect(newer.compatibilityIssue, contains('Provins API 99'));

      final invalid = details.copyWith(minApiVersion: 0);
      expect(invalid.compatibilityIssue, isNotNull);
    });
  });
}
