import 'dart:convert';

import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/data/secureStorage.dart';
import 'package:animestream/core/database/anilist/types.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/database/mal/login.dart';
import 'package:animestream/core/database/mal/types.dart';
import 'package:animestream/core/database/types.dart';
import 'package:animestream/core/network/network.dart';

class MAL extends Database {
  @override
  Future<DatabaseInfo> getAnimeInfo(int id) {
    throw UnimplementedError();
  }

  @override
  Future<List<DatabaseSearchResult>> search(String query) {
    throw UnimplementedError();
  }

  static Map<String, String>? headers = null;

  static Future<Map<String, String>> getHeader(
      {bool refreshHeaders = false}) async {
    if (headers != null && !refreshHeaders) return headers!;
    final token = await getSecureVal(SecureStorageKey.malToken);
    final map = {
      'Authorization': "Bearer ${token ?? ''}",
    };
    headers = map;
    return map;
  }

  /// Drops the cached Authorization header. Call on logout and after a new
  /// login so the next request cannot reuse the previous account's token.
  static void clearHeaderCache() {
    headers = null;
  }

  /// Reads the signed-in user's own list status for one anime.
  Future<({int? progress, int? totalEpisodes, String? status})>
      getAnimeWatchProgress(int animeId) async {
    final token = await getSecureVal(SecureStorageKey.malToken);
    if (token == null || token.isEmpty) {
      throw MalException('Not logged in to MAL.', 401);
    }
    final body = await fetch(
      'https://api.myanimelist.net/v2/anime/$animeId'
      '?fields=my_list_status,num_episodes',
    );
    final data = jsonDecode(body) as Map<String, dynamic>;
    final list = data['my_list_status'];
    return (
      progress: list is Map
          ? (list['num_episodes_watched'] as num?)?.toInt()
          : null,
      totalEpisodes: (data['num_episodes'] as num?)?.toInt(),
      status: list is Map ? list['status']?.toString() : null,
    );
  }

  /// Lifetime anime totals. `/@me` reads the token's own account, so it cannot
  /// fail because the profile name differs from the list name; the username is
  /// kept as a fallback for a token that MAL refuses there.
  ///
  /// MAL v2 nests the totals under `anime_statistics` with `num_*` keys; the
  /// older `anime_stats` / `total_entries` names belong to the v1 API and are
  /// silently dropped, which showed every total as zero.
  Future<({int entries, int episodes, int minutes})> getUserStats(
      String userName) async {
    Object? firstError;
    for (final who in <String>['@me', Uri.encodeComponent(userName)]) {
      try {
        final body = await fetch(
          'https://api.myanimelist.net/v2/users/$who?fields=anime_statistics',
        );
        final data = jsonDecode(body) as Map<String, dynamic>;
        final anime = data['anime_statistics'];
        if (anime is! Map) {
          throw MalException('MAL sent no anime statistics for $who', 400);
        }
        int count(String key) => (anime[key] as num?)?.toInt() ?? 0;
        final days = ((anime['num_days_watched'] ?? anime['num_days']) as num?)
                ?.toDouble() ??
            0;
        return (
          // `num_items` also counts plan-to-watch, so add the four real
          // statuses instead of subtracting from a total.
          entries: count('num_items_watching') +
              count('num_items_completed') +
              count('num_items_on_hold') +
              count('num_items_dropped'),
          episodes: count('num_episodes'),
          minutes: (days * 1440).round(),
        );
      } on MalException catch (err) {
        firstError ??= err;
        // A private or missing list will fail the same way for both names.
        if (err.statusCode != 400 && err.statusCode != 404) rethrow;
      }
    }
    throw firstError ??
        MalException('MAL did not return stats for $userName', 0);
  }

  /// One status of the signed-in user's anime list.
  ///
  /// `/users/@me` reads the token's own account, so this cannot fall out of
  /// sync with the login; the `fields` list is the smallest set the list rail
  /// and the lists page draw.
  Future<List<UserAnimeListItem>> getUserList(
    MediaStatus status, {
    int limit = 100,
  }) async {
    final res = await fetch(
      'https://api.myanimelist.net/v2/users/@me/animelist'
      '?fields=list_status,alternative_titles,main_picture,num_episodes'
      '&limit=$limit&nsfw=true'
      '&status=${_listStatus(status)}&sort=list_updated_at',
    );
    final json = jsonDecode(res);
    final rows = json is Map ? json['data'] : null;
    if (rows is! List) return const [];

    final items = <UserAnimeListItem>[];
    for (final row in rows.whereType<Map>()) {
      final node = row['node'];
      if (node is! Map) continue;
      final id = (node['id'] as num?)?.toInt();
      if (id == null) continue;
      final alternatives = node['alternative_titles'] is Map
          ? node['alternative_titles'] as Map
          : const {};
      final picture = node['main_picture'] is Map ? node['main_picture'] as Map : const {};
      final list = row['list_status'] is Map ? row['list_status'] as Map : const {};

      items.add(UserAnimeListItem(
        id: id,
        title: <String, String?>{
          'english': alternatives['en']?.toString(),
          'romaji': node['title']?.toString(),
          'native': alternatives['ja']?.toString(),
        },
        coverImage: (picture['medium'] ?? picture['large'] ?? '').toString(),
        watchProgress: (list['num_episodes_watched'] as num?)?.toInt(),
        rating: (list['score'] as num?)?.toDouble(),
        episodes: (node['num_episodes'] as num?)?.toInt(),
      ));
    }
    return items;
  }

  static String _listStatus(MediaStatus status) {
    switch (status) {
      case MediaStatus.COMPLETED:
        return 'completed';
      case MediaStatus.CURRENT:
        return 'watching';
      case MediaStatus.PAUSED:
        return 'on_hold';
      case MediaStatus.DROPPED:
        return 'dropped';
      case MediaStatus.PLANNING:
        return 'plan_to_watch';
    }
  }

  Future<String> fetch(String url,
      {int recallAttempt = 0, bool refreshHeaders = false}) async {
    if (recallAttempt > 2)
      throw MalException("MAL-FETCH: too many retries", 0);

    final headers = await getHeader(refreshHeaders: refreshHeaders);
    final res = await get(Uri.parse(url), headers: headers);

    if (res.statusCode == 401) {
      await MALLogin().refreshToken();
      return await fetch(url,
          recallAttempt: recallAttempt + 1, refreshHeaders: true);
    }

    if (res.statusCode != 200) {
      throw MalException(_message(res), res.statusCode);
    }

    return res.body;
  }

  /// MAL puts the useful part of a failure in `message` / `error`, when it
  /// sends JSON at all. Keep the status code visible either way.
  static String _message(Response res) {
    try {
      final json = jsonDecode(res.body);
      if (json is Map) {
        final message = json['message'] ?? json['error'];
        if (message != null) return 'MAL: $message (${res.statusCode})';
      }
    } catch (_) {}
    final body = res.body.trim();
    if (body.isEmpty) return 'MAL request failed (${res.statusCode})';
    return 'MAL request failed (${res.statusCode}): $body';
  }
}
