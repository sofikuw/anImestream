import 'dart:convert';

import 'package:animestream/core/app/env.dart' show AnimeStreamEnvironment;
import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/data/secureStorage.dart';
import 'package:animestream/core/database/anilist/types.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/network/network.dart';

class KitsuException implements Exception {
  final String message;
  final int statusCode;

  /// The OAuth error code from the server, e.g. `invalid_grant`.
  final String? code;

  KitsuException(this.message, this.statusCode, [this.code]);

  bool get isUnauthorized => statusCode == 401;

  /// The server understood the request and refused the email/slug + password.
  bool get isInvalidGrant => code == 'invalid_grant';

  @override
  String toString() {
    return 'KitsuException: (Message: $message, StatusCode: $statusCode)';
  }
}

/// Kitsu login using the OAuth2 password grant.
///
/// Kitsu documents two different bases: resource calls live under
/// `/api/edge` (JSON:API), while the OAuth endpoints live under `/api/oauth`.
/// OAuth also uses a plain JSON body — sending the JSON:API content type there
/// is rejected. `kitsu.io` answers; `kitsu.app` is behind a Cloudflare check
/// that rejects non-browser clients.
class KitsuLogin extends DatabaseLogin {
  static const String baseUrl = 'https://kitsu.io/api/edge';
  static const String _tokenUrl = 'https://kitsu.io/api/oauth/token';

