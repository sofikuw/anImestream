import 'dart:convert';

import 'package:animestream/core/app/env.dart';
import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/data/secureStorage.dart';
import 'package:animestream/core/database/kitsu/types.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/network/network.dart';

class Kitsu extends Database {
  static const String _baseUrl = 'https://kitsu.app/api/edge';
  static const String _graphqlUrl = 'https://kitsu.app/graphql';

  Future<dynamic> _graphqlRequest(String query, {Map<String, dynamic>? variables}) async {
    final body = {
      'query': query,
      ...?variables,
    };
    final token = await SecureStorage().read(key: 'kitsu_token');
    final headers = {
      'Content-Type': 'application/vnd.api+json',
      'Accept': 'application/vnd.api+json',
      'Authorization': 'Bearer $token',
    };
    final res = await post(
      Uri.parse(_graphqlUrl),
      body: jsonEncode(body),
      headers: headers,
    );

    if (res.statusCode < 200 || res.statusCode > 299) {
      throw Exception('KITSU-GRAPHQL: ${res.statusCode} - ${res.body}');
    }
    return jsonDecode(res.body);
  }

  @override
  Future<DatabaseInfo> getAnimeInfo(int id) async {
    final query = '''
      query {
        Media(id: ${id}, type: ANIME) {
          id
          title {
            romaji
            english
            native
          }
          episodes
          averageScore
          coverImage {
            large
          }
          mediaListEntry {
            progress
            status
          }
        }
      }
    ''';
    final data = await _graphqlRequest(query);
    final media = data['data']['Media'];
    if (media == null) return DatabaseInfo();
    return DatabaseInfo(
      title: media['title']['romaji'] ?? '',
      watched: media['mediaListEntry']?['progress'] ?? 0,
      total: media['episodes'] ?? 0,
      score: media['averageScore']?.toDouble(),
    );
  }

  @override
  Future<List<DatabaseSearchResult>> search(String query) async {
    final filterText = Uri.encodeComponent(query);
    final url = '$_baseUrl/anime?filter[text]=$filterText';
    final res = await get(Uri.parse(url), headers: {
      'Accept': 'application/vnd.api+json',
      'Content-Type': 'application/vnd.api+json',
    });

    if (res.statusCode < 200 || res.statusCode > 299) {
      throw Exception('KITSU-SEARCH: ${res.statusCode}');
    }
    final data = jsonDecode(res.body);
    final List<DatabaseSearchResult> results = [];
    final included = data['included'] ?? [];
    for (final attr in data['data'] ?? []) {
      final ids = attr['id'];
      final titles = attr['attributes']['title'] ?? {};
      final result = DatabaseSearchResult(
        id: ids,
        title: titles['romaji'] ?? titles['english'] ?? '',
      );
      // Check if this is a related resource in included
      for (final inc in included) {
        if (inc['id'] == result.id && inc['type'] == 'anime') {
          result.cover = inc['attributes']['poster']?.original ?? '';
        }
      }
      results.add(result);
    }
    return results;
  }

  @override
  Future<DatabaseAnimeWatchProgress> getAnimeWatchProgress(int id) async {
    final query = '''
      query {
        Media(id: ${id}, type: ANIME) {
          id
          title {
            romaji
            english
            native
          }
          episodes
          averageScore
          mediaListEntry {
            progress
            status
            progressOffset
          }
        }
      }
    ''';
    final data = await _graphqlRequest(query);
    final media = data['data']['Media'];
    if (media == null) {
      return DatabaseAnimeWatchProgress(
        id: id,
        progress: null,
        totalEpisodes: null,
        status: null,
      );
    }
    final progress = media['mediaListEntry']?['progress'];
    final status = media['mediaListEntry']?['status'];
    final total = media['episodes'];
    return DatabaseAnimeWatchProgress(
      id: id,
      progress: progress is num ? progress.toInt() : progress,
      totalEpisodes: total is num ? total.toInt() : null,
      status: status?.toString(),
    );
  }

  @override
  Future<List<AlternateDatabaseId>> getAlternateDatabases(int id) async {
    final query = '''
      query {
        Media(id: ${id}, type: ANIME) {
          id
          alternateDatabaseIds
        }
      }
    ''';
    final data = await _graphqlRequest(query);
    final media = data['data']['Media'];
    if (media == null) return [];
    final ids = media['alternateDatabaseIds'] ?? [];
    return ids.map((e) => AlternateDatabaseId(
      database: e.toString().startsWith('kitsu') ? Databases.kitsu : Databases.anilist,
      id: int.tryParse(e.toString().replaceAll('kitsu:', '')) ?? 0,
    )).toList();
  }
}
