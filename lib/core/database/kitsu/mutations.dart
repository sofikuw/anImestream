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
      if (status != null) 'status': _status(status),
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
            'type': 'library-entries',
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
            'type': 'library-entries',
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
    return KitsuMutationResult(success: true, data: jsonDecode(res.body));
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

  static String _status(MediaStatus status) {
    switch (status) {
      case MediaStatus.COMPLETED:
        return 'completed';
      case MediaStatus.CURRENT:
        return 'current';
      case MediaStatus.PAUSED:
        return 'on_hold';
      case MediaStatus.DROPPED:
        return 'dropped';
      case MediaStatus.PLANNING:
        return 'planned';
    }
  }
}

/// Kept for the sync handler, which looked the class up under this name.
class KitsuMutations extends KitsuMutation {}
