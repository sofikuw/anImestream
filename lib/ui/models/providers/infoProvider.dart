import 'dart:io';

import 'package:flutter/material.dart';

import 'package:animestream/core/anime/providers/providerDetails.dart';
import 'package:animestream/core/anime/providers/types.dart';
import 'package:animestream/core/app/logging.dart';
import 'package:animestream/core/app/runtimeDatas.dart';
import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/commons/utils.dart';
import 'package:animestream/core/data/animeSpecificPreference.dart';
import 'package:animestream/core/data/preferences.dart';
import 'package:animestream/core/data/types.dart';
import 'package:animestream/core/data/watching.dart';
import 'package:animestream/core/database/anilist/login.dart';
import 'package:animestream/core/database/account.dart';
import 'package:animestream/core/database/database.dart';
import 'package:animestream/core/database/handler/handler.dart';
import 'package:animestream/core/database/kitsu/kitsu.dart';
import 'package:animestream/core/database/types.dart';
import 'package:animestream/core/metadata/kitsuMetadata.dart';
import 'package:animestream/core/metadata/metadataFallback.dart';
import 'package:animestream/ui/models/snackBar.dart';
import 'package:animestream/ui/models/sources.dart';

/// Which half of the info page opens first.
enum InfoView { info, watch }

class InfoProvider extends ChangeNotifier {
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  int id;

  /// Used when the page is opened from a "Continue Watching" row, which wants
  /// the episode list rather than the synopsis.
  final InfoView initialSection;

  InfoProvider(int id, {this.initialSection = InfoView.info}) : this.id = id;

  late DatabaseInfo _data;

  final sourceManager = SourceManager.instance;

  // Will be set in _init()
  late ProviderDetails _selectedSource;

  String? _foundName;
  String? _manualSearchQuery;

  MediaStatus? _mediaListStatus;

  List<EpisodeDetails> _epLinks = [];
  List<VideoStream> _streamSources = [];
  List<Map<String, String>> _qualities = [];
  List<List<Map<String, dynamic>>> _visibleEpList = [];
  List<AlternateDatabaseId> _altDatabases = [];

  int _currentPageIndex = 0;
  int _watched = 0;
  int _viewMode = 0;

  // Index of episode selected
  int? _selectedEpisodeToLoadStreams;

  Map? _lastWatchedDurationMap = {};

  bool _started = false;
  bool _epSearcherror = false;
  bool _loggedIn = false;
  bool _dataLoaded = false;
  bool _infoPage = true;
  bool _infoLoadError = false;
  bool _preferDubs = false;

  // Getters
  bool get infoLoadError => _infoLoadError;
  bool get started => _started;
  bool get epSearcherror => _epSearcherror;
  bool get loggedIn => _loggedIn;
  bool get dataLoaded => _dataLoaded;
  bool get infoPage => _infoPage;
  bool get preferDubs => _preferDubs;

  Map? get lastWatchedDurationMap => _lastWatchedDurationMap;

  int get watched => _watched;
  int get viewMode => _viewMode;
  int get currentPageIndex => _currentPageIndex;
  int get viewModeIndexLength => 3;
  int? get selectedEpisodeToLoadStreams => _selectedEpisodeToLoadStreams;

  List<VideoStream> get streamSources => _streamSources;
  List<Map<String, String>> get qualities => _qualities;
  List<List<Map<String, dynamic>>> get visibleEpList => _visibleEpList;
  List<AlternateDatabaseId> get altDatabases => _altDatabases;
  List<EpisodeDetails> get epLinks => _epLinks;

  /// Current [MediaStatus] in the user's list
  MediaStatus? get mediaListStatus => _mediaListStatus;

  /// The name found from the search in the source
  String? get foundName => _foundName;

  /// Previously used server in the respective provider
  String? get previouslyUsedServer => _previouslyUsedServer;
  String? get previouslyUsedServerQuality => _previouslyUsedServerQuality;

  /// Currently selected source
  ProviderDetails get selectedSource => _selectedSource;

  /// The Anime info
  DatabaseInfo get data => _data;

  bool _initCalled = false;

  String? aspProvider;
  String? _previouslyUsedServer, _previouslyUsedServerQuality;

  set selectedSource(ProviderDetails val) {
    _selectedSource = val;
    if (aspProvider != val.identifier) {
      aspProvider = val.identifier;
      saveAnimeSpecificPreference(
          id.toString(),
          AnimeSpecificPreference(
            preferredProvider: val.identifier,
          ));
    }
    // we just using this condition for validation (too lazy to add a field for it)
    sourceManager.useInbuiltProviders = selectedSource.version == "0.0.0.0";
    notifyListeners();
  }

