import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/database/types.dart';

/// Kitsu-specific types
class KitsuSearchResult extends DatabaseSearchResult {
  final int id;
  final String cover;
  final Map<String, String?> title;
  final int? totalEpisodes;

  KitsuSearchResult({
    required this.cover,
    required this.id,
    required this.title,
    this.totalEpisodes,
  });
}

class KitsuInfo extends DatabaseInfo {
  final Map<String, String?> title;
  final Map<String, String?> aired;
  final String type;
  final String duration;
  final String cover;
  final double? rating;
  final List<dynamic> genres;
  final List<DatabaseRelatedRecommendation> recommended;
  final String? banner;
  final String? status;
  final List<DatabaseRelatedRecommendation> related;
  final List<Map<String, dynamic>> characters;
  final List<String?> studios;
  final List<Object?> synonyms;
  final String? synopsis;
  final List<String>? tags;
  final List<AlternateDatabaseId> alternateDatabases;
  final String? mediaListStatus;
  final int? listId;
  final int? episodes;

  KitsuInfo({
    required this.title,
    required this.aired,
    required this.type,
    required this.duration,
    required this.cover,
    this.rating,
    this.genres = const [],
    this.recommended = const [],
    this.banner,
    this.status,
    this.related = const [],
    this.characters = const [],
    this.studios = const [],
    this.synonyms = const [],
    this.synopsis,
    this.tags,
    this.alternateDatabases = const [],
    this.mediaListStatus,
    this.listId,
    this.episodes,
  });
}

class KitsuRelated extends DatabaseRelatedRecommendation {
  final int id;
  final Map<String, String?> title;
  final String cover;
  final String type;
  final double? rating;
  final String? relationType;

  KitsuRelated({
    required this.id,
    required this.title,
    required this.cover,
    required this.type,
    this.rating,
    this.relationType,
  });
}

class KitsuMutationResult extends DatabaseMutationResult {
  final bool success;
  final dynamic data;
  final String? error;

  KitsuMutationResult({required this.success, this.data, this.error});
}

class KitsuWatchProgress extends DatabaseAnimeWatchProgress {
  final int id;
  final int? progress;
  final int? totalEpisodes;
  final String? status;

  KitsuWatchProgress({
    required this.id,
    this.progress,
    this.totalEpisodes,
    this.status,
  });
}

/// Kitsu anime ID offset for fallback id encoding
const int kitsuAnimeIdOffset = 1_000_000_000;
