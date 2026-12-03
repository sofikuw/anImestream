import 'dart:convert';

import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/data/secureStorage.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/database/anilist/types.dart';
import 'package:animestream/core/database/kitsu/login.dart';
import 'package:animestream/core/database/kitsu/types.dart';
import 'package:animestream/core/database/types.dart';
import 'package:animestream/core/metadata/kitsuMetadata.dart';
import 'package:animestream/core/metadata/metadataTypes.dart';
import 'package:animestream/core/network/network.dart';

class Kitsu extends Database {
  static const String baseUrl = KitsuLogin.baseUrl;

  static Future<String?> token() => getSecureVal(SecureStorageKey.kitsuToken);

  static Future<Map<String, String>> headers({
    bool write = false,
    String? tokenOverride,
  }) async {
    final token = tokenOverride ?? await Kitsu.token();
    return <String, String>{
      'Accept': 'application/vnd.api+json',
      if (write) 'Content-Type': 'application/vnd.api+json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  /// Sends a JSON:API request and refreshes an expired token once.
  static Future<Response> send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    bool write = false,
  }) async {
    final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
    final headers = await Kitsu.headers(write: write);

    Future<Response> once(Map<String, String> headers) {
      switch (method) {
        case 'POST':
          return post(uri, headers: headers, body: body);
        case 'PATCH':
          return patch(uri, headers: headers, body: body);
        case 'DELETE':
          return delete(uri, headers: headers);
        default:
          return get(uri, headers: headers);
      }
    }

    var res = await once(headers);
    if (res.statusCode == 401) {
      await KitsuLogin().refreshToken();
      res = await once(await Kitsu.headers(write: write));
    }
    return res;
  }

  /// Reuses the read-only Kitsu metadata provider so a Kitsu account and the
  /// Kitsu fallback show the same details, genres, relations and studios.
  /// The id stays the positive Kitsu id, which is what list sync needs.
  @override
  Future<DatabaseInfo> getAnimeInfo(int id) async {
    final details = await KitsuAnimeMetadata().details('$id');
    final summary = details.summary;
    return KitsuInfo(
      title: summary.title,
      aired: <String, String>{
        'start': details.startDate ?? '',
        'end': details.endDate ?? '',
      },
      type: details.type ?? summary.format ?? 'ANIME',
      duration: details.duration ?? '??',
      cover: summary.cover,
      episodes: details.episodes ?? summary.totalEpisodes,
      rating: details.rating ?? summary.rating,
      genres: details.genres,
      recommended: _related(details.recommended),
      banner: details.banner ?? summary.banner,
      status: details.status ?? summary.status,
      related: _related(details.related),
      characters: details.characters,
      studios: details.studios,
      synonyms: details.synonyms,
      synopsis: details.synopsis,
      tags: const <String>[],
      alternateDatabases: const <AlternateDatabaseId>[],
      mediaListStatus: null,
      listId: null,
    );
  }

  @override
  Future<List<DatabaseSearchResult>> search(String query) async {
    final summaries = await KitsuAnimeMetadata().search(query);
    return summaries
        .map<DatabaseSearchResult>(
          (summary) => KitsuSearchResult(
            id: int.tryParse(summary.providerId) ?? 0,
            title: summary.title,
            cover: summary.cover,
            totalEpisodes: summary.totalEpisodes,
          ),
        )
        .toList(growable: false);
  }

  static List<DatabaseRelatedRecommendation> _related(
    List<AnimeMetadataSummary> list,
  ) {
    return list.map<DatabaseRelatedRecommendation>((summary) {
      return KitsuRelated(
        id: animeFallbackId(summary.source, summary.providerId) ?? 0,
        title: summary.title,
        cover: summary.cover,
        type: (summary.format ?? 'ANIME').toUpperCase(),
        rating: summary.rating,
        relationType: summary.relationType,
      );
    }).toList(growable: false);
  }

