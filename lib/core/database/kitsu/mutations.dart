import 'dart:convert';

import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/database/kitsu/kitsu.dart';
import 'package:animestream/core/database/kitsu/login.dart';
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
    final token = await Kitsu.token();
    if (token == null || token.isEmpty) return null;

    final userId = await Kitsu.ensureUserId();
    if (userId == null || userId.isEmpty) {
      throw KitsuException('Kitsu user id is missing. Login again.', 401);
    }

    final attributes = <String, dynamic>{
      if (progress != null) 'progress': progress,
      if (status != null) 'status': Kitsu.entryStatus(status),
    };

    final existing = await Kitsu.libraryEntry(id);
    Response res;
    if (existing != null) {
      final entryId = existing['id']?.toString() ?? '';
      res = await Kitsu.send(
        'PATCH',
        '/library-entries/$entryId',
        write: true,
        body: jsonEncode(<String, dynamic>{
          'data': <String, dynamic>{
            'id': entryId,
            // Kitsu is a jsonapi-resources server: the request type must match
            // the resource type exactly, which is camelCase `libraryEntries`.
            // A kebab-case type fails the server's type check, so the write is
            // rejected and progress never reaches the list.
            'type': 'libraryEntries',
            'attributes': attributes,
          },
        }),
      );
    } else {
      res = await Kitsu.send(
        'POST',
        '/library-entries',
        write: true,
        body: jsonEncode(<String, dynamic>{
          'data': <String, dynamic>{
            'type': 'libraryEntries',
            'attributes': attributes,
            'relationships': <String, dynamic>{
              'user': <String, dynamic>{
                'data': <String, dynamic>{'type': 'users', 'id': userId},
              },
              'anime': <String, dynamic>{
                'data': <String, dynamic>{'type': 'anime', 'id': '$id'},
              },
            },
          },
        }),
      );
    }

    if (res.statusCode < 200 || res.statusCode > 299) {
      return KitsuMutationResult(
        success: false,
        error: 'Kitsu ${res.statusCode}: ${Kitsu.malformed(res.body)}',
      );
    }
    // A write can succeed with an empty body; it is not a failure.
    dynamic data;
    try {
      data = jsonDecode(res.body);
    } catch (_) {}
    return KitsuMutationResult(success: true, data: data);
  }

  @override
  Future<DatabaseMutationResult?> deleteAnimeEntry({required int id}) async {
    final token = await Kitsu.token();
    if (token == null || token.isEmpty) return null;

    final existing = await Kitsu.libraryEntry(id);
    if (existing == null) {
      throw KitsuException('Anime $id is not in the Kitsu list.', 404);
    }
    final entryId = existing['id']?.toString() ?? '';
    final res = await Kitsu.send('DELETE', '/library-entries/$entryId', write: true);
    if (res.statusCode < 200 || res.statusCode > 299) {
      throw KitsuException(Kitsu.malformed(res.body), res.statusCode);
    }
    return KitsuMutationResult(success: true);
  }
}

/// Kept for the sync handler, which looked the class up under this name.
class KitsuMutations extends KitsuMutation {}
