import 'dart:convert';

import 'package:animestream/core/anime/providers/providerDetails.dart';
import 'package:animestream/core/anime/providers/providerRepository.dart';
import 'package:animestream/core/network/http_client.dart' as app_http;
import 'package:http/http.dart' as http;

/// Fetches upstream Provins-format (`.eira`) provider catalogs and scripts.
///
/// Unlike Divergent's versioned JavaScript catalog (`index.json` object with
/// `schemaVersion: 1`), a Provins repository serves a JSON array at
/// `index.json` and stores provider scripts at `providers/<identifier>.eira`.
class ProvinsRepository {
  ProvinsRepository({
    Uri? repository,
    Future<http.Response> Function(Uri url)? getOverride,
  })  : baseUri = repository ?? defaultRepository,
        _getOverride = getOverride;

  static final Uri defaultRepository = Uri.parse(
    'https://raw.githubusercontent.com/frostnova721/provins/main/',
  );

  final Uri baseUri;
  final Future<http.Response> Function(Uri url)? _getOverride;

  Future<({int statusCode, String body})> _fetch(Uri uri) async {
    final override = _getOverride;
    if (override != null) {
      final response = await override(uri);
      return (statusCode: response.statusCode, body: response.body);
    }
    final response = await app_http.get(uri).timeout(
          const Duration(seconds: 15),
        );
    return (statusCode: response.statusCode, body: response.body);
  }

  /// Accept a GitHub repository/branch/blob URL, an HTTPS directory, or a
  /// direct `index.json` link.
  static Uri parseRepository(String input) {
    var url = Uri.tryParse(input.trim());
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.port != 443 ||
        url.hasQuery ||
        url.hasFragment ||
        !ProviderRepository.isPublicDnsHost(url.host)) {
      throw const FormatException(
        'Enter a public HTTPS URL without credentials, query or fragment.',
      );
    }
    final segments = url.pathSegments.toList();
    if (segments.isNotEmpty && segments.last.isEmpty) segments.removeLast();
    if (url.host == 'github.com') {
      if (segments.length == 2) {
        segments.add('main');
      } else if (segments.length >= 4 &&
          (segments[2] == 'tree' || segments[2] == 'blob')) {
        segments.removeAt(2);
      } else {
        throw const FormatException(
          'Use a GitHub repository, branch or index.json link.',
        );
      }
      if (segments[1].endsWith('.git')) {
        segments[1] = segments[1].substring(0, segments[1].length - 4);
      }
      url = Uri.https('raw.githubusercontent.com', segments.join('/'));
    }
    if (segments.isNotEmpty && segments.last == 'index.json') {
      return url.resolve('.');
    }
    return url.path.endsWith('/') ? url : url.replace(path: '${url.path}/');
  }

  static void validateIdentifier(String id) {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id) || id.endsWith('_inbuilt')) {
      throw const FormatException(
        'Use letters, numbers, underscores or hyphens in the provider filename. '
        'The _inbuilt suffix is reserved.',
      );
    }
  }

  /// Compare dotted release labels numerically, treating missing trailing
  /// components as zero. Non-numeric labels like `local` are not comparable.
  static bool isNewerVersion(String candidate, String current) {
    final release = RegExp(r'^v?\d+(?:\.\d+)*$');
    if (!release.hasMatch(candidate) || !release.hasMatch(current)) {
      return false;
    }
    final a =
        candidate.replaceFirst('v', '').split('.').map(int.tryParse).toList();
    final b =
        current.replaceFirst('v', '').split('.').map(int.tryParse).toList();
    if (a.contains(null) || b.contains(null)) return false;
    for (var i = 0; i < a.length || i < b.length; i++) {
      final left = i < a.length ? a[i]! : 0;
      final right = i < b.length ? b[i]! : 0;
      if (left != right) return left > right;
    }
    return false;
  }

  Map<String, ProviderDetails> availableUpdates(
    Iterable<ProviderDetails> installed,
    Iterable<ProviderDetails> catalog,
  ) {
    final listings = {for (final item in catalog) item.identifier: item};
    final updates = <String, ProviderDetails>{};
    for (final item in installed) {
      if (!item.isProvins || item.identifier.endsWith('_inbuilt')) continue;
      final next = listings[item.identifier];
      if (next == null) continue;
      if (item.repositoryUrl != null &&
          item.repositoryUrl != baseUri.toString()) {
        continue;
      }
      if (isNewerVersion(next.version, item.version)) {
        updates[item.identifier] = next;
      }
    }
    return updates;
  }

  Uri providerUrl(String identifier) {
    validateIdentifier(identifier);
    return baseUri.resolve('providers/$identifier.eira');
  }

  Future<String> fetchProviderCode(String identifier) async {
    final response = await _fetch(providerUrl(identifier));
    if (response.statusCode != 200) {
      throw Exception(
        'Could not download provider "$identifier" (HTTP ${response.statusCode}).',
      );
    }
    return response.body;
  }

  Future<List<ProviderDetails>> fetchCatalog() async {
    final response = await _fetch(baseUri.resolve('index.json'));
    if (response.statusCode != 200) {
      throw Exception(
        'Provins catalog returned HTTP ${response.statusCode}.',
      );
    }
    final rows = jsonDecode(response.body);
    if (rows is! List) {
      throw const FormatException('Invalid Provins provider catalog.');
    }
    final ids = <String>{};
    return rows.map((row) {
      if (row is! Map) {
        throw const FormatException('Invalid Provins provider entry.');
      }
      final map = Map<String, dynamic>.from(row);
      final item = ProviderDetails.fromMap({
        ...map,
        'code': null,
        'scriptType': 'eira',
        'repositoryUrl': baseUri.toString(),
      });
      validateIdentifier(item.identifier);
      if (!ids.add(item.identifier)) {
        throw FormatException('Duplicate provider ID: ${item.identifier}');
      }
      return item;
    }).toList(growable: false);
  }
}
