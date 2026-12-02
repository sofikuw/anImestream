import 'dart:convert';

import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/data/secureStorage.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/database/kitsu/types.dart';
import 'package:animestream/core/database/types.dart';
import 'package:animestream/core/network/network.dart';

class KitsuMutation extends DatabaseMutation {
  @override
  Future<DatabaseMutationResult?> mutateAnimeList({
    required int id,
    MediaStatus? status = MediaStatus.CURRENT,
    int? progress = 0,
    MediaStatus? previousStatus,
  }) async {
    final token = await getSecureVal(SecureStorageKey.kitsuToken);
    if (token == null || token.isEmpty) return null;

    final res = await post(
      Uri.parse('https://kitsu.app/api/edge/library-entries'),
      body: jsonEncode({
        'data': {
          'type': 'library-entries',
          'attributes': {
            'progress': progress,
            'status': status?.name.toLowerCase(),
          },
        },
      }),
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': 'Bearer $token',
      },
    );

    if (res.statusCode < 200 || res.statusCode > 299) {
      return KitsuMutationResult(success: false, error: 'Kitsu API error: ${res.statusCode}');
    }

    final json = jsonDecode(res.body);
    return KitsuMutationResult(success: true, data: json['data'] ?? {});
  }

  @override
  Future<DatabaseMutationResult?> deleteAnimeEntry({required int id}) async {
    return null;
  }
}

// Alias for syncHandler which imports KitsuMutations
class KitsuMutations extends KitsuMutation {}
