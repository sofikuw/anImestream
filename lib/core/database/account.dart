import 'package:animestream/core/app/runtimeDatas.dart';
import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/data/secureStorage.dart';
import 'package:animestream/core/data/settings.dart';
import 'package:animestream/core/data/types.dart';
import 'package:animestream/core/database/anilist/login.dart';
import 'package:animestream/core/database/anilist/queries.dart';
import 'package:animestream/core/database/anilist/types.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/database/kitsu/kitsu.dart';
import 'package:animestream/core/database/kitsu/login.dart';
import 'package:animestream/core/database/mal/login.dart';
import 'package:animestream/core/database/mal/mal.dart';

/// The list database the app writes to. Everything that used to read AniList
/// directly goes through this, so a Kitsu or MAL account is a first-class
/// choice rather than a metadata source only.
Databases get activeDatabase => currentUserSettings?.database ?? Databases.anilist;

/// Makes [db] the list database.
Future<void> useDatabase(Databases db) async {
  await Settings().writeSettings(SettingsModal(database: db));
}

/// Whether a token for [db] (default: the active database) is stored.
Future<bool> hasAccount([Databases? database]) async {
  final db = database ?? activeDatabase;
  final token = await getSecureVal(switch (db) {
    Databases.anilist => SecureStorageKey.anilistToken,
    Databases.mal => SecureStorageKey.malToken,
    Databases.kitsu => SecureStorageKey.kitsuToken,
  });
  return token != null && token.isNotEmpty;
}

/// The signed-in profile for [db]. Throws when the session is not usable, so
/// the caller can tell "not logged in" from "request failed".
Future<UserModal> accountProfile([Databases? database]) {
  final db = database ?? activeDatabase;
  switch (db) {
    case Databases.anilist:
      return AniListLogin().getUserProfile();
    case Databases.mal:
      return MALLogin().getUserProfile();
    case Databases.kitsu:
      return KitsuLogin().getUserProfile();
  }
}

/// One status of [db]'s anime list, most recently updated first.
Future<List<UserAnimeListItem>> accountAnimeList(
  MediaStatus status, {
  Databases? database,
  int limit = 100,
}) async {
  final db = database ?? activeDatabase;
  switch (db) {
    case Databases.anilist:
      final name = storedUserData?.name;
      if (name == null) return const [];
      final lists = await AnilistQueries().getUserAnimeList(name, status: [status]);
      return lists.expand((list) => list.list).toList();
    case Databases.mal:
      return MAL().getUserList(status, limit: limit);
    case Databases.kitsu:
      return Kitsu().getUserList(status, limit: limit);
  }
}

/// The statuses the Lists page shows, in tab order.
const List<MediaStatus> listStatuses = [
  MediaStatus.CURRENT,
  MediaStatus.PLANNING,
  MediaStatus.DROPPED,
  MediaStatus.COMPLETED,
];
