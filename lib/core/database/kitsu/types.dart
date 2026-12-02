import 'package:animestream/core/database/types.dart';

/// Kitsu-specific database types
class KitsuDatabaseTypes {
  /// Kitsu anime ID offset for fallback id encoding
  static const int kitsuAnimeIdOffset = 1_000_000_000;

  /// Decode a negative fallback id to Kitsu ID
  static int decodeKitsuId(int fallbackId) {
    return fallbackId + kitsuAnimeIdOffset;
  }

  /// Encode a Kitsu ID to fallback id
  static int encodeKitsuId(int kitsuId) {
    return -kitsuId + kitsuAnimeIdOffset;
  }
}
