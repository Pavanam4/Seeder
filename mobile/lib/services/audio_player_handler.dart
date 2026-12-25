import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/track.dart';
import 'cloud_sync_service.dart';
import 'download_service.dart';
import 'group_jam_service.dart';
import 'music_service.dart';
import 'storage_service.dart';

class AudioPlayerHandler extends BaseAudioHandler with QueueHandler, SeekHandler {
  final AudioPlayer _player = AudioPlayer();
  final MusicService _musicService = MusicService();

  List<MusicTrack> _currentQueue = [];
  int _currentIndex = -1;
  int _playGeneration = 0;
  int _completedHandledForGeneration = -1;
  bool _isResolvingTrack = false;
  bool _isSeeking = false;
  static const String _lastPlaybackKeyPrefix = 'seeder_last_playback_';
  Duration? _pendingResumePosition;
  DateTime _lastLocalPersist = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastCloudPersist = DateTime.fromMillisecondsSinceEpoch(0);
  String? _activePlaybackUserId;

  String get _scopedLastPlaybackKey {
    final uid = CloudSyncService().userNotifier.value?.id;
    if (uid == null || uid.isEmpty) return '${_lastPlaybackKeyPrefix}guest';
    return '$_lastPlaybackKeyPrefix${uid.replaceAll(RegExp(r'[^a-zA-Z0-9_@.-]'), '_')}';
  }
  final ValueNotifier<String?> statusNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<bool> shuffleNotifier = ValueNotifier<bool>(false);
  /// 0 = off, 1 = repeat all, 2 = repeat one
  final ValueNotifier<int> repeatModeNotifier = ValueNotifier<int>(0);
  final Random _random = Random();

  AudioPlayer get player => _player;
  List<MusicTrack> get currentQueue => _currentQueue;
  int get currentIndex => _currentIndex;
  MusicTrack? get currentTrack =>
      _currentIndex >= 0 && _currentIndex < _currentQueue.length ? _currentQueue[_currentIndex] : null;
  MusicTrack? get nextTrack =>
      (_currentIndex >= 0 && _currentIndex + 1 < _currentQueue.length)
          ? _currentQueue[_currentIndex + 1]
          : null;

  AudioPlayerHandler() {
    _initAudioSession();
    DownloadService().init();
    GroupJamService().attachAudioHandler(this);
    _broadcastPlaybackState();
    _listenToPlayerEvents();
    _activePlaybackUserId = CloudSyncService().userNotifier.value?.id;
    _restoreLastPlayback();
    CloudSyncService().lastPlaybackNotifier.addListener(_onCloudPlaybackUpdated);
    CloudSyncService().userNotifier.addListener(_onUserChanged);
  }

  Future<void> _onUserChanged() async {
    final newUid = CloudSyncService().userNotifier.value?.id;
    if (newUid == _activePlaybackUserId) return;
    _activePlaybackUserId = newUid;
    // Account changed or signed out — clear previous account's active song & queue completely!
    _playGeneration++;
    _isResolvingTrack = false;
    _currentQueue = [];
    _currentIndex = -1;
    _pendingResumePosition = null;
    try {
      await _player.stop();
    } catch (_) {}
    mediaItem.add(null);
    queue.add(const []);
    _emitCurrentState();
    if (newUid != null && newUid.isNotEmpty) {
      await _restoreLastPlayback();
    }
  }

  Future<bool> _hasInternet() async {
    for (final host in const ['google.com', 'cloudflare.com', 'www.jiosaavn.com']) {
      try {
        final result = await InternetAddress.lookup(host)
            .timeout(const Duration(seconds: 3));
        if (result.isNotEmpty && result.first.rawAddress.isNotEmpty) {
          return true;
        }
      } catch (_) {}
    }
    return false;
  }