  static const Map<String, String> _jsonHeaders = <String, String>{
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  @override
  Future<bool> initiateLogin() async {
    final username = (await getSecureVal(SecureStorageKey.kitsuUsername) ?? '').trim();
    final password = await getSecureVal(SecureStorageKey.kitsuPassword) ?? '';

    if (username.isEmpty || password.isEmpty) {
      throw KitsuException('Kitsu username or password is empty.', 0);
    }

    final json = await _login(username, password);
    await _storeTokens(json);

    // The library-entry endpoints are filtered by user id. Fetch it once here
    // so progress reads and writes do not have to guess it.
    try {
      final profile = await getUserProfile();
      if (profile.id > 0) {
        await storeSecureVal(
          SecureStorageKey.kitsuUserId,
          profile.id.toString(),
        );
      }
    } catch (_) {}
    print('[KITSU-LOGIN]: Login success, Access token has been saved!');
    return true;
  }

  @override
  Future<void> removeToken() async {
    await storeSecureVal(SecureStorageKey.kitsuToken, null);
    await storeSecureVal(SecureStorageKey.kitsuRefreshToken, null);
    await storeSecureVal(SecureStorageKey.kitsuUserId, null);
    await storeSecureVal(SecureStorageKey.kitsuUsername, null);
    await storeSecureVal(SecureStorageKey.kitsuPassword, null);
  }

  @override
  Future<void> refreshToken() async {
    final refresh = await getSecureVal(SecureStorageKey.kitsuRefreshToken);
    if (refresh != null && refresh.isNotEmpty) {
      final res = await post(
        Uri.parse(_tokenUrl),
        body: jsonEncode(<String, String>{
          'grant_type': 'refresh_token',
          'refresh_token': refresh,
          if (AnimeStreamEnvironment.kitsuClientId.isNotEmpty)
            'client_id': AnimeStreamEnvironment.kitsuClientId,
          if (AnimeStreamEnvironment.kitsuClientSecret.isNotEmpty)
            'client_secret': AnimeStreamEnvironment.kitsuClientSecret,
        }),
        headers: _jsonHeaders,
      );
      if (res.statusCode == 200) {
        await _storeTokens(jsonDecode(res.body));
        return;
      }
      print('[KITSU-LOGIN]: refresh failed (${res.statusCode}), trying password');
    }

    // A refresh can be refused when the app has no OAuth client registered.
    // The saved credentials still work, so spend them instead of logging out.
    final username = (await getSecureVal(SecureStorageKey.kitsuUsername) ?? '').trim();
    final password = await getSecureVal(SecureStorageKey.kitsuPassword) ?? '';
    if (username.isEmpty || password.isEmpty) {
      throw KitsuException('Kitsu session expired. Login again.', 401);
    }
    await _storeTokens(await _login(username, password));
  }

  /// Logs in by email or profile slug.
  ///
  /// Kitsu only accepts the email or the *slug* (`kitsu.io/users/<slug>`), but
  /// the dialog asks for a username and people type their display name, which
  /// Kitsu cannot look up. When the first attempt is refused, resolve the typed
  /// name to slugs with the public user search and retry with those.
  Future<Map<String, dynamic>> _login(String identifier, String password) async {
    try {
      return await _passwordGrant(identifier, password);
    } on KitsuException catch (err) {
      if (!err.isInvalidGrant) rethrow;
    }

    // An email never doubles as a slug, so there is nothing to resolve.
    if (identifier.contains('@')) {
      throw KitsuException(_rejectedMessage(identifier), 400, 'invalid_grant');
    }

    final candidates = await _aliasCandidates(identifier);
    for (final candidate in candidates) {
      try {
        final json = await _passwordGrant(candidate, password);
        // Keep the slug that worked so a later refresh can reuse it.
        await storeSecureVal(SecureStorageKey.kitsuUsername, candidate);
        return json;
      } on KitsuException catch (err) {
        if (!err.isInvalidGrant) rethrow;
      }
    }

    throw KitsuException(
      _rejectedMessage(identifier, candidates.isEmpty ? null : candidates.first),
      400,
      'invalid_grant',
    );
  }

  /// Slugs worth retrying for [identifier]: the slug the public search finds
  /// for that exact input, then the slugs of users whose display name matches
  /// it exactly.
  Future<List<String>> _aliasCandidates(String identifier) async {
    final wanted = identifier.toLowerCase();
    final candidates = <String>[];

    for (final filter in const ['slug', 'name']) {
      for (final row in await _searchUsers(filter, identifier)) {
        final attrs = row['attributes'];
        if (attrs is! Map) continue;
        // Both filters also match prefixes, so keep only exact values.
        if ((attrs[filter]?.toString() ?? '').toLowerCase() != wanted) continue;
        final slug = attrs['slug']?.toString().trim() ?? '';
        if (slug.isEmpty || slug == identifier || candidates.contains(slug)) {
          continue;
        }
        candidates.add(slug);
      }
      if (candidates.length >= 3) break;
    }
    return candidates.take(3).toList();
  }

  Future<List<Map<String, dynamic>>> _searchUsers(String filter, String value) async {
    try {
      final res = await get(
        Uri.parse('$baseUrl/users').replace(queryParameters: <String, String>{
          'filter[$filter]': value,
          'page[limit]': '10',
        }),
        headers: const <String, String>{'Accept': 'application/vnd.api+json'},
      );
      if (res.statusCode != 200) return const [];
      final json = jsonDecode(res.body);
      final rows = json is Map ? json['data'] : null;
      if (rows is! List) return const [];
      return rows
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static String _rejectedMessage(String identifier, [String? slug]) {
    final found = slug == null
        ? ''
        : ' Kitsu has the profile "$slug" for that name, so the password is '
            'what it rejected.';
    return 'Kitsu rejected the login for "$identifier".$found Use the email '
        'address on the account or its profile slug (the last part of '
        'kitsu.io/users/...). Accounts created with Google or Facebook need a '
        'Kitsu password set on the website before they can log in here.';
  }

  Future<void> saveCredentials(String username, String password) async {
    await storeSecureVal(SecureStorageKey.kitsuUsername, username.trim());
    await storeSecureVal(SecureStorageKey.kitsuPassword, password);
  }

  Future<Map<String, dynamic>> _passwordGrant(
    String username,
    String password,
  ) async {
    final res = await post(
      Uri.parse(_tokenUrl),
      body: jsonEncode(<String, String>{
        'grant_type': 'password',
        'username': username,
        'password': password,
        if (AnimeStreamEnvironment.kitsuClientId.isNotEmpty)
          'client_id': AnimeStreamEnvironment.kitsuClientId,
        if (AnimeStreamEnvironment.kitsuClientSecret.isNotEmpty)
          'client_secret': AnimeStreamEnvironment.kitsuClientSecret,
      }),
      headers: _jsonHeaders,
    );

    if (res.statusCode != 200) {
      throw KitsuException(_messageFrom(res.body), res.statusCode, _errorCode(res.body));
    }
    final json = jsonDecode(res.body);
    if (json is! Map || (json['access_token']?.toString() ?? '').isEmpty) {
      throw KitsuException('Kitsu returned no access token.', res.statusCode);
    }
    return Map<String, dynamic>.from(json);
  }

  Future<void> _storeTokens(dynamic json) async {
    if (json is! Map) {
      throw KitsuException('Kitsu returned an unexpected token payload.', 200);
    }
    await storeSecureVal(
      SecureStorageKey.kitsuToken,
      json['access_token']?.toString(),
    );
    final refresh = json['refresh_token']?.toString();
    if (refresh != null && refresh.isNotEmpty) {
      await storeSecureVal(SecureStorageKey.kitsuRefreshToken, refresh);
    }
  }

  Future<UserModal> getUserProfile() async {
    var token = await getSecureVal(SecureStorageKey.kitsuToken);
    if (token == null || token.isEmpty) {
      throw KitsuException('Not logged in to Kitsu.', 401);
    }

    var res = await _profileRequest(token);
    // An invalid token is not a 401 here: /users?filter[self] answers 200 with
    // an empty list. Refresh once, then report the failure.
    if (res.statusCode == 401 || _isEmptyProfile(res)) {
      await refreshToken();
      token = await getSecureVal(SecureStorageKey.kitsuToken);
      if (token == null || token.isEmpty) {
        throw KitsuException('Kitsu session expired. Login again.', 401);
      }
      res = await _profileRequest(token);
    }

    if (res.statusCode != 200) {
      throw KitsuException(_messageFrom(res.body), res.statusCode);
    }

    final json = jsonDecode(res.body);
    final rows = json is Map ? json['data'] : null;
    if (rows is! List || rows.isEmpty) {
      throw KitsuException('Kitsu did not recognise this session.', 401);
    }
    final row = Map<String, dynamic>.from(rows.first as Map);
    final attrs = row['attributes'] is Map
        ? Map<String, dynamic>.from(row['attributes'] as Map)
        : <String, dynamic>{};
    final avatar = attrs['avatar'];
    final cover = attrs['coverImage'];

    return UserModal(
      id: int.tryParse(row['id']?.toString() ?? '') ?? -1,
      name: attrs['name']?.toString() ??
          attrs['slug']?.toString() ??
          'Kitsu user',
      avatar: avatar is Map
          ? (avatar['medium'] ?? avatar['small'] ?? avatar['large'])?.toString()
          : null,
      banner: cover is Map
          ? (cover['large'] ?? cover['original'])?.toString()
          : null,
    );
  }

  Future<Response> _profileRequest(String token) {
    return get(
      Uri.parse('$baseUrl/users?filter[self]=true'),
      headers: <String, String>{
        'Accept': 'application/vnd.api+json',
        'Authorization': 'Bearer $token',
      },
    );
  }

  static bool _isEmptyProfile(Response res) {
    if (res.statusCode != 200) return false;
    try {
      final json = jsonDecode(res.body);
      final rows = json is Map ? json['data'] : null;
      return rows is List && rows.isEmpty;
    } catch (_) {
      return false;
    }
  }

  /// The OAuth error code, e.g. `invalid_grant`, when the server sends one.
  static String? _errorCode(String body) {
    try {
      final json = jsonDecode(body);
      if (json is Map && json['error'] is String) {
        return json['error'] as String;
      }
    } catch (_) {}
    return null;
  }

  /// Kitsu answers OAuth failures with `{"error":"invalid_grant"}` or with a
  /// JSON:API error array. Surface the server's own wording.
  static String _messageFrom(String body) {
    try {
      final json = jsonDecode(body);
      if (json is Map) {
        if (json['error_description'] != null) {
          return json['error_description'].toString();
        }
        if (json['error'] != null) {
          final error = json['error'];
          if (error is List && error.isNotEmpty && error.first is Map) {
            final first = error.first as Map;
            return (first['detail'] ?? first['title'] ?? 'Kitsu error')
                .toString();
          }
          return error.toString();
        }
        final errors = json['errors'];
        if (errors is List && errors.isNotEmpty && errors.first is Map) {
          final first = errors.first as Map;
          return (first['detail'] ?? first['title'] ?? 'Kitsu error')
              .toString();
        }
      }
    } catch (_) {}
    return body.trim().isEmpty ? 'Kitsu request failed.' : body.trim();
  }
}
