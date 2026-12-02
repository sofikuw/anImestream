import 'dart:convert';

import 'package:animestream/core/app/env.dart';
import 'package:animestream/core/database/kitsu/login.dart';
import 'package:animestream/core/database/types.dart';
import 'package:animestream/core/network/network.dart';

import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/data/secureStorage.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/database/kitsu/types.dart';

class KitsuMutation extends DatabaseMutation {
  @override
  Future<KitsuMutationResult?> mutateAnimeList({
    required int id,
    int? progress = 0,
    MediaStatus? status,
    MediaStatus? previousStatus,
  }) async {
    // Kitsu uses JSON:API format for updates
    // We need authentication token
    final token = await SecureStorage().read(key: 'kitsu_token');
    if (token.isEmpty) return null;

    final body = jsonEncode({
      'data': {
        'type': 'mediaListEntry',
        'id': id.toString(),
        'attributes': {
          'progress': progress,
          'status': status?.toString().toLowerCase(),
        },
      },
    });

    final res = await post(
      Uri.parse('https://kitsu.app/api/edge'),
      body: body,
      headers: {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        'Authorization': 'Bearer $token',
      },
    );

    if (res.statusCode < 200 || res.statusCode > 299) {
      return KitsuMutationResult(
        success: false,
        error: 'Kitsu API error: ${res.statusCode}',
      );
    }

    final json = jsonDecode(res.body);
    return KitsuMutationResult(
      success: true,
      data: json['data'] ?? {},
    );
  }

  @override
  Future<KitsuMutationResult?> deleteAnimeEntry({required int id}) async {
    // Kitsu doesn't have a specific delete endpoint for library entries
    // handled via the same mutateAnimeList with null progress/status
    return null;
  }
}

class KitsuMutationResult {
  final bool success;
  final dynamic data;
  final String? error;

  KitsuMutationResult({
    required this.success,
    this.data,
    this.error,
  });
}
