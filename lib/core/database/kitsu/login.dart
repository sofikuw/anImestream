import 'dart:convert';

import 'package:animestream/core/app/env.dart';
import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/data/secureStorage.dart';
import 'package:animestream/core/database/kitsu/types.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/network/network.dart';

class KitsuLogin extends DatabaseLogin {
  static const _baseUrl = 'https://kitsu.app/api/edge';

  @override
  Future<bool> initiateLogin() async {
    // Kitsu.app uses OAuth2 password grant type
    // No client_id/client_secret required per their API docs
    final username = await getSecureVal(SecureStorageKey.kitsuUsername);
    final password = await getSecureVal(SecureStorageKey.kitsuPassword);

    if (username.isEmpty || password.isEmpty) {
      return false;
    }

    final body = {
      'query': '''
        mutation {
          authenticate(name: "$username", password: "$password") {
            token
          }
        }
      ''',
    };

    final res = await post(
      Uri.parse('https://kitsu.app/api/edge'),
      body: jsonEncode(body),
      headers: {
        'Accept': 'application/vnd.api+json',
        'Content-Type': 'application/vnd.api+json',
      },
    );

    if (res.statusCode != 200) {
      // Clear stale credentials
      await SecureStorage().delete(key: SecureStorageKey.kitsuToken.value);
      await SecureStorage().delete(key: SecureStorageKey.kitsuUsername.value);
      await SecureStorage().delete(key: SecureStorageKey.kitsuPassword.value);
      return false;
    }

    final json = jsonDecode(res.body);
    final data = json['data'];
    final token = data?['authenticate']?['token'];

    if (token.isEmpty) {
      await SecureStorage().delete(key: SecureStorageKey.kitsuToken.value);
      await SecureStorage().delete(key: SecureStorageKey.kitsuUsername.value);
      await SecureStorage().delete(key: SecureStorageKey.kitsuPassword.value);
      return false;
    }

    await storeSecureVal(SecureStorageKey.kitsuToken, token);
    await storeSecureVal(SecureStorageKey.kitsuUsername, username);
    print('[KITSU-LOGIN]: Login success, Access token saved!');
    return true;
  }

  @override
  Future<void> removeToken() async {
    await SecureStorage().delete(key: SecureStorageKey.kitsuToken.value);
    await SecureStorage().delete(key: SecureStorageKey.kitsuUsername.value);
    await SecureStorage().delete(key: SecureStorageKey.kitsuPassword.value);
  }

  Future<void> saveCredentials(String username, String password) async {
    await storeSecureVal(SecureStorageKey.kitsuUsername, username);
    await storeSecureVal(SecureStorageKey.kitsuPassword, password);
  }
}