  // set previouslyUsedServer(String? val) {
  //   if (_previouslyUsedServer == null && _previouslyUsedServer == val) return;
  //   _previouslyUsedServer = val;
  //   saveAnimeSpecificPreference(id.toString(), AnimeSpecificPreference(previouslyUsedServer: val)).then((v) {
  //     notifyListeners();
  //   });
  //   // notifyListeners();
  // }

  set viewMode(int newIndex) {
    _viewMode = newIndex;
    UserPreferences.saveUserPreferences(
      UserPreferencesModal(
        episodesViewMode: UserPreferencesModal.getViewModeEnum(newIndex),
      ),
    );
    notifyListeners();
  }

  set foundName(String? val) {
    _foundName = val;
    notifyListeners();
  }

  set epSearcherror(bool val) {
    _epSearcherror = val;
    notifyListeners();
  }

  set currentPageIndex(int val) {
    _currentPageIndex = val;
    notifyListeners();
  }

  set selectedEpisodeToLoadStreams(int? newIndex) {
    _selectedEpisodeToLoadStreams = newIndex;
    notifyListeners();
  }

  set preferDubs(bool val) {
    _preferDubs = val;
    UserPreferences.saveUserPreferences(
      UserPreferencesModal(
        preferDubs: val,
      ),
    );
    paginate(epLinks);
    notifyListeners();
  }

  /// Called in the init state
  void init() async {
    if (_initCalled) throw Exception("The initialization was already done");
    _initCalled = true;

    // Load manualsearch query and last watch
    final asp = await getAnimeSpecificPreference(id.toString());
    _lastWatchedDurationMap = asp?.lastWatchDuration ?? {};
    _manualSearchQuery = asp?.manualSearchQuery;

    aspProvider = asp?.preferredProvider;

    _previouslyUsedServer = asp?.previouslyUsedServer;

    // Set up sources.
    final sources = sourceManager.sources;
    if (sources.isEmpty) {
      // Every built-in provider was removed and no extension is installed.
      // There is nothing to search, so fail before touching _selectedSource.
      _infoLoadError = true;
      notifyListeners();
      return;
    }
    final matchedSource = sources
        .where((e) => e.identifier == (asp?.preferredProvider ?? currentUserSettings?.preferredProvider))
        .firstOrNull; // pick provider from last selected provider or default one
    selectedSource = matchedSource ?? sources[0];

    await _getInfo(id);

    await loadPreferences();

    // load em concurrently (fixes the delay in loading the progress)
    getWatched();
    getEpisodes();
  }

  /// Fetch preferences
  Future<void> loadPreferences() async {
    final preferences = await UserPreferences.getUserPreferences();
    _viewMode = UserPreferencesModal.getViewModeIndex(preferences.episodesViewMode ?? EpisodeViewModes.tile);
    _preferDubs = preferences.preferDubs ?? false;

    //load TV stuff
    if (await isTv()) {
      // _watchInfoButtonFocusNode.requestFocus();
    }
    notifyListeners();
  }

  Future<void> updatePrevUsedServer(String? server, String? quality) async {
    if (server == null) return;
    _previouslyUsedServer = server;
    _previouslyUsedServerQuality = quality;
    await saveAnimeSpecificPreference(id.toString(), AnimeSpecificPreference(previouslyUsedServer: server,
    previouslyUsedServerQuality: quality,
    ));
    notifyListeners();
  }

  Future<void> getWatched({bool refreshLastWatchDuration = false}) async {
    try {
      if (await AniListLogin().isAnilistLoggedIn()) if (_mediaListStatus == null) {
        _watched = 0;
        _started = false;
      }
      final item = await getAnimeWatchProgress(id, _mediaListStatus);
      if (_disposed) return;
      _watched = item.progress == -1 ? 0 : item.progress;
      _started = item.progress != -1;
      // Kitsu and MAL return their own list status; keep the page in sync so
      // saving progress does not overwrite an untracked guess.
      if (item.status != null) _mediaListStatus = item.status;

      final supposedPageIndex = watched ~/ 25; //index increases when the episodes are >24

      _currentPageIndex = supposedPageIndex >= visibleEpList.length ? visibleEpList.length - 1 : supposedPageIndex;

      if (refreshLastWatchDuration) {
        _lastWatchedDurationMap = (await getAnimeSpecificPreference(id.toString()))?.lastWatchDuration;
      }
    } catch (err) {
      floatingSnackBar("Couldn't fetch watch progress.");
      Logs.app.log("watch progress lookup for anime $id: $err", addToBuffer: true);
      if (currentUserSettings?.showErrors ?? false) {
        floatingSnackBar("Couldn't fetch watch progress for this anime.", waitForPreviousToFinish: true);
      }
    }

    notifyListeners();
  }

