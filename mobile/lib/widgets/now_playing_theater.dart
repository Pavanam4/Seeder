import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:audio_service/audio_service.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../theme/app_theme.dart';
import '../models/track.dart';
import '../services/audio_player_handler.dart';
import '../services/download_service.dart';
import '../services/lyrics_service.dart';
import '../services/music_service.dart';
import '../services/storage_service.dart';
import 'add_to_playlist_sheet.dart';
import 'connect_devices_sheet.dart';

class NowPlayingTheater extends StatefulWidget {
  final AudioPlayerHandler audioHandler;

  const NowPlayingTheater({super.key, required this.audioHandler});

  @override
  State<NowPlayingTheater> createState() => _NowPlayingTheaterState();
}

class _NowPlayingTheaterState extends State<NowPlayingTheater> {
  bool _showLyrics = false;
  bool _showVideo = false;
  WebViewController? _webViewController;
  String? _loadedVideoForId;
  bool _isLoadingVideo = false;
  String? _videoError;
  bool? _lastSyncedPlaying;
  bool _videoRevealDone = false;
  Timer? _videoRevealTimer;
  final StorageService _storageService = StorageService();
  final MusicService _musicService = MusicService();
  final LyricsService _lyricsService = LyricsService();
  final ScrollController _lyricsScrollController = ScrollController();

  String? _loadedRelatedForId;
  List<MusicTrack> _relatedTracks = [];
  bool _isLoadingRelated = false;

  String? _loadedLyricsForId;
  LyricsResult? _lyricsResult;
  bool _isLoadingLyrics = false;
  int _lastActiveLyricIndex = -1;
  final GlobalKey _activeLyricKey = GlobalKey();
  double? _dragSeconds;

  @override
  void initState() {
    super.initState();
    _storageService.getLikedTracks();
  }

  @override
  void dispose() {
    _disposeVideoController();
    _lyricsScrollController.dispose();
    super.dispose();
  }

  void _disposeVideoController() {
    _videoRevealTimer?.cancel();
    _videoRevealTimer = null;
    _videoRevealDone = false;
    final c = _webViewController;
    _webViewController = null;
    _loadedVideoForId = null;
    _lastSyncedPlaying = null;
    if (c != null) {
      c.loadRequest(Uri.parse('about:blank')).catchError((_) {});
    }
  }

