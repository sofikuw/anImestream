import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/data/secureStorage.dart';
import 'package:animestream/core/database/anilist/types.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/database/mal/mal.dart';
import 'package:animestream/core/database/mal/types.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:animestream/core/network/network.dart';

class MalLoginException implements Exception {
  final String message;

  const MalLoginException(this.message);

  @override
  String toString() => message;
}

class MALLogin extends DatabaseLogin {
  /// Public MAL API client id. Also used by the metadata fallback, which only
  /// needs the client id header and no user token.
  static const String clientId = "165c40bb79c803049c4badcaa90cfd74";

  static const String redirect = "auth.animestream://callback";
  static const String _tokenUrl = "https://myanimelist.net/v1/oauth2/token";

  final _clientId = clientId;

  @override
  Future<bool> initiateLogin() async {
    final verifier = generateCodeVerifier();
    // MAL only supports the `plain` PKCE method, so the value sent as the
    // challenge is also the verifier. Hashing it here and sending the digest as
    // both would only work by accident on servers that skip validation.
    final challenge = verifier;

    await storeSecureVal(SecureStorageKey.malChallengeVerifier, verifier);

    final state = generateState();

    final loginUrl =
        "https://myanimelist.net/v1/oauth2/authorize?response_type=code&client_id=$_clientId&code_challenge=$challenge&code_challenge_method=plain&redirect_uri=$redirect&state=$state";

    final req = await FlutterWebAuth2.authenticate(
        url: loginUrl, callbackUrlScheme: redirect.split(":")[0]);

    final queries = Uri.parse(req).queryParameters;

    final returnedState = queries['state'];
    final code = queries['code'];
    if (returnedState != state) {
      throw const MalLoginException(
          "THE REQUEST IS POSSIBLY TAMPERED, REJECTING TOKEN...");
    }

    if (code == null) {
      throw const MalLoginException("MAL returned no authorization code.");
    }

    final reqBody = {
      'client_id': _clientId,
      'grant_type': "authorization_code",
      'code': code,
      'code_verifier': verifier,
      'redirect_uri': redirect,
    };

    final res = await post(Uri.parse(_tokenUrl),
        body: reqBody,
        headers: {'Content-Type': 'application/x-www-form-urlencoded'});

    if (res.statusCode != 200) {
      throw MalLoginException(_oauthError(res.body, res.statusCode));
    }

    final MALAuthResponse classed;
    try {
      classed = MALAuthResponse.fromMap(jsonDecode(res.body));
    } catch (_) {
      throw MalLoginException(_oauthError(res.body, res.statusCode));
    }

    await storeSecureVal(SecureStorageKey.malAuthResponse, classed.toJson());
    await storeSecureVal(SecureStorageKey.malToken, classed.accessToken);
    MAL.clearHeaderCache();

    print("[MAL-LOGIN]: Login success, Access token has been saved!");
    return true;
  }

  @override
  Future<void> removeToken() async {
    await storeSecureVal(SecureStorageKey.malToken, null);
    await storeSecureVal(SecureStorageKey.malAuthResponse, null);
    await storeSecureVal(SecureStorageKey.malChallengeVerifier, null);
    MAL.clearHeaderCache();
  }

  String generateState() {
    final length = 16;
    final random = Random.secure();
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final state =
        List.generate(length, (index) => chars[random.nextInt(chars.length)])
            .join();

    return state;
  }

  String generateCodeChallenge(String verifier) {
    final bytes = utf8.encode(verifier);
    final shaDigest = sha256.convert(bytes);
    final challege = base64UrlEncode(Uint8List.fromList(shaDigest.bytes))
        .replaceAll("=", "");

    return challege;
  }

  String generateCodeVerifier() {
    final int byteLength = 81;
    final random = Random.secure();
    final byteList = List.generate(byteLength, (ind) => random.nextInt(256));
    final verifier = base64UrlEncode(byteList).replaceAll("=", "");

    return verifier.substring(0, byteLength); //just in case to match the length
  }

  @override
  Future<void>? refreshToken() async {
    final authResp = await getSecureVal(SecureStorageKey.malAuthResponse);
    if (authResp == null) {
      throw const MalLoginException(
          "MAL has no saved login. Log in to MAL again.");
    }
    final classed = MALAuthResponse.fromMap(jsonDecode(authResp));
    final body = {
      'client_id': _clientId,
      "grant_type": 'refresh_token',
      "refresh_token": classed.refreshToken,
    };
    final res = await post(Uri.parse(_tokenUrl),
        body: body,
        headers: {'Content-Type': 'application/x-www-form-urlencoded'});

    if (res.statusCode != 200) {
      throw MalLoginException(_oauthError(res.body, res.statusCode));
    }

    final classedRes = MALAuthResponse.fromMap(jsonDecode(res.body));

    await storeSecureVal(SecureStorageKey.malAuthResponse, classedRes.toJson());
    await storeSecureVal(SecureStorageKey.malToken, classedRes.accessToken);
    MAL.clearHeaderCache();

    print("[MAL-LOGIN]: Token refreshed, Access token has been saved!");
  }

  Future<UserModal> getUserProfile() async {
    final url = "https://api.myanimelist.net/v2/users/@me?fields=picture";

    final res = await MAL().fetch(url);
    final data = jsonDecode(res);
    //doesnt have banners
    return UserModal(
        avatar: data['picture'],
        banner: null,
        id: data['id'],
        name: data['name']);
  }

  static String _oauthError(String body, int status) {
    try {
      final json = jsonDecode(body);
      if (json is Map) {
        final message = json['message'] ?? json['error_description'] ?? json['error'];
        if (message != null) return 'MAL login failed ($status): $message';
      }
    } catch (_) {}
    final text = body.trim();
    return text.isEmpty
        ? 'MAL login failed ($status).'
        : 'MAL login failed ($status): $text';
  }
}