  Future<void> _getInfo(int id) async {
    final isFallback = AnimeMetadataRouter.instance.isFallbackId(id);
    if (isFallback) {
      // A fallback card has no AniList media entry. Hide list sync rather than
      // writing a synthetic negative id into the user's AniList list.
      _loggedIn = false;
      _mediaListStatus = null;
    } else {
      // The active list database decides, not AniList: a Kitsu or MAL login can
      // edit its list here the same way an AniList login can.
      _loggedIn = await hasAccount();
    }

    final s = _altDatabases.toSet();
    Future<List<AlternateDatabaseId>>? alternateFuture;

    try {
      if (!isFallback &&
          currentUserSettings?.database == Databases.anilist &&
          await AniListLogin().isAnilistLoggedIn()) {
        // Kitsu records a mapping for AniList entries, which gives the MAL id
        // that list sync needs.
        alternateFuture = () async {
          try {
            final kitsuId = await KitsuAnimeMetadata.kitsuIdForMapping(
              'anilist/anime',
              '$id',
            );
            if (kitsuId == null) return <AlternateDatabaseId>[];
            return await Kitsu().getAlternateDatabases(int.parse(kitsuId));
          } catch (err) {
            Logs.app.log("[INFO] couldn't fetch Kitsu ids. $err");
            return <AlternateDatabaseId>[];
          }
        }();
      }

      final futures = await Future.wait([
        _infoFor(id),
        if (alternateFuture != null) alternateFuture,
      ]);

      final info = futures[0] as DatabaseInfo;
      s.addAll(info.alternateDatabases);
      s.addAll(
        futures.length > 1
            ? futures[1] as List<AlternateDatabaseId>
            : <AlternateDatabaseId>[],
      );
      _altDatabases = s.toList();
      _dataLoaded = true;
      _data = info;
      _mediaListStatus = isFallback ? null : assignItemEnum(data.mediaListStatus);
      notifyListeners();
    } catch (err) {
      Logs.app.log("info load for anime $id via ${currentUserSettings?.database?.name}: $err", addToBuffer: true);
      if (currentUserSettings!.showErrors ?? false) {
        floatingSnackBar("Couldn't load details for this anime.");
      }
      _infoLoadError = true;
      notifyListeners();
      rethrow;
    }
  }

  /// Reads the active database's entry for [animeId], following the provider's
  /// mapping when the id belongs to another list.
  ///
  /// A positive id is whichever list the card came from. Home's season and
  /// discover rails ask AniList even when Kitsu is the list database, so their
  /// cards carry AniList ids, and a history row saved before a switch does too.
  /// Kitsu has its own, smaller id range, so opening one of those failed with
  /// "oops! something went wrong" while search (which already returns Kitsu
  /// ids) kept working. Resolve the mapping once and adopt the resolved id, so
  /// this page's progress reads and writes all name the same entry.
  Future<DatabaseInfo> _infoFor(int animeId) async {
    try {
      return await DatabaseHandler().getAnimeInfo(animeId);
    } catch (err) {
      // Only a missing entry is remapped. A timeout or a 5xx is a real failure,
      // and forcing the id through the mapping could open a different anime.
      if (err is! HttpException || !err.message.contains('HTTP 404')) rethrow;
      final remapped = await _remapListId(animeId);
      if (remapped == null) rethrow;
      id = remapped;
      Logs.app.log(
        "[INFO] anime $animeId is not in ${activeDatabase.name}; opened as $remapped",
        addToBuffer: true,
      );
      return await DatabaseHandler().getAnimeInfo(remapped);
    }
  }

  /// Translates an AniList id into the active database's id.
  ///
  /// Kitsu records an `anilist/anime` mapping for most entries, which is the
  /// same mapping the AniList sync flow already uses. MAL needs no help here:
  /// [DatabaseHandler] resolves its positive ids through the MAL metadata
  /// path, which falls back to that mapping itself.
  Future<int?> _remapListId(int animeId) async {
    if (animeId <= 0 || activeDatabase != Databases.kitsu) return null;
    try {
      final kitsuId = await KitsuAnimeMetadata.kitsuIdForMapping('anilist/anime', '$animeId');
      final parsed = int.tryParse(kitsuId ?? '');
      return parsed != null && parsed > 0 ? parsed : null;
    } catch (_) {
      // A failed mapping must not hide the original info error.
      return null;
    }
  }