  Future<void> _loadVideoForItem(MediaItem item) async {
    if (DownloadService().isDownloaded(item.id)) {
      _disposeVideoController();
      if (mounted) setState(() => _showVideo = false);
      return;
    }
    if (_loadedVideoForId == item.id && _webViewController != null) return;
    _disposeVideoController();
    _loadedVideoForId = item.id;
    if (mounted) {
      setState(() {
        _isLoadingVideo = true;
        _videoError = null;
      });
    }

    try {
      final ytId = await _musicService.resolveYoutubeVideoId(
        item.id,
        fallbackQuery: '${item.title} ${item.artist ?? ''}',
      );
      if (!mounted || !_showVideo || _loadedVideoForId != item.id) return;
      if (ytId == null) {
        setState(() {
          _isLoadingVideo = false;
          _videoError = 'Video unavailable for this track.';
        });
        return;
      }

      final startSec = widget.audioHandler.player.position.inSeconds;
      final shouldPlay = widget.audioHandler.player.playing;
      const appOrigin = 'https://seeder.play';
      final html = '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>
  html, body { margin: 0; padding: 0; background: #000; width: 100%; height: 100%; overflow: hidden; }
  #wrap { position: fixed; inset: 0; overflow: hidden; background: #000; }
  #ytplayer { width: 100%; height: 100%; border: 0; pointer-events: none; transform: scale(1.08); transform-origin: center center; }
</style>
</head>
<body>
  <div id="wrap"><div id="ytplayer"></div></div>
  <script src="https://www.youtube.com/iframe_api"></script>
  <script>
    var player;
    var pendingPlay = ${shouldPlay ? 'true' : 'false'};
    var pendingSeek = $startSec;

    function onYouTubeIframeAPIReady() {
      player = new YT.Player('ytplayer', {
        videoId: '$ytId',
        host: 'https://www.youtube-nocookie.com',
        playerVars: {
          autoplay: ${shouldPlay ? 1 : 0},
          mute: 1,
          controls: 0,
          disablekb: 1,
          fs: 0,
          rel: 0,
          modestbranding: 1,
          playsinline: 1,
          iv_load_policy: 3,
          start: $startSec,
          origin: '$appOrigin'
        },
        events: {
          onReady: function(e) {
            try {
              e.target.mute();
              if (pendingSeek > 0) e.target.seekTo(pendingSeek, true);
              if (pendingPlay) e.target.playVideo();
            } catch (_) {}
          }
        }
      });
    }

    function seederCmd(func, args) {
      if (func === 'playVideo') pendingPlay = true;
      if (func === 'pauseVideo') pendingPlay = false;
      if (!player || typeof player[func] !== 'function') return;
      try {
        player[func].apply(player, args || []);
      } catch (_) {}
    }

    function seederSeek(sec) {
      pendingSeek = sec;
      if (player && typeof player.seekTo === 'function') {
        try { player.seekTo(sec, true); } catch (_) {}
      }
    }
  </script>
</body>
</html>
''';

      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.black)
        ..setUserAgent(
          'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36',
        )
        ..loadHtmlString(html, baseUrl: appOrigin);

      if (!mounted || !_showVideo || _loadedVideoForId != item.id) return;
      _lastSyncedPlaying = widget.audioHandler.player.playing;
      _videoRevealTimer?.cancel();
      _videoRevealDone = false;
      setState(() {
        _webViewController = controller;
        _isLoadingVideo = false;
      });
      // Keep a sleek blurred cover preview over the WebView for the first 8s
      // so YouTube's initial title/overlay fades out behind the blur.
      _videoRevealTimer = Timer(const Duration(seconds: 8), () {
        if (mounted && _showVideo && _loadedVideoForId == item.id) {
          setState(() => _videoRevealDone = true);
        }
      });
    } catch (_) {
      if (mounted && _loadedVideoForId == item.id) {
        setState(() {
          _isLoadingVideo = false;
          _videoError = 'Could not load video right now.';
        });
      }
    }
  }

  void _syncVideoPlayback(bool isPlaying) {
    final vc = _webViewController;
    if (vc == null || _lastSyncedPlaying == isPlaying) return;
    _lastSyncedPlaying = isPlaying;
    vc.runJavaScript(isPlaying ? "seederCmd('playVideo');" : "seederCmd('pauseVideo');").catchError((_) {});
  }

  void _seekVideoTo(double seconds) {
    final vc = _webViewController;
    if (vc == null || !_showVideo) return;
    _videoRevealTimer?.cancel();
    if (mounted) {
      setState(() => _videoRevealDone = false);
    }
    vc.runJavaScript('seederSeek(${seconds.floor()});').catchError((_) {});
    _videoRevealTimer = Timer(const Duration(seconds: 7), () {
      if (mounted && _showVideo) {
        setState(() => _videoRevealDone = true);
      }
    });
  }

  Widget _buildModeSwitcher(MediaItem mediaItem, {bool compact = false}) {
    final isDownloaded = DownloadService().isDownloaded(mediaItem.id);
    final items = isDownloaded
        ? const [
            (mode: 'cover', icon: Icons.music_note_rounded, label: 'Cover'),
            (mode: 'lyrics', icon: Icons.mic_rounded, label: 'Lyrics'),
          ]
        : const [
            (mode: 'cover', icon: Icons.music_note_rounded, label: 'Cover'),
            (mode: 'video', icon: Icons.videocam_rounded, label: 'Video'),
            (mode: 'lyrics', icon: Icons.mic_rounded, label: 'Lyrics'),
          ];
    final activeMode = (_showVideo && !isDownloaded) ? 'video' : (_showLyrics ? 'lyrics' : 'cover');

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: items.map((item) {
          final isActive = activeMode == item.mode;
          return GestureDetector(
            onTap: () {
              if (isActive) return;
              if (item.mode == 'cover') {
                setState(() {
                  _showVideo = false;
                  _showLyrics = false;
                });
                _disposeVideoController();
              } else if (item.mode == 'video') {
                setState(() {
                  _showVideo = true;
                  _showLyrics = false;
                });
                _loadVideoForItem(mediaItem);
              } else {
                setState(() {
                  _showLyrics = true;
                  _showVideo = false;
                });
                _disposeVideoController();
                if (_loadedLyricsForId != mediaItem.id) {
                  _loadLyrics(mediaItem);
                }
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 14 : 18,
                vertical: compact ? 6 : 8,
              ),
              decoration: BoxDecoration(
                color: isActive ? AppTheme.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    item.icon,
                    size: compact ? 13 : 15,
                    color: isActive ? Colors.white : AppTheme.textSecondary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    item.label,
                    style: TextStyle(
                      fontSize: compact ? 11.5 : 12.5,
                      fontWeight: FontWeight.w700,
                      color: isActive ? Colors.white : AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildVideoStage(MediaItem mediaItem) {
    if (_isLoadingVideo) {
      return Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.black54,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppTheme.border),
        ),
        child: const AspectRatio(
          aspectRatio: 16 / 9,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: AppTheme.accent),
                SizedBox(height: 12),
                Text(
                  'Loading video...',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 13, fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 4),
                Text(
                  'First load may take a moment on slow internet',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_videoError != null || _webViewController == null) {
      return Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppTheme.border),
        ),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.videocam_off_rounded, color: AppTheme.textMuted, size: 36),
                  const SizedBox(height: 8),
                  Text(
                    _videoError ?? 'Video unavailable',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        width: double.infinity,
        color: Colors.black,
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: WebViewWidget(controller: _webViewController!),
              ),
              IgnorePointer(
                ignoring: _videoRevealDone,
                child: AnimatedOpacity(
                  opacity: _videoRevealDone ? 0.0 : 1.0,
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (mediaItem.artUri != null)
                        CachedNetworkImage(
                          imageUrl: mediaItem.artUri.toString(),
                          fit: BoxFit.cover,
                        ),
                      BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.38),
                        ),
                      ),
                      const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: Colors.white,
                              ),
                            ),
                            SizedBox(height: 10),
                            Text(
                              'Preparing video...',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _loadLyrics(MediaItem item, {bool force = false}) async {
    if (!force && _loadedLyricsForId == item.id) return;
    _loadedLyricsForId = item.id;
    _lastActiveLyricIndex = -1;
    if (mounted) setState(() => _isLoadingLyrics = true);

    final result = await _lyricsService.fetchLyrics(
      trackId: item.id,
      title: item.title,
      artist: item.artist ?? '',
      durationSeconds: item.duration?.inSeconds ?? 0,
    );

    if (mounted && _loadedLyricsForId == item.id) {
      setState(() {
        _lyricsResult = result;
        _isLoadingLyrics = false;
      });
    }
  }

  Future<void> _loadRelatedTracks(MediaItem item) async {
    if (_loadedRelatedForId == item.id) return;
    _loadedRelatedForId = item.id;
    if (mounted) setState(() => _isLoadingRelated = true);

    try {
      final seed = MusicTrack(
        id: item.id,
        title: item.title,
        artist: (item.artist ?? '').trim(),
        album: item.album ?? 'Single',
        duration: _formatDuration(item.duration ?? const Duration(minutes: 3)),
        durationSeconds: item.duration?.inSeconds ?? 180,
        thumbnailUrl: item.artUri?.toString() ?? '',
        youtubeUrl: 'https://www.youtube.com/watch?v=${item.id}',
      );
      final tracks = await _musicService.getRelatedTracks(seed, limit: 15);
      if (mounted && _loadedRelatedForId == item.id) {
        setState(() {
          _relatedTracks = tracks;
          _isLoadingRelated = false;
        });
      }
    } catch (_) {
      if (mounted && _loadedRelatedForId == item.id) {
        setState(() => _isLoadingRelated = false);
      }
    }
  }

  String _formatDuration(Duration d) {
    final mins = d.inMinutes;
    final secs = d.inSeconds % 60;
    return '$mins:${secs < 10 ? '0' : ''}$secs';
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final viewPadding = MediaQueryData.fromView(View.of(context)).padding;
    final bottomPadding = viewPadding.bottom > 0 ? viewPadding.bottom : mediaQuery.padding.bottom;

    return LayoutBuilder(
      builder: (context, constraints) {
        final viewportHeight = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : mediaQuery.size.height;

        return StreamBuilder<MediaItem?>(
      stream: widget.audioHandler.mediaItem,
      builder: (context, mediaSnapshot) {
        final mediaItem = mediaSnapshot.data;
        if (mediaItem == null) return const SizedBox.shrink();

        if (_loadedRelatedForId != mediaItem.id) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _loadRelatedTracks(mediaItem);
          });
        }
        if (_showLyrics && _loadedLyricsForId != mediaItem.id) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _loadLyrics(mediaItem);
          });
        }
        final isCurrentDownloaded = DownloadService().isDownloaded(mediaItem.id);
        if (_showVideo && isCurrentDownloaded) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _showVideo) {
              _disposeVideoController();
              setState(() => _showVideo = false);
            }
          });
        } else if (_showVideo && !isCurrentDownloaded && _loadedVideoForId != mediaItem.id) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _loadVideoForItem(mediaItem);
          });
        }

        return StreamBuilder<PlaybackState>(
          stream: widget.audioHandler.playbackState,
          builder: (context, stateSnapshot) {
            final isPlaying = stateSnapshot.data?.playing ?? false;
            if (_showVideo) {
              _syncVideoPlayback(isPlaying);
            }
            final processingState =
                stateSnapshot.data?.processingState ?? AudioProcessingState.idle;
            final isLoading =
                processingState == AudioProcessingState.loading ||
                processingState == AudioProcessingState.buffering;
            final position = stateSnapshot.data?.position ?? Duration.zero;
            final duration = mediaItem.duration ?? Duration.zero;
            final isLandscape = constraints.maxWidth > constraints.maxHeight * 1.15;

            if (isLandscape) {
              return _buildLandscapeTheater(
                context: context,
                mediaItem: mediaItem,
                isPlaying: isPlaying,
                isLoading: isLoading,
                position: position,
                duration: duration,
                viewportHeight: viewportHeight,
              );
            }

            return Container(
              height: viewportHeight,
              width: double.infinity,
              color: AppTheme.background,
              child: Stack(
                children: [
                  // Ambient blurred background using album artwork
                  if (mediaItem.artUri != null)
                    Positioned.fill(
                      child: Opacity(
                        opacity: 0.28,
                        child: CachedNetworkImage(
                          imageUrl: mediaItem.artUri.toString(),
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),

                  Positioned.fill(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 55, sigmaY: 55),
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withValues(alpha: 0.65),
                              AppTheme.background.withValues(alpha: 0.90),
                              AppTheme.background,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Scrollable Viewport: Full-screen Player + Related Songs below
                  SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: viewportHeight,
                          child: Column(
                            children: [
                      // 1. Top Header Bar (clean, uncluttered)
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32, color: Colors.white),
                              onPressed: () => Navigator.pop(context),
                            ),
                            const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.graphic_eq_rounded, size: 13, color: AppTheme.accent),
                                SizedBox(width: 6),
                                Text(
                                  'NOW PLAYING',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.4,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            const ConnectDevicesButton(compact: true),
                          ],
                        ),
                      ),

                      // Slim edge-to-edge strip when connected through Ramp
                      const RampStatusStrip(
                        margin: EdgeInsets.only(bottom: 4),
                      ),

                      // Clean Centered Mode Switcher: Cover | Video | Lyrics
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: _buildModeSwitcher(mediaItem),
                      ),

                      // 2. Center Stage (Album Cover, Synced Lyrics, or On-Demand Video)
                      Expanded(
                        child: Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: _showVideo ? 16 : 24,
                              vertical: 8,
                            ),
                            child: _showVideo
                                ? _buildVideoStage(mediaItem)
                                : _showLyrics
                                    ? _buildCompactLyricsCard(mediaItem)
                                    : _buildAlbumCoverStage(mediaItem, isPlaying, viewportHeight),
                          ),
                        ),
                      ),

                      // 3. Elevated Bottom Controls (Comfortably above gesture pill / bottom edge)
                      Container(
                        padding: EdgeInsets.fromLTRB(
                          24,
                          4,
                          24,
                          math.max(bottomPadding, 12) + 52,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Song Title + Artist + Heart
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        mediaItem.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w800,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        mediaItem.artist ?? 'Unknown Artist',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          color: AppTheme.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.playlist_add_rounded,
                                    color: AppTheme.textSecondary,
                                    size: 26,
                                  ),
                                  tooltip: 'Add to playlist',
                                  onPressed: () {
                                    final current = widget.audioHandler.currentTrack;
                                    final track = (current != null && current.id == mediaItem.id)
                                        ? current
                                        : _mediaItemToTrack(mediaItem);
                                    showAddToPlaylistSheet(context, track);
                                  },
                                ),
                                ValueListenableBuilder<List<MusicTrack>>(
                                  valueListenable: _storageService.likedTracksNotifier,
                                  builder: (context, likedTracks, _) {
                                    final isLiked = likedTracks.any((t) => t.id == mediaItem.id);
                                    return IconButton(
                                      icon: Icon(
                                        isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                        color: isLiked ? const Color(0xFFEF4444) : AppTheme.textSecondary,
                                        size: 28,
                                      ),
                                      onPressed: () async {
                                        final current = widget.audioHandler.currentTrack;
                                        final track = (current != null && current.id == mediaItem.id)
                                            ? current
                                            : _mediaItemToTrack(mediaItem);
                                        await _storageService.toggleLike(track);
                                      },
                                    );
                                  },
                                ),
                              ],
                            ),

                            const SizedBox(height: 10),

                            // Scrubber Progress Slider & Time Labels (live position, seek on release)
                            StreamBuilder<Duration>(
                              stream: widget.audioHandler.player.positionStream,
                              initialData: widget.audioHandler.player.position,
                              builder: (context, posSnapshot) {
                                final realDur = widget.audioHandler.player.duration ?? duration;
                                final maxSecs = realDur.inSeconds.toDouble() > 0 ? realDur.inSeconds.toDouble() : 1.0;
                                final livePos = posSnapshot.data ?? position;
                                final displaySecs = (_dragSeconds ?? livePos.inSeconds.toDouble()).clamp(0.0, maxSecs);
                                final displayDuration = Duration(seconds: displaySecs.round());

                                return Column(
                                  children: [
                                    SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 3.5,
                                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                        activeTrackColor: AppTheme.accent,
                                        inactiveTrackColor: Colors.white24,
                                        thumbColor: Colors.white,
                                      ),
                                      child: Slider(
                                        value: displaySecs,
                                        max: maxSecs,
                                        onChanged: (val) {
                                          setState(() => _dragSeconds = val);
                                        },
                                        onChangeEnd: (val) {
                                          setState(() => _dragSeconds = null);
                                          widget.audioHandler.seek(Duration(seconds: val.round()));
                                          _seekVideoTo(val);
                                        },
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 4),
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(_formatDuration(displayDuration), style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                                          Text(_formatDuration(realDur), style: const TextStyle(fontSize: 11, color: AppTheme.textMuted)),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),

                            const SizedBox(height: 16),

                            // 5 Transport Controls
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                ValueListenableBuilder<bool>(
                                  valueListenable: widget.audioHandler.shuffleNotifier,
                                  builder: (_, isShuffle, __) => IconButton(
                                    icon: Icon(
                                      Icons.shuffle_rounded,
                                      size: 24,
                                      color: isShuffle ? AppTheme.accent : AppTheme.textSecondary,
                                    ),
                                    onPressed: () => widget.audioHandler.toggleShuffle(),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.skip_previous_rounded, size: 36, color: Colors.white),
                                  onPressed: () => widget.audioHandler.skipToPrevious(),
                                ),

                                // Main Play / Pause / Loading Circle in Cyber Violet Accent
                                GestureDetector(
                                  onTap: isLoading
                                      ? null
                                      : () {
                                          if (isPlaying) {
                                            widget.audioHandler.pause();
                                          } else {
                                            widget.audioHandler.play();
                                          }
                                        },
                                  child: Container(
                                    width: 62,
                                    height: 62,
                                    decoration: BoxDecoration(
                                      color: AppTheme.accent,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: AppTheme.accent.withValues(alpha: 0.45),
                                          blurRadius: 18,
                                          offset: const Offset(0, 5),
                                        ),
                                      ],
                                    ),
                                    child: Center(
                                      child: isLoading
                                          ? const SizedBox(
                                              width: 28,
                                              height: 28,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 3,
                                                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                              ),
                                            )
                                          : Icon(
                                              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                              color: Colors.white,
                                              size: 34,
                                            ),
                                    ),
                                  ),
                                ),

                                IconButton(
                                  icon: const Icon(Icons.skip_next_rounded, size: 36, color: Colors.white),
                                  onPressed: () => widget.audioHandler.skipToNext(),
                                ),
                                ValueListenableBuilder<int>(
                                  valueListenable: widget.audioHandler.repeatModeNotifier,
                                  builder: (_, repeatMode, __) => IconButton(
                                    icon: Icon(
                                      repeatMode == 2 ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                                      size: 24,
                                      color: repeatMode == 0 ? AppTheme.textSecondary : AppTheme.accent,
                                    ),
                                    onPressed: () => widget.audioHandler.cycleRepeatMode(),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                        // Related Songs Section below player
                        Padding(
                          padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPadding + 32),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Related Songs',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'More like "${mediaItem.title}"',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                              ),
                              const SizedBox(height: 14),
                              if (_isLoadingRelated)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 28),
                                  child: Center(child: CircularProgressIndicator(color: AppTheme.accent)),
                                )
                              else if (_relatedTracks.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 20),
                                  child: Text(
                                    'No related songs found.',
                                    style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
                                  ),
                                )
                              else
                                ListView.separated(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  itemCount: _relatedTracks.length,
                                  separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1),
                                  itemBuilder: (context, index) {
                                    final track = _relatedTracks[index];
                                    return ListTile(
                                      contentPadding: const EdgeInsets.symmetric(vertical: 4),
                                      leading: ClipRRect(
                                        borderRadius: BorderRadius.circular(8),
                                        child: CachedNetworkImage(
                                          imageUrl: track.thumbnailUrl,
                                          width: 48,
                                          height: 48,
                                          fit: BoxFit.cover,
                                          errorWidget: (_, __, ___) => Container(
                                            width: 48,
                                            height: 48,
                                            color: AppTheme.surface,
                                          ),
                                        ),
                                      ),
                                      title: Text(
                                        track.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                      subtitle: Text(
                                        track.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                      ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              icon: const Icon(
                                                Icons.playlist_add_rounded,
                                                size: 20,
                                                color: AppTheme.textMuted,
                                              ),
                                              onPressed: () => showAddToPlaylistSheet(context, track),
                                            ),
                                            ValueListenableBuilder<List<MusicTrack>>(
                                              valueListenable: _storageService.likedTracksNotifier,
                                              builder: (context, likedTracks, _) {
                                                final isLiked = likedTracks.any((t) => t.id == track.id);
                                                return IconButton(
                                                  icon: Icon(
                                                    isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                                    size: 20,
                                                    color: isLiked ? const Color(0xFFEF4444) : AppTheme.textMuted,
                                                  ),
                                                  onPressed: () => _storageService.toggleLike(track),
                                                );
                                              },
                                            ),
                                            Text(
                                              track.duration,
                                              style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                                            ),
                                          ],
                                        ),
                                        onTap: () => widget.audioHandler.playTrack(track, _relatedTracks),
                                        onLongPress: () => showAddToPlaylistSheet(context, track),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Positioned.fill(
                    child: RampFloatingSpeakerControl(),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
      },
    );
  }

  MusicTrack _mediaItemToTrack(MediaItem mediaItem) {
    return MusicTrack(
      id: mediaItem.id,
      title: mediaItem.title,
      artist: mediaItem.artist ?? 'Unknown Artist',
      album: mediaItem.album ?? 'Single',
      duration: _formatDuration(mediaItem.duration ?? const Duration(minutes: 3)),
      durationSeconds: mediaItem.duration?.inSeconds ?? 180,
      thumbnailUrl: mediaItem.artUri?.toString() ?? '',
      youtubeUrl: mediaItem.extras?['youtubeUrl']?.toString() ??
          'https://www.youtube.com/watch?v=${mediaItem.id}',
    );
  }

  Widget _buildAlbumCoverStage(MediaItem mediaItem, bool isPlaying, double screenHeight) {
    // Dynamic sizing responsive to phone screen height
    final double artSize = (screenHeight * 0.34).clamp(210.0, 295.0);

    return Container(
      width: artSize,
      height: artSize,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: AppTheme.accent.withValues(alpha: 0.25),
            blurRadius: 32,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.7),
            blurRadius: 20,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: CachedNetworkImage(
          imageUrl: mediaItem.artUri?.toString() ?? '',
          fit: BoxFit.cover,
          errorWidget: (_, __, ___) => Container(
            color: AppTheme.surfaceLight,
            child: const Icon(Icons.music_note, size: 80, color: AppTheme.textMuted),
          ),
        ),
      ),
    );
  }

  Widget _buildLandscapeTheater({
    required BuildContext context,
    required MediaItem mediaItem,
    required bool isPlaying,
    required bool isLoading,
    required Duration position,
    required Duration duration,
    required double viewportHeight,
  }) {
    return Container(
      height: viewportHeight,
      width: double.infinity,
      color: AppTheme.background,
      child: Stack(
        children: [
          if (mediaItem.artUri != null)
            Positioned.fill(
              child: Opacity(
                opacity: 0.28,
                child: CachedNetworkImage(
                  imageUrl: mediaItem.artUri.toString(),
                  fit: BoxFit.cover,
                ),
              ),
            ),
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 55, sigmaY: 55),
              child: Container(
                color: AppTheme.background.withValues(alpha: 0.78),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Row(
                children: [
                  // Left Column: Header + Cover Art / Video (bigger in Car Mode!) / Lyrics
                  Expanded(
                    flex: _showVideo ? 6 : 4,
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30, color: Colors.white),
                              onPressed: () => Navigator.pop(context),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppTheme.surface.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: AppTheme.border),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.directions_car_rounded, size: 13, color: Color(0xFFFBBF24)),
                                  SizedBox(width: 5),
                                  Text(
                                    'CAR MODE',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.0,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const ConnectDevicesButton(compact: true),
                          ],
                        ),
                        const RampStatusStrip(
                          margin: EdgeInsets.only(bottom: 2),
                        ),
                        _buildModeSwitcher(mediaItem, compact: true),
                        const SizedBox(height: 8),
                        Expanded(
                          child: Center(
                            child: _showVideo
                                ? _buildVideoStage(mediaItem)
                                : _showLyrics
                                    ? _buildCompactLyricsCard(mediaItem)
                                    : AspectRatio(
                                        aspectRatio: 1,
                                        child: ClipRRect(
                                      borderRadius: BorderRadius.circular(18),
                                      child: mediaItem.artUri != null
                                          ? CachedNetworkImage(
                                              imageUrl: mediaItem.artUri.toString(),
                                              fit: BoxFit.cover,
                                              errorWidget: (_, __, ___) => Container(
                                                color: AppTheme.surfaceLight,
                                                child: const Icon(Icons.music_note, size: 64, color: AppTheme.accent),
                                              ),
                                            )
                                          : Container(
                                              color: AppTheme.surfaceLight,
                                              child: const Icon(Icons.music_note, size: 64, color: AppTheme.accent),
                                            ),
                                    ),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 22),

                  // Right Column: Track Info + Big Car Controls + Quick Queue
                  Expanded(
                    flex: 5,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    mediaItem.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    mediaItem.artist ?? 'Unknown Artist',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      color: AppTheme.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ValueListenableBuilder<List<MusicTrack>>(
                              valueListenable: _storageService.likedTracksNotifier,
                              builder: (_, likedTracks, __) {
                                final isLiked = likedTracks.any((t) => t.id == mediaItem.id);
                                return IconButton(
                                  icon: Icon(
                                    isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                    color: isLiked ? const Color(0xFFEF4444) : Colors.white70,
                                    size: 28,
                                  ),
                                  onPressed: () {
                                    final track = widget.audioHandler.currentTrack;
                                    if (track != null) _storageService.toggleLike(track);
                                  },
                                );
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.playlist_add_rounded, color: Colors.white70, size: 28),
                              onPressed: () {
                                final track = widget.audioHandler.currentTrack;
                                if (track != null) showAddToPlaylistSheet(context, track);
                              },
                            ),
                          ],
                        ),

                        const SizedBox(height: 10),

                        // Seek Slider + Times (seek on release)
                        StreamBuilder<Duration>(
                          stream: widget.audioHandler.player.positionStream,
                          initialData: widget.audioHandler.player.position,
                          builder: (context, posSnapshot) {
                            final realDur = widget.audioHandler.player.duration ?? duration;
                            final maxSecs = realDur.inSeconds.toDouble() > 0 ? realDur.inSeconds.toDouble() : 1.0;
                            final livePos = posSnapshot.data ?? position;
                            final displaySecs = (_dragSeconds ?? livePos.inSeconds.toDouble()).clamp(0.0, maxSecs);
                            final displayDuration = Duration(seconds: displaySecs.round());

                            return Column(
                              children: [
                                SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 4,
                                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                                    activeTrackColor: AppTheme.accent,
                                    inactiveTrackColor: Colors.white24,
                                    thumbColor: Colors.white,
                                  ),
                                  child: Slider(
                                    value: displaySecs,
                                    min: 0.0,
                                    max: maxSecs,
                                    onChanged: (val) => setState(() => _dragSeconds = val),
                                    onChangeEnd: (val) {
                                      setState(() => _dragSeconds = null);
                                      widget.audioHandler.seek(Duration(seconds: val.round()));
                                      _seekVideoTo(val);
                                    },
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(_formatDuration(displayDuration), style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                                      Text(_formatDuration(realDur), style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                                    ],
                                  ),
                                ),
                              ],
                            );
                          },
                        ),

                        const SizedBox(height: 10),

                        // Big Car-Friendly Transport Controls
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            ValueListenableBuilder<bool>(
                              valueListenable: widget.audioHandler.shuffleNotifier,
                              builder: (_, isShuffle, __) => IconButton(
                                icon: Icon(
                                  Icons.shuffle_rounded,
                                  size: 26,
                                  color: isShuffle ? AppTheme.accent : AppTheme.textSecondary,
                                ),
                                onPressed: () => widget.audioHandler.toggleShuffle(),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.skip_previous_rounded, size: 44, color: Colors.white),
                              onPressed: () => widget.audioHandler.skipToPrevious(),
                            ),
                            GestureDetector(
                              onTap: isLoading
                                  ? null
                                  : () {
                                      if (isPlaying) {
                                        widget.audioHandler.pause();
                                      } else {
                                        widget.audioHandler.play();
                                      }
                                    },
                              child: Container(
                                width: 72,
                                height: 72,
                                decoration: BoxDecoration(
                                  color: AppTheme.accent,
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppTheme.accent.withValues(alpha: 0.45),
                                      blurRadius: 18,
                                      offset: const Offset(0, 5),
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: isLoading
                                      ? const SizedBox(
                                          width: 30,
                                          height: 30,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 3.2,
                                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                                          ),
                                        )
                                      : Icon(
                                          isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                          color: Colors.white,
                                          size: 40,
                                        ),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.skip_next_rounded, size: 44, color: Colors.white),
                              onPressed: () => widget.audioHandler.skipToNext(),
                            ),
                            ValueListenableBuilder<int>(
                              valueListenable: widget.audioHandler.repeatModeNotifier,
                              builder: (_, repeatMode, __) => IconButton(
                                icon: Icon(
                                  repeatMode == 2 ? Icons.repeat_one_rounded : Icons.repeat_rounded,
                                  size: 26,
                                  color: repeatMode == 0 ? AppTheme.textSecondary : AppTheme.accent,
                                ),
                                onPressed: () => widget.audioHandler.cycleRepeatMode(),
                              ),
                            ),
                          ],
                        ),

                        if (_relatedTracks.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          SizedBox(
                            height: 46,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: _relatedTracks.take(8).length,
                              separatorBuilder: (_, __) => const SizedBox(width: 8),
                              itemBuilder: (_, idx) {
                                final t = _relatedTracks[idx];
                                return ActionChip(
                                  backgroundColor: AppTheme.surfaceLight,
                                  side: const BorderSide(color: AppTheme.border),
                                  avatar: const Icon(Icons.play_arrow_rounded, size: 16, color: AppTheme.accent),
                                  label: ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 150),
                                    child: Text(
                                      t.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  onPressed: () => widget.audioHandler.playTrack(t, _relatedTracks),
                                );
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Positioned.fill(
            child: RampFloatingSpeakerControl(),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactLyricsCard(MediaItem mediaItem) {
    final result = _lyricsResult;

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 320),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.accent.withValues(alpha: 0.25), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.lyrics_rounded, size: 16, color: AppTheme.accent),
                  const SizedBox(width: 8),
                  Text(
                    result != null && result.isSynced ? 'SYNCED LYRICS' : 'LYRICS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.accent.withValues(alpha: 0.9),
                      letterSpacing: 1.1,
                    ),
                  ),
                ],
              ),
              if (!_isLoadingLyrics)
                InkWell(
                  onTap: () => _loadLyrics(mediaItem, force: true),
                  child: const Icon(Icons.refresh_rounded, size: 18, color: AppTheme.textMuted),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _isLoadingLyrics
                ? const Center(
                    child: CircularProgressIndicator(color: AppTheme.accent),
                  )
                : (result == null || result.isEmpty)
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.music_off_rounded, size: 32, color: AppTheme.textMuted),
                            const SizedBox(height: 8),
                            Text(
                              'No lyrics found for "${mediaItem.title}"',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                            ),
                            const SizedBox(height: 10),
                            TextButton.icon(
                              onPressed: () => _loadLyrics(mediaItem, force: true),
                              icon: const Icon(Icons.refresh_rounded, size: 16, color: AppTheme.accent),
                              label: const Text('Retry', style: TextStyle(color: AppTheme.accent)),
                            ),
                          ],
                        ),
                      )
                    : result.isSynced
                        ? StreamBuilder<Duration>(
                            stream: widget.audioHandler.player.positionStream,
                            initialData: widget.audioHandler.player.position,
                            builder: (context, posSnapshot) {
                              final pos = posSnapshot.data ?? Duration.zero;
                              int activeIndex = -1;
                              for (int i = 0; i < result.lines.length; i++) {
                                if (pos >= result.lines[i].time) {
                                  activeIndex = i;
                                } else {
                                  break;
                                }
                              }

                              if (activeIndex >= 0 && activeIndex != _lastActiveLyricIndex) {
                                _lastActiveLyricIndex = activeIndex;
                                WidgetsBinding.instance.addPostFrameCallback((_) {
                                  final ctx = _activeLyricKey.currentContext;
                                  if (ctx != null) {
                                    Scrollable.ensureVisible(
                                      ctx,
                                      alignment: 0.38,
                                      duration: const Duration(milliseconds: 280),
                                      curve: Curves.easeOut,
                                    );
                                  }
                                });
                              }

                              return ListView.builder(
                                controller: _lyricsScrollController,
                                itemCount: result.lines.length,
                                itemBuilder: (context, index) {
                                  final line = result.lines[index];
                                  final isActive = index == activeIndex;
                                  return GestureDetector(
                                    key: isActive ? _activeLyricKey : null,
                                    onTap: () => widget.audioHandler.seek(line.time),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 6),
                                      child: AnimatedDefaultTextStyle(
                                        duration: const Duration(milliseconds: 200),
                                        style: TextStyle(
                                          fontSize: isActive ? 17 : 15,
                                          height: 1.4,
                                          fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                                          color: isActive
                                              ? Colors.white
                                              : index < activeIndex
                                                  ? AppTheme.textMuted
                                                  : AppTheme.textSecondary,
                                        ),
                                        child: Text(line.text),
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          )
                        : ListView.builder(
                            itemCount: result.lines.length,
                            itemBuilder: (context, index) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Text(
                                result.lines[index].text,
                                style: const TextStyle(
                                  fontSize: 15,
                                  height: 1.5,
                                  color: AppTheme.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
