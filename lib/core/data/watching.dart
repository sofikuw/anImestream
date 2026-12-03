import "package:hive/hive.dart";

import "package:animestream/core/app/logging.dart";
import "package:animestream/core/app/runtimeDatas.dart";
import "package:animestream/core/commons/enums/hiveEnums.dart";
import "package:animestream/core/database/anilist/login.dart";
import "package:animestream/core/database/anilist/queries.dart";
import "package:animestream/core/database/anilist/types.dart";
import "package:animestream/core/database/database.dart";
import "package:animestream/core/database/handler/syncHandler.dart";
import "package:animestream/core/database/kitsu/kitsu.dart";
import "package:animestream/core/database/mal/mal.dart";
import "package:animestream/core/database/types.dart";
import "package:animestream/core/commons/enums.dart";

final String _boxName = HiveBox.animestream.boxName;

Future<void> storeWatching(
  String title,
  String imageUrl,
  int id,
  int watched, {
  int? totalEpisodes,
  List<AlternateDatabaseId>? alternateDatabases,
  double? rating,
}) async {
  try {
    Logs.app.log("SETTING WATCHED TO $watched");

    // Keep a local row for every database, not only for fallback ids. Without
    // it Continue Watching is empty for a Kitsu/MAL account, because those
    // services are not queried by the local list reader.
    final box = await Hive.openBox(_boxName);
    final List<dynamic> watchingList = List.castFrom(box.get('watching') ?? []);
    watchingList.removeWhere((item) => item['id'] == id);
    watchingList.add({
      'title': title,
      'imageUrl': imageUrl,
      'id': id,
      'watched': watched,
      'rating': rating,
      'totalEpisodes': totalEpisodes,
    });
    await box.put('watching', watchingList);
    await box.close();

    // Negative ids are app-local metadata fallback ids, not remote media ids.
    if (id >= 0) {
      SyncHandler().mutateAnimeList(
        id: id,
        status: MediaStatus.CURRENT,
        progress: watched,
        otherIds: alternateDatabases,
      );
    }
  } catch (err) {
    Logs.app.log("storeWatching for anime $id: $err", addToBuffer: true);
  }
}

Future<void> updateWatching(int? id, String title, int watched, List<AlternateDatabaseId> otherIds) async {
  try {
    Logs.app.log("UPDATING WATCHED TO $watched");

    if (id != null) {
      final box = await Hive.openBox(_boxName);
      final List<dynamic> watchingList = List.castFrom(box.get('watching') ?? []);
      final index = watchingList.indexWhere((item) => item['id'] == id);
      if (index != -1) {
        watchingList[index]['watched'] = watched;
        await box.put('watching', watchingList);
      }
      await box.close();
    }

    if ((id ?? 0) >= 0) {
      if (id == null) throw Exception("ERR_NO_ID_PROVIDED");
      SyncHandler().mutateAnimeList(
        id: id,
        status: MediaStatus.CURRENT,
        previousStatus: MediaStatus.CURRENT,
        progress: watched,
        otherIds: otherIds,
      );
    }
  } catch (err) {
    Logs.app.log("updateWatching for anime $id: $err", addToBuffer: true);
  }
}

Future<List<UserAnimeListItem>> getWatchedList({String? userName}) async {
  final List<UserAnimeListItem> recentlyWatched = [];
  final loggedIn = await AniListLogin().isAnilistLoggedIn();
  if (loggedIn) {
    if (userName == null) throw Exception("ERR_USERNAME_IS_NULL");
    List<UserAnimeList> watchedList = await AnilistQueries().getUserAnimeList(userName, status: [MediaStatus.CURRENT]);
    if (watchedList.isNotEmpty) {
      // reversing it to get the last updated item first :)
      recentlyWatched.addAll(watchedList[0].list.reversed);
    }
  }

  // Local rows cover fallback titles and every non-AniList database. Merge
  // them in even when AniList is signed in; a row whose id AniList already
  // returned is skipped below.
  final box = await Hive.openBox(_boxName);
  final List<dynamic> watching = List.castFrom(box.get('watching') ?? []);
  for (final e in watching.reversed) {
    final id = e['id'];
    if (id is! int) continue;
    if (recentlyWatched.any((item) => item.id == id)) continue;
    recentlyWatched.add(UserAnimeListItem(
        id: id,
        //just give the key as title since its just one
        title: {'title': e['title']},
        coverImage: e['imageUrl'],
        watchProgress: e['watched'],
        rating: e['rating'],
        episodes: e['totalEpisodes']));
  }
  box.close();
  return recentlyWatched;
}

/// Returns the watch progress. -1 is returned if entry doesnt exist
Future<int> getAnimeWatchProgress(int id, MediaStatus? status) async {
  // A Kitsu or MAL account keeps its list on that service, so read the number
  // from there first. Local Hive rows remain the offline fallback.
  final activeDb = currentUserSettings?.database ?? Databases.anilist;
  if (id > 0 && activeDb == Databases.kitsu) {
    try {
      final remote = await Kitsu().getAnimeWatchProgress(id);
      if (remote.progress != null) return remote.progress!;
    } catch (err) {
      Logs.app.log("Kitsu progress read failed for $id: $err");
    }
  }
  if (id > 0 && activeDb == Databases.mal) {
    try {
      final remote = await MAL().getAnimeWatchProgress(id);
      if (remote.progress != null) return remote.progress!;
    } catch (err) {
      Logs.app.log("MAL progress read failed for $id: $err");
    }
  }
  if (await AniListLogin().isAnilistLoggedIn() && status != null) {
    // If storedUserData isn't populated yet (e.g. fresh login), fall back to
    // the local Hive cache so the user doesn't lose their progress.
    if (storedUserData == null) {
      final box = await Hive.openBox(_boxName);
      final List<dynamic> watching = List.castFrom(box.get('watching') ?? []);
      box.close();
      final item = watching.where((item) => item['id'] == id).firstOrNull;
      if (item != null) {
        await box.close();
        return item['watched'];
      }
      await box.close();
      return -1;
    }
    final list = await AnilistQueries().getUserAnimeList(storedUserData!.name, status: [status]);
    if (list.isEmpty) {
      throw Exception("ERR_${status.name.toUpperCase()}_LIST_IS_EMPTY");
    } else {
      final item = list[0].list.where((item) => item.id == id).firstOrNull;
      return item?.watchProgress ?? -1;
    }
  } else {
    final box = await Hive.openBox(_boxName);
    final List<dynamic> watching = List.castFrom(box.get('watching') ?? []);
    final item = watching.where((item) => item['id'] == id).firstOrNull;
    await box.close();
    if (item != null) {
      return item['watched'];
    }
  }
  return -1;
}

Future<void> removeWatching(int id) async {
  try {
  final box = await Hive.openBox(_boxName);
  final List<dynamic> watching = List.castFrom(box.get('watching') ?? []);
  watching.removeWhere((i) => i['id'] == id);
  await box.put("watching", watching);
  await box.close();
  } catch(err) {
    Logs.app.log("${err.toString()} while removing from local watching list");
  }
}