  // cleaned, refactored and pretty good ig
  void paginate(List<EpisodeDetails> links) {
    _epLinks = links;
    _visibleEpList.clear();

    final filteredList = <Map<String, dynamic>>[];
    int? watchedProgressIndex; // js a variable to track the last watched episode in filtered list

    // filter the list if dubs are available and user needs dubs (works for subs too)
    for (int i = 0; i < _epLinks.length; i++) {
      final hasDub = links[i].hasDub ?? false;
      if (!_preferDubs || hasDub) {
        if (watched == i) watchedProgressIndex = filteredList.length;
        filteredList.add({'realIndex': i, 'epLink': links[i]});
      }
    }

    // Paginate to sections of 24 stuff
    for (int i = 0; i < filteredList.length; i += 24) {
      int end = (i + 24 < filteredList.length) ? i + 24 : filteredList.length;
      _visibleEpList.add(filteredList.sublist(i, end));
    }

    if (_visibleEpList.isEmpty) {
      // to avoid errors ofcourse
      _visibleEpList.add([]);
      _currentPageIndex = 0;
    } else {
      _currentPageIndex = watchedProgressIndex != null ? (watchedProgressIndex ~/ 24) : 0;
    }

    // _currentPageIndex = _currentPageIndex >= _visibleEpList.length ? _visibleEpList.length-1 : _currentPageIndex;
  }

  Future<void> _search(String query) async {
    final sr = await sourceManager.searchInSource(selectedSource.identifier, query);
    //to find a exact match
    List<Map<String, String?>> match = sr
        .where(
          (e) => e['name'] == query,
        )
        .toList();
    if (match.isEmpty) match = sr;
    if (match.isEmpty) {
      _epSearcherror = true;
      _manualSearchQuery = null;
      notifyListeners();
      return;
    }
    final alias = match[0]['alias'];
    if (alias == null || alias.isEmpty) {
      _epSearcherror = true;
      _manualSearchQuery = null;
      notifyListeners();
      return;
    }
    final links = await sourceManager.getAnimeEpisodes(selectedSource.identifier, alias);
    paginate(links);
    _foundName = match[0]['name'];
    notifyListeners();
  }

  Future<void> getEpisodes() async {
    _foundName = null;
    _epSearcherror = false;
    String searchTitle = data.title['english'] ?? data.title['romaji'] ?? '';
    try {
      if (_manualSearchQuery != null) {
        searchTitle = _manualSearchQuery!;
      }
      await _search(searchTitle);
      notifyListeners();
    } catch (err) {
      Logs.app.log("episode lookup for '$searchTitle' via ${selectedSource.identifier}: $err", addToBuffer: true);

      // try again with romaji title if english title failed

      final hasEnglishTitle = data.title['english'] != null;
      final didUseManualQuery = _manualSearchQuery != null;

      if (hasEnglishTitle && !didUseManualQuery) {
        // try once more with romaji title if english title failed
        try {
          await _search(data.title['romaji'] ?? '');
          notifyListeners();
          return;
        } catch (e) {
          Logs.app.log("romaji retry via ${selectedSource.identifier}: $e", addToBuffer: true);
        }
      }

      _epSearcherror = true;
      notifyListeners();
      if (currentUserSettings!.showErrors ?? false) {
        floatingSnackBar("Couldn't load episodes for ${selectedSource.identifier}. Try another source.");
      }
    }
  }

  void clearLastWatchDuration() async {
    _lastWatchedDurationMap = {};
    await saveAnimeSpecificPreference(
        id.toString(), AnimeSpecificPreference(lastWatchDuration: _lastWatchedDurationMap));
    notifyListeners();
  }

  static IconData getTrackerIcon(MediaStatus? mediaListStatus) {
    switch (mediaListStatus?.name) {
      case "CURRENT":
        return Icons.movie_outlined;
      case "PLANNING":
        return Icons.calendar_month_outlined;
      case "COMPLETED":
        return Icons.done_all_rounded;
      case "DROPPED":
        return Icons.close_rounded;
      default:
        return Icons.add_rounded;
    }
  }

  void refreshListStatus(String? status, int progress) {
    _mediaListStatus = assignItemEnum(status);
    _watched = progress;
    notifyListeners();
  }
}
