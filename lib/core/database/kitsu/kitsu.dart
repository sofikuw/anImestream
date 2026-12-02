import 'dart:convert';

import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/data/secureStorage.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/database/kitsu/types.dart';
import 'package:animestream/core/database/types.dart';
import 'package:animestream/core/network/network.dart';

class Kitsu extends Database {
  static const String _baseUrl = 'https://kitsu.app/api/edge';

  Future<String?> _token() => getSecureVal(SecureStorageKey.kitsuToken);

  Map<String, String> _headers(String? token) => {
        'Content-Type': 'application/vnd.api+json',
        'Accept': 'application/vnd.api+json',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      };

  @override
  Future<DatabaseInfo> getAnimeInfo(int id) async {
    final token = await _token();
    final res = await get(Uri.parse('$_baseUrl/anime/$id'), headers: _headers(token));
    if (res.statusCode < 200 || res.statusCode > 299) {
      throw Exception('KITSU: ${res.statusCode}');
    }
    final json = jsonDecode(res.body);
    final data = json['data'] ?? {};
    final attrs = data['attributes'] ?? {};
    return KitsuInfo(
      title: {
        'romaji': (attrs['titles']?['en_jp'] ?? attrs['titles']?['ja_jp'] ?? attrs['canonicalTitle'])?.toString(),
        'english': attrs['titles']?['en']?.toString(),
        'native': attrs['titles']?['ja_jp']?.toString(),
      },
      aired: {},
      type: attrs['subtype']?.toString() ?? 'ANIME',
      duration: '${attrs['episodeLength'] ?? '??'} min',
      cover: (attrs['posterImage']?['large'] ?? attrs['posterImage']?['original'] ?? '').toString(),
      rating: double.tryParse(attrs['averageRating']?.toString() ?? ''),
      status: attrs['status']?.toString(),
      synopsis: attrs['synopsis']?.toString(),
    );
  }

  @override
  Future<List<DatabaseSearchResult>> search(String query) async {
    final token = await _token();
    final res = await get(
      Uri.parse('$_baseUrl/anime?filter[text]=${Uri.encodeComponent(query)}'),
      headers: _headers(token),
    );
    if (res.statusCode < 200 || res.statusCode > 299) {
      throw Exception('KITSU-SEARCH: ${res.statusCode}');
    }
    final json = jsonDecode(res.body);
    final List<DatabaseSearchResult> results = [];
    for (final item in json['data'] ?? []) {
      final attrs = item['attributes'] ?? {};
      results.add(KitsuSearchResult(
        id: int.tryParse(item['id']?.toString() ?? '') ?? 0,
        title: {
          'romaji': (attrs['titles']?['en_jp'] ?? attrs['titles']?['ja_jp'] ?? attrs['canonicalTitle'])?.toString(),
          'english': attrs['titles']?['en']?.toString(),
          'native': attrs['titles']?['ja_jp']?.toString(),
        },
        cover: (attrs['posterImage']?['large'] ?? attrs['posterImage']?['original'] ?? '').toString(),
      ));
    }
    return results;
  }

  Future<KitsuWatchProgress> getAnimeWatchProgress(int id) async {
    final token = await _token();
    final res = await get(Uri.parse('$_baseUrl/anime/$id'), headers: _headers(token));
    if (res.statusCode < 200 || res.statusCode > 299) {
      return KitsuWatchProgress(id: id, progress: null, totalEpisodes: null, status: null);
    }
    final json = jsonDecode(res.body);
    final attrs = json['data']?['attributes'] ?? {};
    return KitsuWatchProgress(
      id: id,
      progress: null,
      totalEpisodes: attrs['episodeCount'] is int ? attrs['episodeCount'] : null,
      status: attrs['status']?.toString(),
    );
  }

  Future<List<AlternateDatabaseId>> getAlternateDatabases(int id) async {
    final token = await _token();
    final res = await get(Uri.parse('$_baseUrl/anime/$id?include=mappings'), headers: _headers(token));
    if (res.statusCode < 200 || res.statusCode > 299) return [];
    final json = jsonDecode(res.body);
    final included = json['included'] ?? [];
    final List<AlternateDatabaseId> alts = [];
    for (final inc in included) {
      if (inc['type'] == 'mappings') {
        final a = inc['attributes'] ?? {};
        final extId = int.tryParse(a['externalId']?.toString() ?? '');
        if (extId == null) continue;
        if (a['externalSite'] == 'myanimelist/anime') {
          alts.add(AlternateDatabaseId(database: Databases.mal, id: extId));
        } else if (a['externalSite'] == 'anilist/anime') {
          alts.add(AlternateDatabaseId(database: Databases.anilist, id: extId));
        }
      }
    }
    return alts;
  }
}
