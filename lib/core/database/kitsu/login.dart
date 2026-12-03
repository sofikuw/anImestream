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

  KitsuException(this.message, this.statusCode);

  bool get isUnauthorized => statusCode == 401;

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
/// is rejected.
class KitsuLogin extends DatabaseLogin {
  static const String baseUrl = 'https://kitsu.app/api/edge';
  static const String _tokenUrl = 'https://kitsu.app/api/oauth/token';

  static const Map<String, String> _jsonHeaders = <String, String>{
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  @override
  Future<bool> initiateLogin() async {
    final username = await getSecureVal(SecureStorageKey.kitsuUsername) ?? '';
    final password = await getSecureVal(SecureStorageKey.kitsuPassword) ?? '';

    if (username.isEmpty || password.isEmpty) {
      throw KitsuException('Kitsu username or password is empty.', 0);
    }

    final res = await post(
      Uri.parse(_tokenUrl),
      body: jsonEncode(<String, String>{
        'grant_type': 'password',
        'username': username,
        'password': password,
        if (AnimeStreamEnvironment.kitsuClientId.isNotEmpty) 'client_id': AnimeStreamEnvironment.kitsuClientId,
        if (AnimeStreamEnvironment.kitsuClientSecret.isNotEmpty)
          'client_secret': AnimeStreamEnvironment.kitsuClientSecret,
      }),
      headers: _jsonHeaders,
    );

    if (res.statusCode != 200) {
      throw KitsuException(_messageFrom(res.body), res.statusCode);
    }

    final json = jsonDecode(res.body);
    final token = json['access_token']?.toString() ?? '';
    if (token.isEmpty) {
      throw KitsuException('Kitsu returned no access token.', res.statusCode);
    }

    await storeSecureVal(SecureStorageKey.kitsuToken, token);
    await storeSecureVal(
      SecureStorageKey.kitsuRefreshToken,
      json['refresh_token']?.toString(),
    );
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
    if (refresh == null || refresh.isEmpty) {
      throw KitsuException('No Kitsu refresh token. Login again.', 401);
    }

    final res = await post(
      Uri.parse(_tokenUrl),
      body: jsonEncode(<String, String>{
        'grant_type': 'refresh_token',
        'refresh_token': refresh,
        if (AnimeStreamEnvironment.kitsuClientId.isNotEmpty) 'client_id': AnimeStreamEnvironment.kitsuClientId,
        if (AnimeStreamEnvironment.kitsuClientSecret.isNotEmpty)
          'client_secret': AnimeStreamEnvironment.kitsuClientSecret,
      }),
      headers: _jsonHeaders,
    );

    if (res.statusCode != 200) {
      await storeSecureVal(SecureStorageKey.kitsuToken, null);
      throw KitsuException(_messageFrom(res.body), res.statusCode);
    }

    final json = jsonDecode(res.body);
    final token = json['access_token']?.toString() ?? '';
    if (token.isEmpty) {
      throw KitsuException('Kitsu returned no access token.', res.statusCode);
    }
    await storeSecureVal(SecureStorageKey.kitsuToken, token);
    final rotated = json['refresh_token']?.toString();
    if (rotated != null && rotated.isNotEmpty) {
      await storeSecureVal(SecureStorageKey.kitsuRefreshToken, rotated);
    }
  }

  Future<void> saveCredentials(String username, String password) async {
    await storeSecureVal(SecureStorageKey.kitsuUsername, username);
    await storeSecureVal(SecureStorageKey.kitsuPassword, password);
  }

  Future<UserModal> getUserProfile() async {
    var token = await getSecureVal(SecureStorageKey.kitsuToken);
    if (token == null || token.isEmpty) {
      throw KitsuException('Not logged in to Kitsu.', 401);
    }

    var res = await get(
      Uri.parse('$baseUrl/users?filter[self]=true'),
      headers: {
        'Accept': 'application/vnd.api+json',
        'Authorization': 'Bearer $token',
      },
    );

    if (res.statusCode == 401) {
      await refreshToken();
      token = await getSecureVal(SecureStorageKey.kitsuToken);
      res = await get(
        Uri.parse('$baseUrl/users?filter[self]=true'),
        headers: {
          'Accept': 'application/vnd.api+json',
          'Authorization': 'Bearer $token',
        },
      );
    }

    if (res.statusCode != 200) {
      throw KitsuException(_messageFrom(res.body), res.statusCode);
    }

    final json = jsonDecode(res.body);
    final rows = json['data'];
    if (rows is! List || rows.isEmpty) {
      throw KitsuException('Kitsu returned no user for this token.', 200);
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
