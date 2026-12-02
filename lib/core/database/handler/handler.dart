//Call the database functions from this!

import 'package:animestream/core/app/runtimeDatas.dart';
import 'package:animestream/core/database/anilist/anilist.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/database/mal/mal.dart';
import 'package:animestream/core/database/simkl/simkl.dart';
import 'package:animestream/core/database/kitsu/kitsu.dart';
import 'package:animestream/core/database/kitsu/login.dart';
import 'package:animestream/core/database/types.dart';
import 'package:animestream/core/metadata/metadataFallback.dart';

class DatabaseHandler extends Database {
  DatabaseHandler({Databases? database}) {
    if (database != null) {
      this.db = database;
    }
  }

  Databases db = currentUserSettings?.database ?? Databases.anilist;

  static Database getDatabaseInstance(Databases dbs) {
    switch (dbs) {
      case Databases.anilist:
        return Anilist();
      case Databases.simkl:
        return Simkl();
      case Databases.mal:
        return MAL();
      case Databases.kitsu:
        return Kitsu();
      // default:
      //   throw Exception("NOT_AN_OPTION_LIL_BRO");
    }
  }

  @override
  Future<List<DatabaseSearchResult>> search(String query) async {
    if (db == Databases.mal ||
        (db == Databases.anilist &&
            !AnimeMetadataRouter.instance.anilistEnabled)) {
      return AnimeMetadataRouter.instance.search(query);
    }
    return await getDatabaseInstance(db).search(query);
  }

  @override
  Future<DatabaseInfo> getAnimeInfo(int id) async {
    // Fallback cards carry a synthetic negative id. It is not an AniList,
    // MAL or Simkl id, so resolve it before the database switch.
    if (AnimeMetadataRouter.instance.isFallbackId(id)) {
      return AnimeMetadataRouter.instance.info(id);
    }
    // MAL is a list-sync database, not a metadata source: MAL.getAnimeInfo is
    // unimplemented. Its positive numeric id is the same id the metadata
    // router encodes as a negative MAL fallback id, so resolve it there.
    if (db == Databases.mal && id > 0) {
      return await AnimeMetadataRouter.instance.infoFromMal(id);
    }
    return await getDatabaseInstance(db).getAnimeInfo(id);
  }
}
