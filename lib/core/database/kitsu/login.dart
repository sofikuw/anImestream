import 'dart:convert';

import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/data/secureStorage.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/network/network.dart';

class KitsuLogin extends DatabaseLogin {
  static const _baseUrl = 'https://kitsu.app/api/edge';

  @override
  Future<bool> initiateLogin() async {
    final username = await getSecureVal(SecureStorageKey.kitsuUsername) ?? '';
    final password = await getSecureVal(SecureStorageKey.kitsuPassword) ?? '';

    if (username.isEmpty || password.isEmpty) return false;

    final res = await post(
      Uri.parse('$_baseUrl/oauth/token'),
      body: jsonEncode({
        'grant_type': 'password',
        'username': username,
        'password': password,
      }),
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
      },
    );

    if (res.statusCode != 200) {
      await _clear();
      return false;
    }

    final json = jsonDecode(res.body);
    final token = json['access_token']?.toString() ?? '';
    if (token.isEmpty) {
      await _clear();
      return false;
    }

    await storeSecureVal(SecureStorageKey.kitsuToken, token);
    await storeSecureVal(SecureStorageKey.kitsuUsername, username);
    print('[KITSU-LOGIN]: Login success, Access token saved!');
    return true;
  }

  @override
  Future<void> removeToken() async {
    await _clear();
  }

  @override
  Future<void> refreshToken() async {}

  Future<void> saveCredentials(String username, String password) async {
    await storeSecureVal(SecureStorageKey.kitsuUsername, username);
    await storeSecureVal(SecureStorageKey.kitsuPassword, password);
  }

  Future<void> _clear() async {
    await storeSecureVal(SecureStorageKey.kitsuToken, null);
    await storeSecureVal(SecureStorageKey.kitsuUsername, null);
    await storeSecureVal(SecureStorageKey.kitsuPassword, null);
  }
}