  /// Lifetime anime totals from Kitsu's public stats endpoint. Kitsu reports
  /// time in minutes, so the stats page can use it directly.
  Future<({int entries, int episodes, int minutes})> getUserStats(int userId) async {
    final res = await send('GET', '/users/$userId/stats');
    if (res.statusCode != 200) {
      throw KitsuException(malformed(res.body), res.statusCode);
    }
    final json = jsonDecode(res.body);
    final rows = json is Map ? json['data'] : null;
    if (rows is! List) return (entries: 0, episodes: 0, minutes: 0);
    for (final row in rows.whereType<Map>()) {
      final attrs = row['attributes'];
      if (attrs is! Map || attrs['kind'] != 'anime-amount-consumed') continue;
      final data = attrs['statsData'];
      if (data is! Map) continue;
      return (
        entries: (data['media'] as num?)?.toInt() ?? 0,
        episodes: (data['units'] as num?)?.toInt() ?? 0,
        minutes: (data['time'] as num?)?.toInt() ?? 0,
      );
    }
    return (entries: 0, episodes: 0, minutes: 0);
  }

  /// Kitsu's library-entry status for a [MediaStatus]. The API takes its own
  /// names (`current`, `on_hold`, ...), which are not the AniList ones.
  static String entryStatus(MediaStatus status) {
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

  /// One status of the signed-in user's anime library, most recently updated
  /// first. Kitsu pages at 20 entries by default, so ask for a full page.
  Future<List<UserAnimeListItem>> getUserList(
    MediaStatus status, {
    int limit = 100,
  }) async {
    final userId = await ensureUserId();
    if (userId == null || userId.isEmpty) return const [];

    final res = await send(
      'GET',
      '/library-entries',
      query: <String, String>{
        'filter[userId]': userId,
        'filter[kind]': 'anime',
        'filter[status]': entryStatus(status),
        'include': 'anime',
        'sort': '-updatedAt',
        'page[limit]': '$limit',
      },
    );
    if (res.statusCode != 200) {
      throw KitsuException(malformed(res.body), res.statusCode);
    }

    final json = jsonDecode(res.body);
    final rows = json is Map ? json['data'] : null;
    if (rows is! List) return const [];

    // `include=anime` sends each entry's anime once under `included`, so the
    // published node is looked up by id instead of requesting it per row.
    final included = json is Map ? json['included'] : null;
    final anime = <String, Map<dynamic, dynamic>>{};
    if (included is List) {
      for (final row in included.whereType<Map>()) {
        if (row['type'] == 'anime') {
          anime[row['id']?.toString() ?? ''] = row;
        }
      }
    }

    final items = <UserAnimeListItem>[];
    for (final row in rows.whereType<Map>()) {
      final attrs = row['attributes'] is Map ? row['attributes'] as Map : const {};
      final relationships = row['relationships'];
      final animeRef = relationships is Map && relationships['anime'] is Map
          ? (relationships['anime'] as Map)['data']
          : null;
      final animeId = animeRef is Map ? animeRef['id']?.toString() ?? '' : '';
      final nodeAttrs = anime[animeId]?['attributes'] is Map
          ? anime[animeId]!['attributes'] as Map
          : const {};
      final id = int.tryParse(animeId);
      if (id == null) continue;

      final titles = nodeAttrs['titles'] is Map ? nodeAttrs['titles'] as Map : const {};
      final poster = nodeAttrs['posterImage'] is Map ? nodeAttrs['posterImage'] as Map : const {};
      final ratingTwenty = (attrs['ratingTwenty'] as num?)?.toDouble();

      items.add(UserAnimeListItem(
        id: id,
        title: <String, String?>{
          'english': titles['en']?.toString(),
          'romaji': nodeAttrs['canonicalTitle']?.toString(),
          'native': titles['ja_jp']?.toString(),
        },
        coverImage: (poster['medium'] ?? poster['small'] ?? '').toString(),
        watchProgress: (attrs['progress'] as num?)?.toInt(),
        // Kitsu rates out of 20; the app shows a 10-point scale everywhere.
        rating: ratingTwenty == null ? null : ratingTwenty / 2,
        episodes: (nodeAttrs['episodeCount'] as num?)?.toInt(),
      ));
    }
    return items;
  }

  /// The Kitsu user id used by the library-entry filters. Older logins stored
  /// only the token, so recover the id once from the profile endpoint.
  static Future<String?> ensureUserId() async {
    final stored = await getSecureVal(SecureStorageKey.kitsuUserId);
    if (stored != null && stored.isNotEmpty) return stored;
    try {
      final profile = await KitsuLogin().getUserProfile();
      if (profile.id > 0) {
        final id = profile.id.toString();
        await storeSecureVal(SecureStorageKey.kitsuUserId, id);
        return id;
      }
    } catch (_) {}
    return null;
  }

  /// The signed-in user's library entry for an anime, or null when the user
  /// has not added it. Used by both the progress reader and the mutation.
  static Future<Map<String, dynamic>?> libraryEntry(int animeId) async {
    final userId = await ensureUserId();
    if (userId == null || userId.isEmpty) return null;

    final res = await Kitsu.send(
      'GET',
      '/library-entries',
      query: <String, String>{
        'filter[userId]': userId,
        'filter[animeId]': '$animeId',
        'page[limit]': '1',
      },
    );
    if (res.statusCode != 200) return null;
    final json = jsonDecode(res.body);
    final rows = json is Map ? json['data'] : null;
    if (rows is! List || rows.isEmpty || rows.first is! Map) return null;
    return Map<String, dynamic>.from(rows.first as Map);
  }

  Future<KitsuWatchProgress> getAnimeWatchProgress(int id) async {
    final entry = await libraryEntry(id);
    final entryAttrs = entry?['attributes'] is Map
        ? Map<String, dynamic>.from(entry!['attributes'] as Map)
        : const <String, dynamic>{};

    final res = await send('GET', '/anime/$id');
    var totalEpisodes = entryAttrs['episodes'] is num
        ? (entryAttrs['episodes'] as num).toInt()
        : null;
    if (totalEpisodes == null && res.statusCode == 200) {
      final json = jsonDecode(res.body);
      final data = json is Map ? json['data'] : null;
      if (data is Map && data['attributes'] is Map) {
        final attrs = data['attributes'] as Map;
        totalEpisodes = attrs['episodeCount'] is num
            ? (attrs['episodeCount'] as num).toInt()
            : null;
      }
    }

    return KitsuWatchProgress(
      id: id,
      progress: entryAttrs['progress'] is num
          ? (entryAttrs['progress'] as num).toInt()
          : null,
      totalEpisodes: totalEpisodes,
      status: _entryStatus(entryAttrs['status']),
    );
  }

  Future<List<AlternateDatabaseId>> getAlternateDatabases(int id) async {
    final res = await send('GET', '/anime/$id', query: <String, String>{
      'include': 'mappings',
    });
    if (res.statusCode != 200) return const <AlternateDatabaseId>[];
    final json = jsonDecode(res.body);
    final included = json is Map ? json['included'] : null;
    if (included is! List) return const <AlternateDatabaseId>[];

    final found = <AlternateDatabaseId>[];
    for (final row in included.whereType<Map>()) {
      if (row['type'] != 'mappings') continue;
      final attrs = row['attributes'];
      if (attrs is! Map) continue;
      final externalId = int.tryParse(attrs['externalId']?.toString() ?? '');
      if (externalId == null) continue;
      switch (attrs['externalSite']?.toString()) {
        case 'myanimelist/anime':
          found.add(AlternateDatabaseId(database: Databases.mal, id: externalId));
          break;
        case 'anilist/anime':
          found.add(
            AlternateDatabaseId(database: Databases.anilist, id: externalId),
          );
          break;
      }
    }
    return found;
  }

  /// A library entry status (`current`, `planned`, ...), which is not the
  /// airing status `_status` maps. Normalised to the names `assignItemEnum`
  /// reads back, so a Kitsu entry maps to the same [MediaStatus] as AniList.
  static String? _entryStatus(Object? value) {
    final raw = value?.toString();
    if (raw == null || raw.isEmpty) return null;
    switch (raw) {
      case 'current':
        return 'CURRENT';
      case 'planned':
        return 'PLANNING';
      case 'completed':
        return 'COMPLETED';
      case 'on_hold':
        return 'PAUSED';
      case 'dropped':
        return 'DROPPED';
      default:
        return raw.toUpperCase();
    }
  }

  static String malformed(String body) {
    return body.trim().isEmpty ? 'Kitsu request failed.' : body.trim();
  }
}
