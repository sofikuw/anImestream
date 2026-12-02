import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'package:animestream/core/app/logging.dart';
import 'package:animestream/core/app/runtimeDatas.dart';
import 'package:animestream/core/commons/extractQuality.dart';
import 'package:animestream/core/data/animeSpecificPreference.dart';
import 'package:animestream/core/data/types.dart';
import 'package:animestream/ui/models/playerControllers/betterPlayer.dart';
import 'package:animestream/ui/models/widgets/player/controls.dart';
import 'package:animestream/ui/models/widgets/player/gestureOverlay.dart';
import 'package:animestream/ui/models/widgets/subtitles/subViewer.dart';
import 'package:better_player/better_player.dart';
import 'package:collection/collection.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/core/data/watching.dart';
import 'package:animestream/ui/models/widgets/player/playerUtils.dart';
import 'package:animestream/ui/models/providers/playerDataProvider.dart';
import 'package:animestream/ui/models/providers/playerProvider.dart';
import 'package:animestream/ui/models/providers/playerSession.dart';
import 'package:animestream/ui/models/providers/appProvider.dart';
import 'package:animestream/main.dart';
import 'package:animestream/ui/models/playerControllers/videoController.dart';
import 'package:screen_brightness/screen_brightness.dart';

class Watch extends StatefulWidget {
  final VideoController controller;
  final bool localSource;
  const Watch({
    super.key,
    required this.controller,
    this.localSource = false,
  });

  @override
  State<Watch> createState() => _WatchState();
}

class _WatchState extends State<Watch> with WidgetsBindingObserver, RouteAware {
  late VideoController controller;
  bool _wasPlayingBeforeBackground = false;
  Function(BetterPlayerEvent)? _pipEventListener;