  Future<void> _restoreLastPlayback() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_scopedLastPlaybackKey);
      if (raw == null || raw.isEmpty || currentTrack != null) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (map['track'] is! Map<String, dynamic>) return;
      final track = MusicTrack.fromJson(map['track'] as Map<String, dynamic>);
      final posMs = (map['positionMs'] as num?)?.toInt() ?? 0;
      if (track.id.isEmpty) return;
      _currentQueue = [track];
      _currentIndex = 0;
      _pendingResumePosition = Duration(milliseconds: posMs > 0 ? posMs : 0);
      mediaItem.add(track.toMediaItem());
      _emitCurrentState();
    } catch (_) {}
  }

  void _onCloudPlaybackUpdated() {
    final cloud = CloudSyncService().lastPlaybackNotifier.value;
    if (cloud == null || _player.playing || _isResolvingTrack) return;
    if (currentTrack?.id == cloud.track.id &&
        _pendingResumePosition != null &&
        _pendingResumePosition!.inMilliseconds >= cloud.positionMs) {
      return;
    }
    _currentQueue = [cloud.track];
    _currentIndex = 0;
    _pendingResumePosition = Duration(milliseconds: cloud.positionMs > 0 ? cloud.positionMs : 0);
    mediaItem.add(cloud.track.toMediaItem());
    _emitCurrentState();
  }

  Future<void> _persistPlaybackState({bool force = false, bool pushCloud = false}) async {
    final track = currentTrack;
    if (track == null) return;
    final posMs = _player.position.inMilliseconds;
    final now = DateTime.now();

    if (force || now.difference(_lastLocalPersist).inSeconds >= 5) {
      _lastLocalPersist = now;
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          _scopedLastPlaybackKey,
          jsonEncode({
            'track': track.toJson(),
            'positionMs': posMs,
            'updatedAtMs': now.millisecondsSinceEpoch,
          }),
        );
      } catch (_) {}
    }

    if (pushCloud || now.difference(_lastCloudPersist).inSeconds >= 15) {
      _lastCloudPersist = now;
      CloudSyncService().pushPlaybackState(track, posMs);
    }
  }

  Future<void> _initAudioSession() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());
  }

  static const MethodChannel _widgetChannel =
      MethodChannel('com.seeder.seeder_player/updater');
  String _lastWidgetSig = '';

  void _syncHomeWidget(bool isPlaying) {
    final track = currentTrack;
    final title = track?.title ?? 'Seeder Music';
    final artist = track?.artist ?? 'Tap to open player';
    final artUrl = track?.thumbnailUrl ?? '';
    final sig = '$title|$artist|$isPlaying|$artUrl';
    if (sig == _lastWidgetSig) return;
    _lastWidgetSig = sig;
    _widgetChannel.invokeMethod('updateWidget', {
      'title': title,
      'artist': artist,
      'isPlaying': isPlaying,
      'artUrl': artUrl,
    }).catchError((_) => null);
  }

  void _emitCurrentState() {
    final isPlaying = _player.playing;
    _syncHomeWidget(isPlaying);
    final processingState = _player.processingState;
    final mappedState = (_isResolvingTrack && processingState == ProcessingState.idle)
        ? AudioProcessingState.loading
        : const {
            ProcessingState.idle: AudioProcessingState.idle,
            ProcessingState.loading: AudioProcessingState.loading,
            ProcessingState.buffering: AudioProcessingState.buffering,
            ProcessingState.ready: AudioProcessingState.ready,
            ProcessingState.completed: AudioProcessingState.completed,
          }[processingState]!;

    playbackState.add(playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        MediaControl.rewind,
        if (isPlaying) MediaControl.pause else MediaControl.play,
        MediaControl.fastForward,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.rewind,
        MediaAction.fastForward,
      },
      androidCompactActionIndices: const [0, 2, 4],
      processingState: mappedState,
      playing: isPlaying,
      updatePosition: _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _currentIndex,
    ));
  }

  bool _fallbackRetryInFlight = false;
  String? _lastFallbackRetryTrackId;

  void _broadcastPlaybackState() {
    _player.playbackEventStream.listen(
      (event) {
        debugPrint(
          '[SEEDER_AUDIO] event state=${event.processingState} playing=${_player.playing} pos=${_player.position.inMilliseconds}ms dur=${event.duration?.inMilliseconds}ms',
        );
        _emitCurrentState();
      },
      onError: (Object e, StackTrace st) {
        debugPrint('[SEEDER_AUDIO] playbackEventStream ERROR: $e');
        _handlePlaybackError();
      },
    );
    _player.playerStateStream.listen((state) {
      debugPrint(
        '[SEEDER_AUDIO] playerState playing=${state.playing} proc=${state.processingState}',
      );
      _emitCurrentState();
    });
  }

  Future<void> _handlePlaybackError() async {
    final track = currentTrack;
    final errorGen = _playGeneration;
    if (track == null ||
        _isResolvingTrack ||
        _fallbackRetryInFlight ||
        _lastFallbackRetryTrackId == track.id) {
      return;
    }
    _fallbackRetryInFlight = true;
    _lastFallbackRetryTrackId = track.id;
    try {
      final resumePos = _player.position;
      _musicService.invalidateStreamCache(track.id);
      final fallbacks = await _musicService.getFallbackStreamCandidates(
        track.id,
        fallbackQuery: '${track.title} ${track.artist}',
        allowCatalogFallback: !track.isPodcast,
      );
      if (_playGeneration != errorGen) return;
      for (final uri in fallbacks) {
        if (_playGeneration != errorGen || currentTrack?.id != track.id) return;
        try {
          await _player
              .setAudioSource(AudioSource.uri(uri), initialPosition: resumePos)
              .timeout(const Duration(seconds: 10));
          if (_playGeneration != errorGen || currentTrack?.id != track.id) return;
          mediaItem.add(track.toMediaItem(streamUri: uri));
          _player.play();
          return;
        } catch (_) {}
      }
    } finally {
      _fallbackRetryInFlight = false;
    }
  }

  void _listenToPlayerEvents() {
    // Sync real ExoPlayer duration into mediaItem (guarded so stale events never overwrite a new track)
    _player.durationStream.listen((realDuration) {
      final current = mediaItem.value;
      final active = currentTrack;
      if (realDuration != null &&
          realDuration > Duration.zero &&
          current != null &&
          active != null &&
          current.id == active.id &&
          current.duration != realDuration) {
        mediaItem.add(current.copyWith(duration: realDuration));
      }
    });

    // Persist playback position periodically while playing
    _player.positionStream.listen((pos) {
      if (_player.playing && pos.inSeconds > 0 && currentTrack != null) {
        _persistPlaybackState();
      }
    });

    // When track completes, handle Repeat One / Shuffle / Next / Auto-play related (once per track)
    _player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed &&
          !_isSeeking &&
          !_isResolvingTrack &&
          _completedHandledForGeneration != _playGeneration) {
        _completedHandledForGeneration = _playGeneration;
        if (repeatModeNotifier.value == 2) {
          _completedHandledForGeneration = -1;
          _player.seek(Duration.zero);
          _player.play();
        } else if (!GroupJamService().isGuestSyncActive) {
          skipToNext();
        }
      }
    });
  }

  void toggleShuffle() {
    shuffleNotifier.value = !shuffleNotifier.value;
    _emitCurrentState();
  }

  void cycleRepeatMode() {
    repeatModeNotifier.value = (repeatModeNotifier.value + 1) % 3;
    _emitCurrentState();
  }

  /// Quickly verify a stream URL actually responds with 200/206 before handing it to ExoPlayer.
  /// This prevents feeding dead/403/hanging URLs into just_audio (which can corrupt its state machine).
  Future<bool> _preflightStreamUrl(Uri uri) async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 4);
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 4));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1024');
      req.headers.set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Mobile Safari/537.36',
      );
      final res = await req.close().timeout(const Duration(seconds: 4));
      await res.drain<void>().catchError((_) {});
      final ok = res.statusCode == 200 || res.statusCode == 206;
      debugPrint('[SEEDER_AUDIO] preflight host=${uri.host} status=${res.statusCode}');
      return ok;
    } catch (e) {
      debugPrint('[SEEDER_AUDIO] preflight host=${uri.host} ERR=$e');
      return false;
    } finally {
      client.close(force: true);
    }
  }

  // Serializes setAudioSource/stop calls so just_audio never collides on its native player UUID.
  Future<void> _playerMutex = Future.value();
  Future<T> _runOnPlayer<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _playerMutex = _playerMutex.catchError((_) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  // Play a specific track with optional surrounding queue
  Future<bool> playTrack(MusicTrack track, [List<MusicTrack>? newQueue, Duration? initialPosition]) async {
    final generation = ++_playGeneration;
    _isResolvingTrack = true;
    _lastFallbackRetryTrackId = null;
    final startPos = initialPosition ?? Duration.zero;
    _pendingResumePosition = null;
    final allowCatalogFallback = !track.isPodcast;

    if (newQueue != null && newQueue.isNotEmpty) {
      _currentQueue = List.from(newQueue);
      _currentIndex = _currentQueue.indexWhere((t) => t.id == track.id);
      if (_currentIndex == -1) {
        _currentQueue.insert(0, track);
        _currentIndex = 0;
      }
    } else {
      _currentQueue = [track];
      _currentIndex = 0;
    }

    // Set lock screen media metadata and queue immediately, and broadcast loading state
    queue.add(_currentQueue.map((t) => t.toMediaItem()).toList());
    mediaItem.add(track.toMediaItem());
    _emitCurrentState();
    StorageService().addRecentTrack(track);

    // Silence previous track immediately via pause (never cut off stop() with a short timeout,
    // which causes just_audio's "Platform player already exists" bug!).
    await _runOnPlayer(() async {
      try {
        await _player.pause();
      } catch (_) {}
    });
    if (_playGeneration != generation) return false;

    // 0. Instant Offline Playback if track was downloaded locally (never touches network!)
    await DownloadService().init();
    if (_playGeneration != generation) return false;
    final localPath = DownloadService().getLocalPath(track.id);
    if (localPath != null) {
      try {
        final session = await AudioSession.instance;
        await session.setActive(true);
      } catch (_) {}
      if (_playGeneration != generation) return false;
      try {
        statusNotifier.value = null;
        final ok = await _runOnPlayer(() async {
          if (_playGeneration != generation) return false;
          await _player.setAudioSource(
            AudioSource.file(localPath),
            initialPosition: startPos > Duration.zero ? startPos : null,
          );
          return true;
        });
        if (!ok || _playGeneration != generation) return false;
        _isResolvingTrack = false;
        mediaItem.add(track.toMediaItem(streamUri: Uri.file(localPath)));
        if (GroupJamService().isHostSyncActive &&
            !GroupJamService().shouldSuppressAudioBroadcast) {
          final leadMs = await GroupJamService().onHostTrackReady(
            track,
            positionMs: startPos.inMilliseconds,
            isPlaying: true,
          );
          if (leadMs > 0) {
            await Future.delayed(Duration(milliseconds: leadMs));
            if (_playGeneration != generation) return false;
          }
        }
        _player.play();
        return true;
      } catch (_) {}
    }

    try {
      final session = await AudioSession.instance;
      await session.setActive(true);
    } catch (_) {}
    if (_playGeneration != generation) return false;

    // Extract playable audio stream candidates and try until one loads
    final candidates = await _musicService.getAudioStreamCandidates(
      track.id,
      fallbackQuery: '${track.title} ${track.artist}',
      allowCatalogFallback: allowCatalogFallback,
    );

    if (_playGeneration != generation) return false;
    if (candidates.isEmpty) {
      debugPrint('[SEEDER_AUDIO] no candidates for ${track.id}');
      _isResolvingTrack = false;
      final online = await _hasInternet();
      if (_playGeneration != generation) return false;
      statusNotifier.value = online
          ? (track.isPodcast
              ? 'Could not load podcast audio right now.'
              : 'Could not load this song right now. Try another track.')
          : 'Network error — no internet connection. Try your Downloaded Songs.';
      _emitCurrentState();
      return false;
    }

    Future<bool> tryPlayCandidates(List<Uri> uris) async {
      debugPrint('[SEEDER_AUDIO] tryPlayCandidates count=${uris.length} for ${track.id}');
      final failedHosts = <String>{};
      for (int i = 0; i < uris.length; i++) {
        final streamUri = uris[i];
        if (_playGeneration != generation) return true;
        if (streamUri.host.contains('googlevideo.com') &&
            failedHosts.contains(streamUri.host)) {
          debugPrint('[SEEDER_AUDIO] skipping cached failed host=${streamUri.host} (#$i)');
          continue;
        }
        try {
          // Verify URL responds 200/206 in pure Dart before touching ExoPlayer
          final reachable = await _preflightStreamUrl(streamUri);
          if (_playGeneration != generation) return true;
          if (!reachable) {
            if (streamUri.host.contains('googlevideo.com')) {
              failedHosts.add(streamUri.host);
            }
            continue;
          }

          debugPrint('[SEEDER_AUDIO] trying candidate #$i host=${streamUri.host} itag=${streamUri.queryParameters['itag']}');
          final loaded = await _runOnPlayer(() async {
            if (_playGeneration != generation) return false;
            await _player.setAudioSource(
              AudioSource.uri(streamUri),
              initialPosition: startPos > Duration.zero ? startPos : null,
            );
            return true;
          });
          if (!loaded || _playGeneration != generation) return true;
          _isResolvingTrack = false;
          statusNotifier.value = null;
          mediaItem.add(track.toMediaItem(streamUri: streamUri));
          debugPrint('[SEEDER_AUDIO] setAudioSource OK #$i, calling play()');
          if (GroupJamService().isHostSyncActive &&
              !GroupJamService().shouldSuppressAudioBroadcast) {
            final leadMs = await GroupJamService().onHostTrackReady(
              track,
              streamUri: streamUri.toString(),
              positionMs: startPos.inMilliseconds,
              isPlaying: true,
            );
            if (leadMs > 0) {
              await Future.delayed(Duration(milliseconds: leadMs));
              if (_playGeneration != generation) return true;
            }
          }
          _player.play();

          // Prefetch next 2 tracks in queue for instant skip
          for (int offset = 1; offset <= 2; offset++) {
            if (_currentIndex + offset < _currentQueue.length) {
              _musicService.prefetchStream(_currentQueue[_currentIndex + offset]);
            }
          }
          return true;
        } catch (e) {
          debugPrint('[SEEDER_AUDIO] candidate #$i FAILED: $e');
          if (streamUri.host.contains('googlevideo.com')) {
            failedHosts.add(streamUri.host);
          }
        }
      }
      return false;
    }

    if (await tryPlayCandidates(candidates)) return true;

    // Primary candidates all failed (e.g. 403 on googlevideo): invalidate cache & try fallbacks
    if (_playGeneration != generation) return false;
    _musicService.invalidateStreamCache(track.id);
    final fallbackCandidates = await _musicService.getFallbackStreamCandidates(
      track.id,
      fallbackQuery: '${track.title} ${track.artist}',
      allowCatalogFallback: allowCatalogFallback,
    );
    if (_playGeneration != generation) return false;
    if (fallbackCandidates.isNotEmpty && await tryPlayCandidates(fallbackCandidates)) {
      return true;
    }

    if (_playGeneration == generation) {
      _isResolvingTrack = false;
      final online = await _hasInternet();
      if (_playGeneration != generation) return false;
      statusNotifier.value = online
          ? (track.isPodcast
              ? 'Could not load podcast audio right now.'
              : 'Could not load this song right now. Try another track.')
          : 'Network error — no internet connection. Try your Downloaded Songs.';
      try {
        await _player.stop();
      } catch (_) {}
      _emitCurrentState();
    }
    return false;
  }

  Future<bool> _prepareAndPrewarmGuestSource(
    AudioSource source,
    Duration startPos,
    int generation,
  ) async {
    return await _runOnPlayer(() async {
      if (_playGeneration != generation) return false;
      try {
        await _player.setVolume(0.0);
        await _player.setAudioSource(
          source,
          initialPosition: startPos > Duration.zero ? startPos : null,
        );
        if (_playGeneration != generation) return false;
        // Silently prime AudioTrack + MediaCodec so scheduled play() hits 0ms delay
        unawaited(_player.play().catchError((_) {}));
        await Future.any([
          _player.playingStream.firstWhere((playing) => playing),
          Future.delayed(const Duration(milliseconds: 90)),
        ]);
        await _player.pause();
        await _player.seek(startPos > Duration.zero ? startPos : Duration.zero);
        return true;
      } finally {
        final restoreVol = GroupJamService().isGuestSyncActive || GroupJamService().isHostSyncActive
            ? GroupJamService().hostVolumeNotifier.value
            : 1.0;
        await _player.setVolume(restoreVol).catchError((_) {});
      }
    });
  }

  /// Prepares and pre-warms a synced track on a connected Guest device WITHOUT audible playback yet;
  /// GroupJamService triggers exact millisecond play() once Host & Guests align.
  Future<void> playSyncedAsGuest({
    required MusicTrack track,
    String? preResolvedStreamUrl,
    int initialPositionMs = 0,
  }) async {
    final generation = ++_playGeneration;
    _isResolvingTrack = true;
    _lastFallbackRetryTrackId = null;
    final startPos = Duration(milliseconds: initialPositionMs > 0 ? initialPositionMs : 0);
    _pendingResumePosition = null;
    _currentQueue = [track];
    _currentIndex = 0;

    queue.add([track.toMediaItem()]);
    mediaItem.add(track.toMediaItem());
    _emitCurrentState();

    await _runOnPlayer(() async {
      try {
        await _player.pause();
      } catch (_) {}
    });
    if (_playGeneration != generation) return;

    try {
      final session = await AudioSession.instance;
      await session.setActive(true);
    } catch (_) {}
    if (_playGeneration != generation) return;

    // 1. Offline file if present
    await DownloadService().init();
    final localPath = DownloadService().getLocalPath(track.id);
    if (localPath != null) {
      try {
        final ok = await _prepareAndPrewarmGuestSource(
          AudioSource.file(localPath),
          startPos,
          generation,
        );
        if (!ok || _playGeneration != generation) return;
        _isResolvingTrack = false;
        statusNotifier.value = null;
        mediaItem.add(track.toMediaItem(streamUri: Uri.file(localPath)));
        return;
      } catch (_) {}
    }

    // 2. Fast-path: use pre-resolved stream URL sent by Host
    if (preResolvedStreamUrl != null && preResolvedStreamUrl.startsWith('http')) {
      try {
        final uri = Uri.parse(preResolvedStreamUrl);
        final ok = await _prepareAndPrewarmGuestSource(
          AudioSource.uri(uri),
          startPos,
          generation,
        );
        if (!ok || _playGeneration != generation) return;
        _isResolvingTrack = false;
        statusNotifier.value = null;
        mediaItem.add(track.toMediaItem(streamUri: uri));
        return;
      } catch (_) {}
    }

    // 3. Fallback: extract stream candidates directly if Host stream was unreachable
    final candidates = await _musicService.getAudioStreamCandidates(
      track.id,
      fallbackQuery: '${track.title} ${track.artist}',
    );
    if (_playGeneration != generation) return;
    for (final uri in candidates) {
      if (_playGeneration != generation) return;
      try {
        final reachable = await _preflightStreamUrl(uri);
        if (!reachable || _playGeneration != generation) continue;
        final ok = await _prepareAndPrewarmGuestSource(
          AudioSource.uri(uri),
          startPos,
          generation,
        );
        if (!ok || _playGeneration != generation) return;
        _isResolvingTrack = false;
        statusNotifier.value = null;
        mediaItem.add(track.toMediaItem(streamUri: uri));
        return;
      } catch (_) {}
    }
    if (_playGeneration == generation) {
      _isResolvingTrack = false;
      _emitCurrentState();
    }
  }

  @override
  Future<void> play() async {
    if (_player.processingState == ProcessingState.idle &&
        currentTrack != null &&
        !_isResolvingTrack) {
      await playTrack(currentTrack!, _currentQueue, _pendingResumePosition);
      return;
    }
    if (GroupJamService().isHostSyncActive &&
        !GroupJamService().shouldSuppressAudioBroadcast) {
      final leadMs = GroupJamService().onHostPlayPauseSeek(
        isPlaying: true,
        positionMs: _player.position.inMilliseconds,
      );
      if (leadMs > 0) {
        await Future.delayed(Duration(milliseconds: leadMs));
      }
    }
    await _player.play();
  }

  @override
  Future<void> pause() async {
    if (GroupJamService().isHostSyncActive &&
        !GroupJamService().shouldSuppressAudioBroadcast) {
      GroupJamService().onHostPlayPauseSeek(
        isPlaying: false,
        positionMs: _player.position.inMilliseconds,
      );
    }
    await _player.pause();
    await _persistPlaybackState(force: true, pushCloud: true);
  }

  @override
  Future<void> seek(Duration position) async {
    _isSeeking = true;
    try {
      final realDur = _player.duration;
      var target = position < Duration.zero ? Duration.zero : position;
      if (realDur != null && realDur > const Duration(seconds: 1)) {
        final safeMax = realDur - const Duration(milliseconds: 350);
        if (target > safeMax) target = safeMax;
      }
      if (GroupJamService().isHostSyncActive &&
          !GroupJamService().shouldSuppressAudioBroadcast) {
        final wasPlaying = _player.playing;
        if (wasPlaying && GroupJamService().connectedDeviceCount > 1) {
          // Seek Host first so Host's own seek latency doesn't desync Guest countdown
          await _player.pause();
          await _player.seek(target);
          final leadMs = GroupJamService().onHostPlayPauseSeek(
            isPlaying: true,
            positionMs: target.inMilliseconds,
            isSeek: true,
          );
          if (leadMs > 0) {
            await Future.delayed(Duration(milliseconds: leadMs));
          }
          _player.play();
          return;
        }
        GroupJamService().onHostPlayPauseSeek(
          isPlaying: wasPlaying,
          positionMs: target.inMilliseconds,
          isSeek: true,
        );
      }
      await _player.seek(target);
    } finally {
      _isSeeking = false;
    }
  }

  @override
  Future<void> skipToNext() async {
    if (_currentQueue.isEmpty) return;

    // 1. Shuffle mode: pick a random track in queue (avoiding current if > 1)
    if (shuffleNotifier.value && _currentQueue.length > 1) {
      int nextIdx = _random.nextInt(_currentQueue.length);
      if (nextIdx == _currentIndex) {
        nextIdx = (nextIdx + 1) % _currentQueue.length;
      }
      _currentIndex = nextIdx;
      await playTrack(_currentQueue[_currentIndex], _currentQueue);
      return;
    }

    // 2. Normal next track in queue
    if (_currentIndex + 1 < _currentQueue.length) {
      _currentIndex++;
      await playTrack(_currentQueue[_currentIndex], _currentQueue);
      return;
    }

    // 3. Repeat All: wrap back to the start of the queue
    if (repeatModeNotifier.value == 1) {
      _currentIndex = 0;
      await playTrack(_currentQueue[0], _currentQueue);
      return;
    }

    // 4. End of queue / single random song: auto-fetch real related songs & keep playing!
    final seed = currentTrack;
    if (seed != null) {
      try {
        var related = seed.isPodcast
            ? await _musicService.searchPodcasts('${seed.artist} podcast', limit: 8)
            : await _musicService.getRelatedTracks(seed, limit: 15);
        related = related
            .where((t) => !_currentQueue.any((q) => _musicService.isSameSong(q, t)))
            .toList();
        if (related.isEmpty && !seed.isPodcast) {
          related = (await _musicService.getMadeForYouFeed())
              .where((t) => !_currentQueue.any((q) => _musicService.isSameSong(q, t)))
              .toList();
        }
        if (related.isNotEmpty) {
          final nextTrack = shuffleNotifier.value
              ? related[_random.nextInt(related.length)]
              : related.first;
          final updatedQueue = [..._currentQueue, ...related];
          _currentQueue = updatedQueue;
          _currentIndex = updatedQueue.indexWhere((t) => t.id == nextTrack.id);
          await playTrack(nextTrack, updatedQueue);
        }
      } catch (_) {}
    }
  }

  @override
  Future<void> skipToPrevious() async {
    if (_player.position.inSeconds > 3) {
      await _player.seek(Duration.zero);
    } else if (_currentIndex > 0) {
      _currentIndex--;
      await playTrack(_currentQueue[_currentIndex], _currentQueue);
    } else {
      await _player.seek(Duration.zero);
    }
  }

  @override
  Future<void> rewind() async {
    await seek(_player.position - const Duration(seconds: 10));
  }

  @override
  Future<void> fastForward() async {
    await seek(_player.position + const Duration(seconds: 10));
  }

  @override
  Future<void> stop() async {
    await _persistPlaybackState(force: true, pushCloud: true);
    _isResolvingTrack = false;
    await _player.stop();
    await super.stop();
  }

  // Android Auto / MediaBrowserService Support
  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    await DownloadService().init();
    final storage = StorageService();

    if (parentMediaId == AudioService.browsableRootId) {
      return const [
        MediaItem(
          id: 'auto_downloaded',
          title: 'Downloaded (Offline)',
          playable: false,
        ),
        MediaItem(
          id: 'auto_liked',
          title: 'Liked Songs',
          playable: false,
        ),
        MediaItem(
          id: 'auto_recent',
          title: 'Recently Played',
          playable: false,
        ),
        MediaItem(
          id: 'auto_playlists',
          title: 'Playlists',
          playable: false,
        ),
      ];
    }

    if (parentMediaId == 'auto_downloaded') {
      return DownloadService()
          .downloadedTracksNotifier
          .value
          .map((t) => t.toMediaItem())
          .toList();
    }

    if (parentMediaId == 'auto_liked') {
      final liked = await storage.getLikedTracks();
      return liked.map((t) => t.toMediaItem()).toList();
    }

    if (parentMediaId == 'auto_recent') {
      final recent = await storage.getRecentTracks();
      return recent.map((t) => t.toMediaItem()).toList();
    }

    if (parentMediaId == 'auto_playlists') {
      final playlists = await storage.getPlaylists();
      return playlists
          .map(
            (p) => MediaItem(
              id: 'auto_playlist_${p.id}',
              title: p.name,
              displaySubtitle: '${p.tracks.length} songs',
              artUri: (p.coverUrl != null && p.coverUrl!.isNotEmpty)
                  ? Uri.tryParse(p.coverUrl!)
                  : null,
              playable: false,
            ),
          )
          .toList();
    }

    if (parentMediaId.startsWith('auto_playlist_')) {
      final playlistId = parentMediaId.replaceFirst('auto_playlist_', '');
      final playlists = await storage.getPlaylists();
      for (final p in playlists) {
        if (p.id == playlistId) {
          return p.tracks.map((t) => t.toMediaItem()).toList();
        }
      }
    }

    return const [];
  }

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    await DownloadService().init();
    final storage = StorageService();

    final sources = <List<MusicTrack>>[
      DownloadService().downloadedTracksNotifier.value,
      await storage.getLikedTracks(),
      await storage.getRecentTracks(),
      ...(await storage.getPlaylists()).map((p) => p.tracks),
    ];

    for (final list in sources) {
      final idx = list.indexWhere((t) => t.id == mediaId);
      if (idx != -1) {
        await playTrack(list[idx], list);
        return;
      }
    }
  }

  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      final liked = await StorageService().getLikedTracks();
      if (liked.isNotEmpty) {
        await playTrack(liked.first, liked);
      }
      return;
    }
    final results = await _musicService.search(trimmed, limit: 10);
    if (results.isNotEmpty) {
      await playTrack(results.first, results);
    }
  }
}
