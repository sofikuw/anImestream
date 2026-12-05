import "package:hive/hive.dart";

import "package:animestream/core/app/logging.dart";
import "package:animestream/core/app/runtimeDatas.dart";
import "package:animestream/core/commons/enums/hiveEnums.dart";
import "package:animestream/core/database/account.dart";
import "package:animestream/core/database/anilist/login.dart";
import "package:animestream/core/database/anilist/queries.dart";
import "package:animestream/core/database/anilist/types.dart";
import "package:animestream/core/database/database.dart";
import "package:animestream/core/database/handler/syncHandler.dart";
import "package:animestream/core/database/kitsu/kitsu.dart";
import "package:animestream/core/database/mal/mal.dart";
import "package:animestream/core/database/types.dart";
import "package:animestream/core/commons/enums.dart";
import "package:animestream/core/commons/utils.dart";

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
  final activeDb = activeDatabase;

  if (activeDb == Databases.anilist) {
    final loggedIn = await AniListLogin().isAnilistLoggedIn();
    if (loggedIn) {
      // Home no longer passes the name (the active database may not be
      // AniList), so fall back to the profile stored at login. A missing name
      // must not fail the whole rail: the local rows below still render.
      final name = userName ?? storedUserData?.name;
      if (name != null) {
        List<UserAnimeList> watchedList = await AnilistQueries().getUserAnimeList(name, status: [MediaStatus.CURRENT]);
        if (watchedList.isNotEmpty) {
          // reversing it to get the last updated item first :)
          recentlyWatched.addAll(watchedList[0].list.reversed);
        }
      }
    }
  } else if (await hasAccount(activeDb)) {
    // Kitsu and MAL keep the list on their side, so read their "watching"
    // status exactly like AniList's above. Local rows still merge in below,
    // which covers an offline session and freshly played episodes.
    try {
      recentlyWatched.addAll(await accountAnimeList(MediaStatus.CURRENT, limit: 30));
    } catch (err) {
      Logs.app.log("continue watching read for ${activeDb.name} failed: $err");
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

/// Watch progress and, when the active database knows it, list status.
/// `progress` is -1 if there is no entry.
Future<({int progress, MediaStatus? status})> getAnimeWatchProgress(int id, MediaStatus? status) async {
  // A Kitsu or MAL account keeps its list on that service, so read the number
  // from there first. Local Hive rows remain the offline fallback.
  final activeDb = activeDatabase;
  MediaStatus? remoteStatus;

  if (id > 0 && activeDb == Databases.kitsu) {
    try {
      final remote = await Kitsu().getAnimeWatchProgress(id);
      remoteStatus = assignItemEnum(remote.status);
      if (remote.progress != null) {
        return (progress: remote.progress!, status: remoteStatus);
      }
    } catch (err) {
      Logs.app.log("Kitsu progress read failed for $id: $err");
    }
  } else if (id > 0 && activeDb == Databases.mal) {
    try {
      final remote = await MAL().getAnimeWatchProgress(id);
      remoteStatus = _malStatus(remote.status);
      if (remote.progress != null) {
        return (progress: remote.progress!, status: remoteStatus);
      }
    } catch (err) {
      Logs.app.log("MAL progress read failed for $id: $err");
    }
  }

  // AniList is only consulted when it is the active list; a Kitsu or MAL
  // account must not read its own progress off another service.
  if (activeDb == Databases.anilist && await AniListLogin().isAnilistLoggedIn() && status != null) {
    // If storedUserData isn't populated yet (e.g. fresh login), fall back to
    // the local Hive cache so the user doesn't lose their progress.
    if (storedUserData == null) {
      final box = await Hive.openBox(_boxName);
      final List<dynamic> watching = List.castFrom(box.get('watching') ?? []);
      await box.close();
      final item = watching.where((item) => item['id'] == id).firstOrNull;
      if (item != null) return (progress: (item['watched'] as num?)?.toInt() ?? -1, status: null);
      return (progress: -1, status: null);
    }
    final list = await AnilistQueries().getUserAnimeList(storedUserData!.name, status: [status]);
    if (list.isEmpty) {
      throw Exception("ERR_${status.name.toUpperCase()}_LIST_IS_EMPTY");
    } else {
      final item = list[0].list.where((item) => item.id == id).firstOrNull;
      return (progress: item?.watchProgress ?? -1, status: null);
    }
  } else {
    final box = await Hive.openBox(_boxName);
    final List<dynamic> watching = List.castFrom(box.get('watching') ?? []);
    final item = watching.where((item) => item['id'] == id).firstOrNull;
    await box.close();
    if (item != null) {
      return (progress: (item['watched'] as num?)?.toInt() ?? -1, status: remoteStatus);
    }
  }
  return (progress: -1, status: remoteStatus);
}

/// MAL's `my_list_status.status` -> [MediaStatus].
MediaStatus? _malStatus(String? value) {
  switch (value) {
    case 'watching':
      return MediaStatus.CURRENT;
    case 'completed':
      return MediaStatus.COMPLETED;
    case 'on_hold':
      return MediaStatus.PAUSED;
    case 'dropped':
      return MediaStatus.DROPPED;
    case 'plan_to_watch':
      return MediaStatus.PLANNING;
    default:
      return null;
  }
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