  @override
  void initState() {
    super.initState();
    setWatchMode();

    controller = widget.controller;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Coming back from the mini window: reuse the live player instead of
      // rebuilding the stream and restarting playback.
      if (PlayerSession.instance.initialised && PlayerSession.instance.controller == controller) {
        _markPlayerReady();
        // This Watch state is new even though the controller is not: the PiP
        // listener belonged to the popped route, so it has to be re-armed.
        _listenForPipStop();
      } else {
        _initialize();
      }
    });

    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) AnimeStream.routeObserver.subscribe(this, route);
  }

  // Do not auto-enter system PiP while another route (e.g. the in-app mini
  // player's full page) is pushed on top of this one.
  void didPushNext() => context.read<PlayerProvider>().setAutoPip(false);
  void didPopNext() => context.read<PlayerProvider>().setAutoPip(true);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (!Platform.isIOS || !mounted) return;

    final playerProvider = context.read<PlayerProvider>();
    if (state == AppLifecycleState.inactive) {
      if (controller.isPlaying ?? false) {
        _wasPlayingBeforeBackground = true;
        if ((currentUserSettings?.enablePipOnMinimize ?? true) && !playerProvider.state.pip) {
          unawaited(playerProvider.setPip(true));
        }
      }
    } else if (state == AppLifecycleState.paused) {
      // BetterPlayer lifecycle pausing is disabled on iOS so PiP can finish
      // starting before the app backgrounds. Pause only when PiP is not active.
      if (!playerProvider.state.pip && (controller.isPlaying ?? false)) {
        _wasPlayingBeforeBackground = true;
        unawaited(controller.pause());
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_wasPlayingBeforeBackground) {
        if (!playerProvider.state.pip) {
          unawaited(controller.play());
        }
        playerProvider.toggleControlsVisibility(action: true);
        _wasPlayingBeforeBackground = false;
      }
    }
  }

  void setWatchMode() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  void _initialize() async {
    /// Set black title bar
    context.read<AppProvider>().setTitlebarColor(appTheme.backgroundColor);

    final dataProvider = context.read<PlayerDataProvider>();

    Logs.player.log("Initializing stream ${dataProvider.state.currentStream}");

    dataProvider.initSubsettings();

    if (!widget.localSource) {
      await dataProvider.extractCurrentStreamQualities();

      final q = dataProvider.getPreferredQualityStreamFromQualities();

      dataProvider.updateCurrentQuality(q);

      await controller.initiateVideo(dataProvider.state.currentStream.url,
          headers: dataProvider.state.currentStream.customHeaders);

      _markPlayerReady();
      controller.setQuality(q);

      // Fetch those skips
      dataProvider.getSkipTimesForCurrentEpisode(videoDuration: (controller.duration ?? 0).toDouble());

      // The player owns the audio tracks; the playlist's renditions are not
      // necessarily what the decoder exposes.
      final playerAudio = await controller.getAudioTracks();
      if (playerAudio.isNotEmpty) {
        dataProvider.updateAudioTracks(playerAudio);
      }

      if (dataProvider.state.audioTracks.isNotEmpty) {
        final isDubStream = dataProvider.state.currentStream.dub;
        AudioStream? selectedTrack;
        if (isDubStream || dataProvider.preferDubs) {
          selectedTrack = dataProvider.state.audioTracks.firstWhereOrNull((t) => t.isEnglish);
        }
        selectedTrack ??= dataProvider.state.audioTracks.first;

        dataProvider.updateCurrentAudioTrack(selectedTrack);
        controller.setAudioTrack(selectedTrack);

        Logs.player.log("Change audio track to ${selectedTrack.language}");
      } else {
        Logs.player.log("Couldnt find seperate audio tracks for this stream");
      }
    } else {
      await controller.initiateVideo(dataProvider.state.currentStream.url, offline: true);
      _markPlayerReady();
      final playerAudio = await controller.getAudioTracks();
      if (playerAudio.isNotEmpty) {
        dataProvider.updateAudioTracks(playerAudio);
        dataProvider.updateCurrentAudioTrack(playerAudio.first);
        controller.setAudioTrack(playerAudio.first);
      }
    }

    final lastWatchPct = (dataProvider.lastWatchDuration ?? 0).clamp(0, 100);
    final totalMs = controller.duration ?? 0;
    final lastWatchDuration = totalMs <= 0 ? 0 : ((lastWatchPct / 100) * totalMs).toInt();

    // await dataProvider.updateDiscordPresence();

    // A zero-position seek is unnecessary and can fail before AVPlayer reports
    // a duration. Keep controls usable even when resume seeking is unavailable.
    if (lastWatchDuration > 0 && totalMs > 0) {
      try {
        await controller.seekTo(Duration(milliseconds: lastWatchDuration));
      } catch (e) {
        Logs.player.log("Could not restore playback position: $e");
      }
    }

    if (mounted) context.read<PlayerProvider>().toggleSubs(action: dataProvider.state.currentStream.subtitle != null);

    _listenForPipStop();

    // Desktop uses the local Discord IPC client; Android and iOS use the
    // gateway when a token is saved. Both are no-ops when presence is off.
    await dataProvider.startRPC();
    await dataProvider.updatePresence();
  }

  /// (Re)arms the PiP-stop handler on the live controller. Called by
  /// `_initialize` and by the restore path, because a Watch route that reuses
  /// the session controller is a new State with no listener of its own.
  void _listenForPipStop() {
    final wrapper = controller is BetterPlayerWrapper ? controller as BetterPlayerWrapper : null;
    if (wrapper == null) return;
    try {
      if (_pipEventListener != null) wrapper.controller.removeEventsListener(_pipEventListener!);
      _pipEventListener = (ev) {
        if (ev.betterPlayerEventType == BetterPlayerEventType.pipStart) {
          _syncPipSubtitle();
          return;
        }
        if (ev.betterPlayerEventType != BetterPlayerEventType.pipStop) return;
        Future.delayed(const Duration(milliseconds: 250), () {
          if (!mounted) return;
          context.read<PlayerProvider>().resetPipState();
          context.read<PlayerProvider>().toggleControlsVisibility(action: true);
          setWatchMode();
          context.read<PlayerProvider>().handleWakelock();
        });
      };
      wrapper.controller.addEventsListener(_pipEventListener!);
    } catch (e) {
      Logs.player.log("PiP listener couldnt be added: ${e.toString()}");
    }
  }

  Future<void> _syncPipSubtitle() async {
    if (!Platform.isIOS || !mounted) return;
    final playerProvider = context.read<PlayerProvider>();
    final dataProvider = context.read<PlayerDataProvider>();
    final stream = dataProvider.state.currentStream;
    if (!playerProvider.state.showSubs || stream.subtitle == null) return;
    try {
      String content = stream.subtitle!;
      if (content.startsWith('http://') || content.startsWith('https://')) {
        final res = await http.get(Uri.parse(content), headers: stream.customHeaders);
        if (res.statusCode != 200) return;
        content = res.body;
      }
      final vtt = _toVtt(content, stream.subtitleFormat ?? 'ASS');
      // Use a stable path in the documents directory so the file persists during PiP.
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/pip_subs.vtt');
      await file.writeAsString(vtt);
      if (controller is BetterPlayerWrapper) {
        (controller as BetterPlayerWrapper)
            .controller
            .videoPlayerController
            ?.setExternalSubtitle(file.path);
      }
    } catch (e) {
      Logs.player.log('[PiP] subtitle sync failed: $e');
    }
  }

  String _toVtt(String content, String format) {
    final fmt = format.toUpperCase();
    if (fmt == 'VTT' || content.trimLeft().startsWith('WEBVTT')) return content;
    final cues = <String>[];
    if (fmt == 'SRT') {
      final blocks = content.replaceAll('\r\n', '\n').split(RegExp(r'\n\n+'));
      for (final block in blocks) {
        final lines = block.trim().split('\n');
        if (lines.length < 2) continue;
        var i = 0;
        if (RegExp(r'^\d+$').hasMatch(lines[0].trim())) i = 1;
        if (i >= lines.length) continue;
        final time = lines[i].replaceAll(',', '.');
        if (!time.contains('-->')) continue;
        final text = lines.skip(i + 1).join('\n').trim();
        if (text.isEmpty) continue;
        cues.add('$time\n$text');
      }
    } else {
      // ASS/SSA: extract Dialogue lines, strip override tags.
      for (final raw in content.replaceAll('\r\n', '\n').split('\n')) {
        if (!raw.startsWith('Dialogue:')) continue;
        final parts = raw.split(',');
        if (parts.length < 10) continue;
        final start = _assTime(parts[1].trim());
        final end = _assTime(parts[2].trim());
        final text = parts.sublist(9).join(',').replaceAll(RegExp(r'\{[^}]*\}'), '').replaceAll('\\N', '\n').replaceAll('\\n', '\n').trim();
        if (text.isEmpty) continue;
        cues.add('$start --> $end\n$text');
      }
    }
    return 'WEBVTT\n\n${cues.join('\n\n')}\n';
  }

  String _assTime(String t) {
    // H:MM:SS.cc -> HH:MM:SS.mmm
    final m = RegExp(r'(\d+):(\d\d):(\d\d)\.(\d\d)').firstMatch(t);
    if (m == null) return '00:00:00.000';
    final h = m.group(1)!.padLeft(2, '0');
    return '$h:${m.group(2)}:${m.group(3)}.${m.group(4)}0';
  }

  void _markPlayerReady() {
    if (!mounted || isInitiated) return;
    setState(() {
      isInitiated = true;
    });
    PlayerSession.instance.markInitialised();
    context.read<PlayerProvider>().toggleControlsVisibility(action: true);
    controller.addListener(_listener);
  }

  void _listener() {
    if (!mounted) return;

    final playerProvider = context.read<PlayerProvider>();
    final dataProvider = context.read<PlayerDataProvider>();

    if (playerProvider.state.controlsVisible) {
      hideControlsOnTimeout(dataProvider, playerProvider);
    }

    final playState = (controller.isBuffering ?? false)
        ? PlayerState.buffering
        : (controller.isPlaying ?? false)
            ? PlayerState.playing
            : PlayerState.paused;

    playerProvider.updatePlayState(playState);

    final currentPositionInSeconds = (controller.position ?? 0) ~/ 1000;
    final durationInSeconds = (controller.duration ?? 0) ~/ 1000;

    final newState = dataProvider.state.copyWith(
      currentTimeStamp: getFormattedTime(currentPositionInSeconds),
      maxTimeStamp: getFormattedTime(durationInSeconds),
      sliderValue: currentPositionInSeconds,
    );

    // Update timestamps and slider position
    dataProvider.update(newState);

    playerProvider.handleWakelock(); // Yes, it handles wakelock state

    final currentPositionMs = controller.position ?? 0;
    final durationMs = controller.duration ?? 0;

    if (!widget.localSource && durationMs > 0) {
      final currentByTotal = currentPositionMs / durationMs;
      if (currentByTotal >= 0.75 && !dataProvider.state.preloadStarted && (controller.isPlaying ?? false)) {
        dataProvider.preloadNextEpisode();
        updateWatching(
          dataProvider.showId,
          dataProvider.showTitle,
          dataProvider.state.currentEpIndex + 1,
          dataProvider.altDatabases,
        );
      }
    }

    final finalEpReached = dataProvider.state.currentEpIndex + 1 == dataProvider.epLinks.length;

    //play the loaded episode if equal to duration
    final endToleranceMs = durationMs > 0 ? (durationMs < 10000 ? durationMs ~/ 10 : 1000) : 0;
    final playbackReachedEnd = durationMs > 0 &&
        currentPositionMs > 0 &&
        currentPositionMs >= durationMs - endToleranceMs;
    if (!finalEpReached && playbackReachedEnd) {
      if (controller.isPlaying ?? false) {
        controller.pause();
      }
      playerProvider.playPreloadedEpisode(dataProvider);
    }

    if ((currentUserSettings?.autoOpEdSkip ?? false) && !_isSkippingOpOrEd) {
      final isAtOp = dataProvider.state.opSkip != null &&
          currentPositionInSeconds >= dataProvider.state.opSkip!.start &&
          currentPositionInSeconds <= dataProvider.state.opSkip!.end;

      final isAtEd = dataProvider.state.edSkip != null &&
          currentPositionInSeconds >= dataProvider.state.edSkip!.start &&
          currentPositionInSeconds <= dataProvider.state.edSkip!.end - 1;

      if (isAtOp) {
        _isSkippingOpOrEd = true;
        Logs.player
            .log("Auto skipping OP from ${dataProvider.state.opSkip!.start}s to ${dataProvider.state.opSkip!.end}s");
        playerProvider
            .fastForward(dataProvider.state.opSkip!.end - currentPositionInSeconds + 1)
            .then((_) => _isSkippingOpOrEd = false);
      } else if (isAtEd) {
        _isSkippingOpOrEd = true;
        Logs.player
            .log("Auto skipping ED from ${dataProvider.state.edSkip!.start}s to ${dataProvider.state.edSkip!.end}s");
        playerProvider
            .fastForward(dataProvider.state.edSkip!.end - currentPositionInSeconds)
            .then((_) => _isSkippingOpOrEd = false);
      }
    }
  }

  // Mutex to avoid multiple skips at once
  bool _isSkippingOpOrEd = false;

  bool get isDesktop => Platform.isWindows || Platform.isLinux;

  void hideControlsOnTimeout(PlayerDataProvider dp, PlayerProvider pp, {int timeoutSeconds = 5}) {
    if (_controlsTimer == null && (controller.isPlaying ?? false)) {
      _controlsTimer = Timer(Duration(seconds: timeoutSeconds), () {
        if (controller.isPlaying ?? false) {
          pp.toggleControlsVisibility(action: false);
        }
        _controlsTimer = null;
      });
    }
  }

  Timer? _controlsTimer = null;

  Timer? pointerHideTimer = null;

  // This is required to avoid *controller is not initiate error*
  bool isInitiated = false;

  // Just a smol logic to handle taps since gesture dectector doesnt do the job with double taps
  Timer? _tapTimer;
  bool _waitingForSecondTap = false;
  static const Duration _doubleTapWindow = Duration(milliseconds: 300);
  static const Duration _maxSurfaceTapDuration = Duration(milliseconds: 500);
  final Map<int, Offset> _surfacePointerOrigins = {};
  final Map<int, Duration> _surfacePointerStartTimes = {};
  final Set<int> _movedSurfacePointers = {};
  final Set<int> _controlPointerIds = {};

  bool _showRewindAnim = false;
  bool _showForwardAnim = false;
  Timer? _animTimer;

  void _showFastForwardAnim(bool isForward) {
    skipCount++;

    _animTimer?.cancel();

    setState(() {
      if (isForward) {
        _showForwardAnim = true;
        _showRewindAnim = false;
      } else {
        _showRewindAnim = true;
        _showForwardAnim = false;
      }
    });

    _animTimer = Timer(Duration(milliseconds: 500), () {
      if (mounted) {
        setState(() {
          _showRewindAnim = false;
          _showForwardAnim = false;
        });
      }
    });
  }

  void _onSurfacePointerDown(PointerDownEvent event) {
    _surfacePointerOrigins[event.pointer] = event.localPosition;
    _surfacePointerStartTimes[event.pointer] = event.timeStamp;
    _movedSurfacePointers.remove(event.pointer);
  }

  void _onSurfacePointerMove(PointerMoveEvent event) {
    final origin = _surfacePointerOrigins[event.pointer];
    if (origin != null && (event.localPosition - origin).distance > 18) {
      _movedSurfacePointers.add(event.pointer);
    }
  }

  void _onSurfacePointerUp(PointerUpEvent event) {
    final origin = _surfacePointerOrigins.remove(event.pointer);
    final startedAt = _surfacePointerStartTimes.remove(event.pointer);
    final moved = _movedSurfacePointers.remove(event.pointer);
    if (origin == null || startedAt == null || moved || event.timeStamp - startedAt >= _maxSurfaceTapDuration) {
      return;
    }

    _handleSurfaceTap(event.localPosition);
  }

  void _onSurfacePointerCancel(PointerCancelEvent event) {
    _surfacePointerOrigins.remove(event.pointer);
    _surfacePointerStartTimes.remove(event.pointer);
    _movedSurfacePointers.remove(event.pointer);
  }

  void _onControlPointerDown(PointerDownEvent event) {
    _tapTimer?.cancel();
    _tapTimer = null;
    _waitingForSecondTap = false;
    _controlPointerIds.add(event.pointer);
  }

  void _onControlPointerUp(PointerUpEvent event) {
    _controlPointerIds.remove(event.pointer);
  }

  void _onControlPointerCancel(PointerCancelEvent event) {
    _controlPointerIds.remove(event.pointer);
  }

  void _handleSurfaceTap(Offset position) {
    if (!mounted || !isInitiated) return;

    if (_waitingForSecondTap) {
      _waitingForSecondTap = false;
      _tapTimer?.cancel();
      _tapTimer = null;
      _handleSurfaceDoubleTap(position);
      return;
    }

    _waitingForSecondTap = true;
    _tapTimer?.cancel();
    _tapTimer = Timer(_doubleTapWindow, () {
      _waitingForSecondTap = false;
      _tapTimer = null;
      _handleSingleTap();
    });
  }

  void _handleSurfaceDoubleTap(Offset position) {
    final width = MediaQuery.sizeOf(context).width;
    if (position.dx < width * 0.33) {
      _handleDoubleTapLeft();
    } else if (position.dx > width * 0.66) {
      _handleDoubleTapRight();
    } else {
      _handleDoubleTap();
    }
  }

  void _handleDoubleTapLeft() {
    final playerProvider = context.read<PlayerProvider>();
    final dataProvider = context.read<PlayerDataProvider>();
    if (dataProvider.state.controlsLocked || isDesktop) return;
    if (!(currentUserSettings?.doubleTapToSkip ?? true)) return;

    playerProvider.fastForward(-(currentUserSettings?.skipDuration ?? 10));
    if (!_showRewindAnim) skipCount = 0;
    _showFastForwardAnim(false);
  }

  void _handleDoubleTapRight() {
    final playerProvider = context.read<PlayerProvider>();
    final dataProvider = context.read<PlayerDataProvider>();
    if (dataProvider.state.controlsLocked || isDesktop) return;
    if (!(currentUserSettings?.doubleTapToSkip ?? true)) return;

    playerProvider.fastForward(currentUserSettings?.skipDuration ?? 10);
    if (!_showForwardAnim) skipCount = 0;
    _showFastForwardAnim(true);
  }

  void _handleSingleTap() {
    if (!mounted || !isInitiated) return;

    final playerProvider = context.read<PlayerProvider>();
    if (playerProvider.state.controlsVisible) {
      playerProvider.toggleControlsVisibility(action: false);
      _controlsTimer?.cancel();
      _controlsTimer = null;
      return;
    }

    _showControlsAndResetTimer();
  }

  void _showControlsAndResetTimer() {
    if (!mounted || !isInitiated) return;
    final playerProvider = context.read<PlayerProvider>();
    if (!playerProvider.state.controlsVisible) {
      playerProvider.toggleControlsVisibility(action: true);
    }
    _controlsTimer?.cancel();
    _controlsTimer = null;
    hideControlsOnTimeout(context.read<PlayerDataProvider>(), playerProvider);
  }

  void _handleDoubleTap() {
    if (!isDesktop) return;
    if (context.read<PlayerProvider>().state.pip) return;
    final themeProvider = context.read<AppProvider>();
    themeProvider.setFullScreen(!themeProvider.isFullScreen);
  }

  bool hidePointer = false;

  // for tap gesures
  bool lTapped = false, rTapped = false;

  bool spedUp = false;

  int skipCount = 0;

  // double? _lastSpeedChangeOffset = 0.0;
  double lastSpeed = 1.0;

  double? _displayVolume;
  double? _displayBrightness;
  Timer? _indicatorTimer;

  void _showIndicator({double? volume, double? brightness}) {
    setState(() {
      if (volume != null) _displayVolume = volume;
      if (brightness != null) _displayBrightness = brightness;
    });

    _indicatorTimer?.cancel();
    _indicatorTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          _displayVolume = null;
          _displayBrightness = null;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final playerProvider = context.watch<PlayerProvider>();
    final playerDataProvider = context.watch<PlayerDataProvider>();
    final pip = playerProvider.state.pip;
    // In system PiP the whole Flutter view is mirrored into the small window,
    // so the user's subtitle size would be wildly oversized there.
    final subtitleSettings = pip
        ? playerDataProvider.subtitleSettings.copyWith(
            fontSize: (playerDataProvider.subtitleSettings.fontSize * MediaQuery.sizeOf(context).width / 600)
                .clamp(8.0, 18.0)
                .toDouble(),
            bottomMargin: 8,
            strokeWidth: 1,
          )
        : playerDataProvider.subtitleSettings;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) async {
        // save the last watched duration
        if (isInitiated && (controller.duration ?? 0) > 0) {
          final pos = (controller.position ?? 0).toDouble();
          final dur = controller.duration!.toDouble();
          double watchPercentage = (dur <= 0) ? 0.0 : (pos / dur);
          watchPercentage = watchPercentage.clamp(0.0, 1.0);
          await saveAnimeSpecificPreference(
            playerDataProvider.showId.toString(),
            AnimeSpecificPreference(
              lastWatchDuration: {playerDataProvider.state.currentEpIndex + 1: watchPercentage * 100},
            ),
          );
        }
        await context.read<AppProvider>()
          ..setFullScreen(false)
          ..setTitlebarColor(null);

        await playerDataProvider.stopRPC();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Padding(
          padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
          child: GestureOverlay(
            isDesktop: isDesktop,
            controlsLocked: playerDataProvider.state.controlsLocked,
            enableHoldToSpeedUp: currentUserSettings?.enableHoldToSpeedUp ?? true,
            getInitialBrightness: () => ScreenBrightness.instance.application,
            getInitialVolume: () async => playerProvider.state.volume,
            onBrightnessUpdate: (val) {
              ScreenBrightness.instance.setApplicationScreenBrightness(val);
              _showIndicator(brightness: val);
            },
            onSpeedChange: (increase) {
              final currSpeed = playerProvider.state.speed;
              if (increase) {
                playerProvider
                    .setSpeed(playerProvider.playbackSpeeds.firstWhere((s) => s > currSpeed, orElse: () => currSpeed));
              } else {
                playerProvider.setSpeed(
                    playerProvider.playbackSpeeds.lastWhere((s) => s < currSpeed && s >= 2, orElse: () => currSpeed));
              }
              print(increase);
            },
            onSpeedUpStart: () {
              if (playerProvider.state.playerState == PlayerState.playing &&
                  !isDesktop &&
                  _controlPointerIds.isEmpty &&
                  !playerDataProvider.state.controlsLocked) {
                spedUp = true;
                lastSpeed = playerProvider.state.speed;
                playerProvider.setSpeed(2.0);
              }
            },
            onSpeedUpEnd: () {
              if (!spedUp || isDesktop) return;
              spedUp = false;
              if (playerProvider.state.speed < 2) return;
              // reset speed
              playerProvider.setSpeed(lastSpeed);
              print("Reduced speed to: ${playerProvider.state.speed}x");
            },
            onVerticalDragEnd: () {},
            onVolumeUpdate: (val) {
              playerProvider.updateVolume(val);
              _showIndicator(volume: val);
            },
            onPointerHover: (event) {
              // show controls on mouse movement
              if (!playerProvider.state.controlsVisible) playerProvider.toggleControlsVisibility(action: true);
              hideControlsOnTimeout(playerDataProvider, playerProvider, timeoutSeconds: 3);

              // Hide the pointer when controls arent visible and mouse is unmoved for 3 seconds
              // if (playerProvider.state.controlsVisible) return;
              if (hidePointer) {
                setState(() {
                  hidePointer = false;
                });
              }
              pointerHideTimer?.cancel();
              pointerHideTimer = Timer(Duration(seconds: 3), () {
                if (mounted && !hidePointer)
                  setState(() {
                    hidePointer = true;
                    pointerHideTimer = null;
                  });
              });
            },
            child: MouseRegion(
              cursor: playerProvider.state.controlsVisible || !hidePointer
                  ? SystemMouseCursors.basic
                  : SystemMouseCursors.none,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: _onSurfacePointerDown,
                      onPointerMove: _onSurfacePointerMove,
                      onPointerUp: _onSurfacePointerUp,
                      onPointerCancel: _onSurfacePointerCancel,
                      child: Player(controller),
                    ),
                  ),
                  if (playerProvider.state.showSubs && playerDataProvider.state.currentStream.subtitle != null)
                    SubViewer(
                      controller: controller,
                      format: SubtitleFormat.fromName(
                          playerDataProvider.state.currentStream.subtitleFormat ?? SubtitleFormat.ASS.name),
                      subtitleSource: playerDataProvider.state.currentStream.subtitle!,
                      settings: subtitleSettings,
                      headers: playerDataProvider.state.currentStream.customHeaders,
                      isOffline: widget.localSource,
                    ),
                  isInitiated
                      ? AnimatedOpacity(
                          duration: Duration(milliseconds: 150),
                          opacity: playerProvider.state.controlsVisible && !pip ? 1 : 0,
                          child: Stack(
                            children: [
                              IgnorePointer(ignoring: true, child: overlay()),
                              IgnorePointer(
                                ignoring: pip || !playerProvider.state.controlsVisible,
                                child: Listener(
                                  onPointerDown: _onControlPointerDown,
                                  onPointerUp: _onControlPointerUp,
                                  onPointerCancel: _onControlPointerCancel,
                                  child: Controls(),
                                ),
                              ),
                            ],
                          ),
                        )
                      : (isDesktop)
                          ? Column(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.only(top: 10, left: 10),
                                  child: IconButton(
                                      onPressed: () => Navigator.pop(context),
                                      icon: Icon(
                                        Icons.arrow_back,
                                        color: Colors.white,
                                        size: 35,
                                      )),
                                ),
                                PlayerLoadingWidget(),
                                SizedBox.shrink()
                              ],
                            )
                          : Container(),
                  if (!pip) _buildSpeedIndicator(),
                  if (!pip) _skipIndicators(),
                  if (!pip) _buildVolumeBrightnessIndicators(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVolumeBrightnessIndicators() {
    if (_displayVolume == null && _displayBrightness == null) return const SizedBox.shrink();

    final isVolume = _displayVolume != null;
    final value = isVolume ? _displayVolume! : _displayBrightness!;
    final icon = isVolume ? (value == 0 ? Icons.volume_off : Icons.volume_up) : Icons.light_mode;

    return IgnorePointer(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          decoration: BoxDecoration(
            color: appTheme.backgroundSubColor.withAlpha(220),
            borderRadius: BorderRadius.circular(50),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 28),
              const SizedBox(width: 16),
              Text(
                "${(value * 100).toInt()}%",
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: "Rubik",
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Align _buildSpeedIndicator() {
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        width: 200,
        alignment: Alignment.topCenter,
        padding: EdgeInsets.only(top: 10),
        child: IgnorePointer(
          ignoring: true,
          child: AnimatedOpacity(
              opacity: spedUp ? 1 : 0,
              duration: Duration(milliseconds: 100),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _playbackSpeedIndicator(),
                _playbackSpeedSlider(),
              ])),
        ),
      ),
    );
  }

  Widget _playbackSpeedSlider() {
    final speed = context.read<PlayerProvider>().state.speed;
    final playbackSpeeds = context.read<PlayerProvider>().playbackSpeeds;
    if (playbackSpeeds.last <= 2) return const SizedBox.shrink();
    final divisions = playbackSpeeds.where((e) => e >= 2).length - 1;
    return SliderTheme(
      data: SliderThemeData(
        thumbShape: RoundSliderThumbShape(enabledThumbRadius: 5),
        trackHeight: 4,
        activeTrackColor: Colors.transparent,
        inactiveTrackColor: Colors.transparent,
        thumbColor: appTheme.accentColor,
        year2023: false,
      ),
      child: Slider(
        value: speed.clamp(2, playbackSpeeds.last).toDouble(),
        min: 2,
        max: playbackSpeeds.last,
        divisions: divisions > 0 ? divisions : null,
        label: "${speed}x",
        onChanged: (value) {
          context.read<PlayerProvider>().setSpeed(value);
        },
      ),
    );
  }

  Widget _playbackSpeedIndicator() {
    return Container(
      padding: EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: appTheme.backgroundSubColor.withAlpha(100),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Text(
        "${context.read<PlayerProvider>().state.speed}x",
        style: TextStyle(
          fontFamily: "Rubik",
          fontSize: 14,
        ),
      ),
    );
  }

  IgnorePointer _skipIndicators() {
    return IgnorePointer(
      ignoring: true,
      child: Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 100),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              AnimatedOpacity(
                duration: Duration(milliseconds: 400),
                curve: Curves.easeInOut,
                opacity: _showRewindAnim ? 1 : 0,
                child: Container(
                  padding: EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    // color: appTheme.backgroundSubColor.withAlpha(200),
                    borderRadius: BorderRadius.circular(25),
                  ),
                  child: Text(
                    "- ${(currentUserSettings?.skipDuration ?? 10) * skipCount}s",
                    style: TextStyle(
                      fontFamily: "Rubik",
                      fontSize: 23,
                    ),
                  ),
                ),
              ),
              AnimatedOpacity(
                duration: Duration(milliseconds: 400),
                opacity: _showForwardAnim ? 1 : 0,
                curve: Curves.easeInOut,
                child: Container(
                  padding: EdgeInsets.all(15),
                  decoration: BoxDecoration(
                    // color: appTheme.backgroundSubColor.withAlpha(200),
                    borderRadius: BorderRadius.circular(25),
                  ),
                  child: Text(
                    "+ ${(currentUserSettings?.skipDuration ?? 10) * skipCount}s",
                    style: TextStyle(
                      fontFamily: "Rubik",
                      fontSize: 23,
                    ),
                  ),
                ),
              )
            ],
          ),
        ),
      ),
    );
  }

  Container overlay() {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
            colors: [
              Color.fromARGB(220, 0, 0, 0),
              Colors.transparent,
            ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.0, 0.7]),
      ),
      child: Container(
        decoration: BoxDecoration(
            gradient: LinearGradient(
                colors: [
                  Color.fromARGB(220, 0, 0, 0),
                  Colors.transparent,
                ],
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                stops: [0.0, 0.7])),
      ),
    );
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(
        [DeviceOrientation.portraitUp, DeviceOrientation.landscapeRight, DeviceOrientation.landscapeLeft]);
    if (controller.duration != null && controller.duration! > 0) {
      //store the exact percentage of watched
      if (!widget.localSource) print("SAVED WATCH DURATION");
    }

    controller.removeListener(_listener);
    if (_pipEventListener != null && controller is BetterPlayerWrapper) {
      (controller as BetterPlayerWrapper).controller.removeEventsListener(_pipEventListener!);
      _pipEventListener = null;
    }
    // Leaving the page minimises; only the session's close() ends playback and
    // tears down the platform controller.
    if (PlayerSession.instance.controller != controller) controller.dispose();
    _controlsTimer?.cancel();
    _tapTimer?.cancel();

    AnimeStream.routeObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
