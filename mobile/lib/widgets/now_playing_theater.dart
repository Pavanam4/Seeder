import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:audio_service/audio_service.dart';
import '../theme/app_theme.dart';
import '../models/track.dart';
import '../services/audio_player_handler.dart';
import '../services/download_service.dart';
import '../services/lyrics_service.dart';
import '../services/app_settings_service.dart';
import '../services/music_service.dart';
import '../services/storage_service.dart';
import 'add_to_playlist_sheet.dart';
import 'animated_like_heart.dart';
import 'connect_devices_sheet.dart';
import 'seeder_native_video_player.dart';

class NowPlayingTheater extends StatefulWidget {
  final AudioPlayerHandler audioHandler;

  const NowPlayingTheater({super.key, required this.audioHandler});

  @override
  State<NowPlayingTheater> createState() => _NowPlayingTheaterState();
}

class _NowPlayingTheaterState extends State<NowPlayingTheater> {
  bool _showLyrics = false;
  bool _showVideo = false;
  SeederNativeVideoController? _videoController;
  String? _loadedVideoForId;
  bool _isLoadingVideo = false;
  String? _videoError;
  bool? _lastSyncedPlaying;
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
    AppSettingsService().init();
    _storageService.getLikedTracks();
  }

  @override
  void dispose() {
    _disposeVideoController();
    _lyricsScrollController.dispose();
    super.dispose();
  }

  void _disposeVideoController() {
    final c = _videoController;
    _videoController = null;
    _loadedVideoForId = null;
    _lastSyncedPlaying = null;
    c?.dispose();
  }

  Future<void> _loadVideoForItem(MediaItem item) async {
    if (DownloadService().isDownloaded(item.id)) {
      _disposeVideoController();
      if (mounted) setState(() => _showVideo = false);
      return;
    }
    if (_loadedVideoForId == item.id && _videoController != null) return;
    _disposeVideoController();
    _loadedVideoForId = item.id;
    if (mounted) {
      setState(() {
        _isLoadingVideo = true;
        _videoError = null;
      });
    }

    try {
      final results = await Future.wait<dynamic>([
        _musicService
            .getIntegratedVideoCandidates(
              item.id,
              fallbackQuery: '${item.title} ${item.artist ?? ''}',
            )
            .timeout(const Duration(seconds: 4), onTimeout: () => <({Uri videoUrl, Uri? audioUrl})>[]),
        _musicService
            .resolveYoutubeVideoId(
              item.id,
              fallbackQuery: '${item.title} ${item.artist ?? ''}',
            )
            .timeout(const Duration(seconds: 3), onTimeout: () => null),
      ]);
      final list = results[0] as List<({Uri videoUrl, Uri? audioUrl})>;
      final ytId = results[1] as String?;
      if (!mounted || !_showVideo || _loadedVideoForId != item.id) return;
      if (list.isEmpty && ytId == null) {
        setState(() {
          _isLoadingVideo = false;
          _videoError = 'Video unavailable for this track.';
        });
        return;
      }

      final shouldPlay = widget.audioHandler.player.playing;
      final isPortrait = mounted && MediaQuery.of(context).orientation == Orientation.portrait;
      final controller = SeederNativeVideoController(
        liveSyncPositionMs: () => widget.audioHandler.player.position.inMilliseconds,
      );
      final freshStartMs = widget.audioHandler.player.position.inMilliseconds;
      await controller.loadCandidates(
        candidates: list
            .map((e) => SeederVideoCandidate(videoUrl: e.videoUrl.toString()))
            .toList(),
        fallbackYoutubeId: ytId,
        muted: true,
        startMs: freshStartMs,
        autoplay: shouldPlay,
        coverCrop: isPortrait,
      );

      if (!mounted || !_showVideo || _loadedVideoForId != item.id) {
        controller.dispose();
        return;
      }
      _lastSyncedPlaying = shouldPlay;
      setState(() {
        _videoController = controller;
        _isLoadingVideo = false;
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
    final vc = _videoController;
    if (vc == null || _lastSyncedPlaying == isPlaying) return;
    _lastSyncedPlaying = isPlaying;
    if (isPlaying) {
      vc.play();
    } else {
      vc.pause();
    }
  }

  void _seekVideoTo(double seconds) {
    final vc = _videoController;
    if (vc == null || !_showVideo) return;
    vc.seekTo((seconds * 1000).round());
  }

  void _selectMode(MediaItem mediaItem, String mode) {
    final isDownloaded = DownloadService().isDownloaded(mediaItem.id);
    if (mode == 'video' && isDownloaded) return;
    if (mode == 'cover') {
      if (!_showVideo && !_showLyrics) return;
      setState(() {
        _showVideo = false;
        _showLyrics = false;
      });
      _disposeVideoController();
    } else if (mode == 'video') {
      if (_showVideo) return;
      setState(() {
        _showVideo = true;
        _showLyrics = false;
      });
      _loadVideoForItem(mediaItem);
    } else if (mode == 'lyrics') {
      if (_showLyrics) return;
      setState(() {
        _showLyrics = true;
        _showVideo = false;
      });
      _disposeVideoController();
      if (_loadedLyricsForId != mediaItem.id) {
        _loadLyrics(mediaItem);
      }
    }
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
        color: compact ? Colors.black.withValues(alpha: 0.44) : Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: compact ? 0.14 : 0.10)),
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

  Widget _buildHeroVideoStage(MediaItem mediaItem) {
    if (_isLoadingVideo) {
      return Stack(
        fit: StackFit.expand,
        children: [
          if (mediaItem.artUri != null)
            CachedNetworkImage(
              imageUrl: mediaItem.artUri.toString(),
              fit: BoxFit.cover,
            ),
          Container(color: Colors.black.withValues(alpha: 0.52)),
          const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: AppTheme.accent),
                SizedBox(height: 12),
                Text(
                  'Loading video...',
                  style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (_videoError != null || _videoController == null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          if (mediaItem.artUri != null)
            CachedNetworkImage(
              imageUrl: mediaItem.artUri.toString(),
              fit: BoxFit.cover,
            ),
          Container(color: Colors.black.withValues(alpha: 0.65)),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.videocam_off_rounded, color: Colors.white70, size: 34),
                  const SizedBox(height: 8),
                  Text(
                    _videoError ?? 'Video unavailable',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return ClipRect(
      child: SeederNativeVideoPlayer(
        controller: _videoController!,
        posterUrl: mediaItem.artUri?.toString(),
        showBuiltInControls: false,
        coverCrop: true,
      ),
    );
  }

  String _upgradeArtworkUrl(String rawUrl, String mediaId) {
    final u = rawUrl.trim();
    if (u.isEmpty) return '';
    if (u.contains('googleusercontent.com') || u.contains('ggpht.com')) {
      if (RegExp(r'=w\d+-h\d+').hasMatch(u)) {
        return u.replaceAll(RegExp(r'=w\d+-h\d+[^&\s]*'), '=w1200-h1200-l95-rj');
      }
      if (RegExp(r'=s\d+').hasMatch(u)) {
        return u.replaceAll(RegExp(r'=s\d+[^&\s]*'), '=s1200-rj');
      }
    }
    if (u.contains('i.ytimg.com/vi/')) {
      final m = RegExp(r'i\.ytimg\.com/vi/([^/]+)/').firstMatch(u);
      final id = m?.group(1);
      if (id != null && id.isNotEmpty) {
        return 'https://i.ytimg.com/vi/$id/maxresdefault.jpg';
      }
    }
    if (u.contains('saavncdn.com')) {
      return u
          .replaceAll('_50x50.', '_500x500.')
          .replaceAll('_150x150.', '_500x500.');
    }
    return u;
  }

  Widget _buildHighResCoverImage(String rawUrl, String mediaId) {
    final hdUrl = _upgradeArtworkUrl(rawUrl, mediaId);
    final ytFallback = hdUrl.contains('maxresdefault.jpg')
        ? hdUrl.replaceFirst('maxresdefault.jpg', 'sddefault.jpg')
        : rawUrl;
    return CachedNetworkImage(
      imageUrl: hdUrl.isNotEmpty ? hdUrl : rawUrl,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.high,
      placeholder: (_, __) => rawUrl.isNotEmpty && rawUrl != hdUrl
          ? CachedNetworkImage(
              imageUrl: rawUrl,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.high,
            )
          : Container(color: AppTheme.surfaceLight),
      errorWidget: (_, __, ___) {
        if (ytFallback.isNotEmpty && ytFallback != hdUrl) {
          return CachedNetworkImage(
            imageUrl: ytFallback,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            errorWidget: (_, __, ___) => rawUrl.isNotEmpty && rawUrl != ytFallback
                ? CachedNetworkImage(imageUrl: rawUrl, fit: BoxFit.cover)
                : Container(
                    color: AppTheme.surfaceLight,
                    child: const Icon(Icons.music_note, size: 84, color: AppTheme.textMuted),
                  ),
          );
        }
        return Container(
          color: AppTheme.surfaceLight,
          child: const Icon(Icons.music_note, size: 84, color: AppTheme.textMuted),
        );
      },
    );
  }

  void _jumpToLiveLyric() {
    setState(() => _lastActiveLyricIndex = -1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _activeLyricKey.currentContext;
      final ro = ctx?.findRenderObject();
      final viewport = ro != null ? RenderAbstractViewport.of(ro) : null;
      if (viewport != null && _lyricsScrollController.hasClients && ro != null) {
        final target = viewport.getOffsetToReveal(ro, 0.34).offset.clamp(
              0.0,
              _lyricsScrollController.position.maxScrollExtent,
            );
        _lyricsScrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Widget _buildHeroLyricsStage(MediaItem mediaItem, double topPadding) {
    final result = _lyricsResult;
    final rawArt = mediaItem.artUri?.toString() ?? '';
    return Stack(
      fit: StackFit.expand,
      children: [
        // Blurred backdrop masked smoothly to transparent well before bottom of hero
        ShaderMask(
          shaderCallback: (rect) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0.0, 0.42, 0.80, 1.0],
            colors: [
              Colors.white,
              Colors.white,
              Colors.transparent,
              Colors.transparent,
            ],
          ).createShader(rect),
          blendMode: BlendMode.dstIn,
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (rawArt.isNotEmpty) _buildHighResCoverImage(rawArt, mediaItem.id),
                BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 34, sigmaY: 34),
                  child: Container(color: Colors.black.withValues(alpha: 0.72)),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(22, topPadding + 56, 60, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    result != null && result.isSynced ? 'SYNCED LYRICS' : 'LYRICS',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.accent.withValues(alpha: 0.85),
                      letterSpacing: 1.5,
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (!_isLoadingLyrics)
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        if (_lyricsResult != null && _lyricsResult!.isSynced) {
                          _jumpToLiveLyric();
                        } else {
                          _loadLyrics(mediaItem, force: true);
                        }
                      },
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.refresh_rounded,
                          size: 13.5,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ShaderMask(
                  shaderCallback: (rect) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.0, 0.08, 0.68, 0.94, 1.0],
                    colors: [
                      Colors.transparent,
                      Colors.white,
                      Colors.white,
                      Colors.transparent,
                      Colors.transparent,
                    ],
                  ).createShader(rect),
                  blendMode: BlendMode.dstIn,
                  child: _isLoadingLyrics
                      ? const Center(
                          child: CircularProgressIndicator(color: AppTheme.accent),
                        )
                      : (result == null || result.isEmpty)
                          ? Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.music_off_rounded, size: 28, color: Colors.white54),
                                  const SizedBox(height: 8),
                                  Text(
                                    'No lyrics found for "${mediaItem.title}"',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                                  ),
                                  const SizedBox(height: 8),
                                  TextButton.icon(
                                    onPressed: () => _loadLyrics(mediaItem, force: true),
                                    icon: const Icon(Icons.refresh_rounded, size: 15, color: AppTheme.accent),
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
                                        final ro = ctx?.findRenderObject();
                                        final viewport = ro != null ? RenderAbstractViewport.of(ro) : null;
                                        if (viewport != null &&
                                            _lyricsScrollController.hasClients &&
                                            ro != null) {
                                          final target = viewport
                                              .getOffsetToReveal(ro, 0.34)
                                              .offset
                                              .clamp(
                                                0.0,
                                                _lyricsScrollController.position.maxScrollExtent,
                                              );
                                          _lyricsScrollController.animateTo(
                                            target,
                                            duration: const Duration(milliseconds: 280),
                                            curve: Curves.easeOut,
                                          );
                                        }
                                      });
                                    }

                                    return ListView.builder(
                                      controller: _lyricsScrollController,
                                      padding: const EdgeInsets.only(top: 10, bottom: 96),
                                      itemCount: result.lines.length,
                                      itemBuilder: (context, index) {
                                        final line = result.lines[index];
                                        final isActive = index == activeIndex;
                                        return GestureDetector(
                                          key: isActive ? _activeLyricKey : null,
                                          onTap: () => widget.audioHandler.seek(line.time),
                                          child: AnimatedContainer(
                                            duration: const Duration(milliseconds: 220),
                                            margin: const EdgeInsets.symmetric(vertical: 4),
                                            padding: EdgeInsets.symmetric(
                                              horizontal: isActive ? 12 : 4,
                                              vertical: isActive ? 9 : 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isActive
                                                  ? Colors.white.withValues(alpha: 0.09)
                                                  : Colors.transparent,
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: Row(
                                              crossAxisAlignment: CrossAxisAlignment.center,
                                              children: [
                                                if (isActive)
                                                  Container(
                                                    width: 3,
                                                    height: 22,
                                                    margin: const EdgeInsets.only(right: 10),
                                                    decoration: BoxDecoration(
                                                      color: AppTheme.accent,
                                                      borderRadius: BorderRadius.circular(99),
                                                    ),
                                                  ),
                                                Expanded(
                                                  child: AnimatedDefaultTextStyle(
                                                    duration: const Duration(milliseconds: 200),
                                                    style: TextStyle(
                                                      fontSize: isActive ? 17.5 : 15,
                                                      height: 1.38,
                                                      fontWeight:
                                                          isActive ? FontWeight.w800 : FontWeight.w600,
                                                      color: isActive
                                                          ? Colors.white
                                                          : index < activeIndex
                                                              ? Colors.white38
                                                              : Colors.white60,
                                                    ),
                                                    child: Text(line.text),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    );
                                  },
                                )
                              : ListView.builder(
                                  padding: const EdgeInsets.only(top: 10, bottom: 96),
                                  itemCount: result.lines.length,
                                  itemBuilder: (context, index) => Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    child: Text(
                                      result.lines[index].text,
                                      style: const TextStyle(
                                        fontSize: 15.5,
                                        height: 1.48,
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                ),
              ),
            ],
          ),
        ),
      ],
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

    if (_videoError != null || _videoController == null) {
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
          child: SeederNativeVideoPlayer(
            controller: _videoController!,
            posterUrl: mediaItem.artUri?.toString(),
            showBuiltInControls: false,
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
    final topPadding = viewPadding.top > 0 ? viewPadding.top : mediaQuery.padding.top;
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
        final isCurrentDownloaded = DownloadService().isDownloaded(mediaItem.id);

        if (_loadedRelatedForId != mediaItem.id) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _loadRelatedTracks(mediaItem);
            if (!isCurrentDownloaded) {
              _musicService.prefetchIntegratedVideo(
                mediaItem.id,
                fallbackQuery: '${mediaItem.title} ${mediaItem.artist ?? ''}',
              );
            }
          });
        }
        if (_showLyrics && _loadedLyricsForId != mediaItem.id) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _loadLyrics(mediaItem);
          });
        }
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
                  // Scrollable Viewport: Full-screen Player + Related Songs below
                  SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: viewportHeight,
                          child: Stack(
                            children: [
                              // Unified Full-Bleed Edge-to-Edge Top Hero (Cover, Video, or Lyrics) fading invisibly into AppTheme.background
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                height: viewportHeight * 0.72,
                                child: _showVideo
                                    ? _buildHeroVideoStage(mediaItem)
                                    : _showLyrics
                                        ? _buildHeroLyricsStage(mediaItem, topPadding)
                                        : ShaderMask(
                                            shaderCallback: (rect) => const LinearGradient(
                                              begin: Alignment.topCenter,
                                              end: Alignment.bottomCenter,
                                              stops: [0.0, 0.45, 0.86, 1.0],
                                              colors: [
                                                Colors.white,
                                                Colors.white,
                                                Colors.transparent,
                                                Colors.transparent,
                                              ],
                                            ).createShader(rect),
                                            blendMode: BlendMode.dstIn,
                                            child: _buildHighResCoverImage(
                                              mediaItem.artUri?.toString() ?? '',
                                              mediaItem.id,
                                            ),
                                          ),
                              ),
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                height: viewportHeight * 0.73,
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        stops: _showLyrics
                                            ? const [0.0, 0.14, 0.48, 0.78, 1.0]
                                            : const [0.0, 0.16, 0.36, 0.66, 0.84, 1.0],
                                        colors: _showLyrics
                                            ? [
                                                Colors.black.withValues(alpha: 0.45),
                                                Colors.transparent,
                                                AppTheme.background.withValues(alpha: 0.22),
                                                AppTheme.background,
                                                AppTheme.background,
                                              ]
                                            : [
                                                Colors.black.withValues(alpha: 0.48),
                                                Colors.transparent,
                                                Colors.transparent,
                                                AppTheme.background.withValues(alpha: 0.72),
                                                AppTheme.background,
                                                AppTheme.background,
                                              ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              Column(
                                children: [
                                  // 1. Minimalist Top Bar (only clean frosted circular back arrow)
                                  Container(
                                    padding: EdgeInsets.fromLTRB(
                                      16,
                                      topPadding + 8,
                                      16,
                                      4,
                                    ),
                                    child: Row(
                                      children: [
                                        GestureDetector(
                                          onTap: () => Navigator.pop(context),
                                          child: Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: Colors.black.withValues(alpha: 0.42),
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: Colors.white.withValues(alpha: 0.14),
                                              ),
                                            ),
                                            child: const Icon(
                                              Icons.keyboard_arrow_down_rounded,
                                              size: 28,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  // Slim edge-to-edge strip when connected through Ramp
                                  const RampStatusStrip(
                                    margin: EdgeInsets.only(bottom: 4),
                                  ),

                                  // Open edge-to-edge Hero Zone above controls
                                  const Spacer(),

                      // 3. Elevated Bottom Controls (Comfortably above gesture pill / bottom edge)
                      Container(
                        padding: EdgeInsets.fromLTRB(
                          24,
                          4,
                          24,
                          math.max(bottomPadding, 14) + 28,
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
                                      const SizedBox(height: 2),
                                      Text(
                                        'Audio may differ slightly from preview',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          color: Colors.white.withValues(alpha: 0.36),
                                          fontWeight: FontWeight.w500,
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
                                const ConnectDevicesButton(compact: true, borderless: true),
                                ValueListenableBuilder<List<MusicTrack>>(
                                  valueListenable: _storageService.likedTracksNotifier,
                                  builder: (context, likedTracks, _) {
                                    final isLiked = likedTracks.any((t) => t.id == mediaItem.id);
                                    return AnimatedLikeHeartButton(
                                      trackId: mediaItem.id,
                                      isLiked: isLiked,
                                      size: 28,
                                      onToggle: () async {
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
                              // Liquid-curved Cover / Video / Lyrics switcher on user-selected screen side
                              ValueListenableBuilder<bool>(
                                valueListenable: AppSettingsService().dockOnLeftNotifier,
                                builder: (_, dockOnLeft, __) => Positioned(
                                  left: dockOnLeft ? 0 : null,
                                  right: dockOnLeft ? null : 0,
                                  top: viewportHeight * 0.25,
                                  child: _RightEdgeModeDock(
                                    dockOnLeft: dockOnLeft,
                                    isDownloaded: isCurrentDownloaded,
                                    activeMode: (_showVideo && !isCurrentDownloaded)
                                        ? 'video'
                                        : (_showLyrics ? 'lyrics' : 'cover'),
                                    onSelectMode: (mode) => _selectMode(mediaItem, mode),
                                  ),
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
                                  const SizedBox(height: 2),
                                  Text(
                                    'Audio may differ slightly from preview',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      color: Colors.white.withValues(alpha: 0.36),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            ValueListenableBuilder<List<MusicTrack>>(
                              valueListenable: _storageService.likedTracksNotifier,
                              builder: (_, likedTracks, __) {
                                final isLiked = likedTracks.any((t) => t.id == mediaItem.id);
                                return AnimatedLikeHeartButton(
                                  trackId: mediaItem.id,
                                  isLiked: isLiked,
                                  size: 28,
                                  unlikedColor: Colors.white70,
                                  onToggle: () async {
                                    final track = widget.audioHandler.currentTrack;
                                    if (track != null) await _storageService.toggleLike(track);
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
                                  final ro = ctx?.findRenderObject();
                                  final viewport = ro != null ? RenderAbstractViewport.of(ro) : null;
                                  if (viewport != null &&
                                      _lyricsScrollController.hasClients &&
                                      ro != null) {
                                    final target = viewport
                                        .getOffsetToReveal(ro, 0.36)
                                        .offset
                                        .clamp(
                                          0.0,
                                          _lyricsScrollController.position.maxScrollExtent,
                                        );
                                    _lyricsScrollController.animateTo(
                                      target,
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

/// Liquid-curved right-edge switcher blended seamlessly into the right border:
/// Displays compact Cover / Video / Lyrics icons, expands outward smoothly with
/// labels & larger scale on press-and-hold, and supports sliding vertically between modes.
class _RightEdgeModeDock extends StatefulWidget {
  final bool dockOnLeft;
  final bool isDownloaded;
  final String activeMode;
  final ValueChanged<String> onSelectMode;

  const _RightEdgeModeDock({
    required this.dockOnLeft,
    required this.isDownloaded,
    required this.activeMode,
    required this.onSelectMode,
  });

  @override
  State<_RightEdgeModeDock> createState() => _RightEdgeModeDockState();
}

class _RightEdgeModeDockState extends State<_RightEdgeModeDock> {
  static const double _shoulder = 26.0;
  static const double _slotHeight = 48.0;

  final GlobalKey _dockBoxKey = GlobalKey();
  bool _isExpanded = false;
  int? _hoverIndex;
  Timer? _holdTimer;
  Offset _pointerDownGlobal = Offset.zero;
  bool _isTouching = false;

  List<({String mode, IconData icon, String label})> get _items => widget.isDownloaded
      ? const [
          (mode: 'cover', icon: Icons.music_note_rounded, label: 'Cover'),
          (mode: 'lyrics', icon: Icons.notes_rounded, label: 'Lyrics'),
        ]
      : const [
          (mode: 'cover', icon: Icons.music_note_rounded, label: 'Cover'),
          (mode: 'video', icon: Icons.ondemand_video_rounded, label: 'Video'),
          (mode: 'lyrics', icon: Icons.notes_rounded, label: 'Lyrics'),
        ];

  double _localYFromGlobal(Offset globalPos) {
    final box = _dockBoxKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return _shoulder + 18.0;
    return box.globalToLocal(globalPos).dy;
  }

  int _indexAtLocalY(double localY, int count) {
    // Account for top hit-zone padding (18dp) + shoulder
    final rel = localY - 18.0 - _shoulder;
    return (rel / _slotHeight).floor().clamp(0, count - 1);
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _isTouching = false;
    super.dispose();
  }

  void _expandAt(int idx) {
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    setState(() {
      _isExpanded = true;
      _hoverIndex = idx;
    });
  }

  void _handlePointerDown(Offset globalPosition) {
    final items = _items;
    _isTouching = true;
    _pointerDownGlobal = globalPosition;
    final idx = _indexAtLocalY(_localYFromGlobal(globalPosition), items.length);

    _holdTimer?.cancel();
    _holdTimer = Timer(const Duration(milliseconds: 65), () {
      if (_isTouching && mounted) {
        _expandAt(idx);
      }
    });
  }

  void _handlePointerMove(Offset globalPosition) {
    if (!_isTouching) return;
    final items = _items;
    final idx = _indexAtLocalY(_localYFromGlobal(globalPosition), items.length);
    if (!_isExpanded && (globalPosition - _pointerDownGlobal).distance > 3.5) {
      _holdTimer?.cancel();
      _expandAt(idx);
      return;
    }
    if (_isExpanded && _hoverIndex != idx) {
      HapticFeedback.selectionClick();
      setState(() => _hoverIndex = idx);
    }
  }

  void _handlePointerUp(Offset globalPosition) {
    _holdTimer?.cancel();
    if (!_isTouching) return;
    _isTouching = false;
    final items = _items;
    final idx = _hoverIndex ?? _indexAtLocalY(_localYFromGlobal(globalPosition), items.length);
    final mode = items[idx].mode;
    if (_isExpanded || _hoverIndex != null) {
      setState(() {
        _isExpanded = false;
        _hoverIndex = null;
      });
    }
    HapticFeedback.lightImpact();
    widget.onSelectMode(mode);
  }

  void _handlePointerCancel() {
    _holdTimer?.cancel();
    _isTouching = false;
    if (mounted && (_isExpanded || _hoverIndex != null)) {
      setState(() {
        _isExpanded = false;
        _hoverIndex = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final totalHeight = _shoulder * 2 + items.length * _slotHeight;
    final width = _isExpanded ? 132.0 : 50.0;
    final scale = _isExpanded ? 1.12 : 1.0;

    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: <Type, GestureRecognizerFactory>{
        _DockTouchRecognizer:
            GestureRecognizerFactoryWithHandlers<_DockTouchRecognizer>(
          () => _DockTouchRecognizer(debugOwner: this),
          (_DockTouchRecognizer instance) {
            instance.onDown = _handlePointerDown;
            instance.onMove = _handlePointerMove;
            instance.onUp = _handlePointerUp;
            instance.onCancelTouch = _handlePointerCancel;
          },
        ),
      },
      child: Padding(
        key: _dockBoxKey,
        // Generous invisible touch hit-zone around the curved edge dock
        padding: widget.dockOnLeft
            ? const EdgeInsets.only(right: 26, top: 18, bottom: 18)
            : const EdgeInsets.only(left: 26, top: 18, bottom: 18),
        child: AnimatedScale(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          scale: scale,
          alignment: widget.dockOnLeft ? Alignment.centerLeft : Alignment.centerRight,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            width: width,
            height: totalHeight,
            child: CustomPaint(
              foregroundPainter: _RightEarBorderPainter(
                dockOnLeft: widget.dockOnLeft,
                shoulder: _shoulder,
                borderColor: Colors.white.withValues(alpha: _isExpanded ? 0.30 : 0.16),
              ),
              child: ClipPath(
                clipper: _RightEarClipper(
                  dockOnLeft: widget.dockOnLeft,
                  shoulder: _shoulder,
                ),
                child: Container(
                  color: _isExpanded
                      ? const Color(0xEC121318)
                      : const Color(0xCC0D0E12),
                  padding: const EdgeInsets.symmetric(vertical: _shoulder),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(items.length, (i) {
                      final item = items[i];
                      final isHighlighted = _hoverIndex != null
                          ? _hoverIndex == i
                          : widget.activeMode == item.mode;
                      return Container(
                        height: _slotHeight,
                        width: double.infinity,
                        padding: EdgeInsets.only(
                          left: widget.dockOnLeft
                              ? (_isExpanded ? 10 : 6)
                              : (_isExpanded ? 14 : 11),
                          right: widget.dockOnLeft
                              ? (_isExpanded ? 14 : 11)
                              : (_isExpanded ? 10 : 6),
                        ),
                        decoration: BoxDecoration(
                          color: isHighlighted
                              ? Colors.white.withValues(alpha: _isExpanded && _hoverIndex == i ? 0.22 : 0.14)
                              : Colors.transparent,
                        ),
                        child: Row(
                          mainAxisAlignment: _isExpanded
                              ? MainAxisAlignment.start
                              : MainAxisAlignment.center,
                          children: [
                            if (isHighlighted)
                              Container(
                                width: 2.8,
                                height: 18,
                                margin: const EdgeInsets.only(right: 7),
                                decoration: BoxDecoration(
                                  color: AppTheme.accent,
                                  borderRadius: BorderRadius.circular(99),
                                ),
                              ),
                            Icon(
                              item.icon,
                              size: _isExpanded ? 20 : 19,
                              color: isHighlighted ? Colors.white : Colors.white54,
                            ),
                            if (_isExpanded) ...[
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.fade,
                                  softWrap: false,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: isHighlighted ? FontWeight.w800 : FontWeight.w600,
                                    color: isHighlighted ? Colors.white : Colors.white70,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Path _buildRightEarPath(Size size, double shoulder, bool dockOnLeft) {
  final w = size.width;
  final h = size.height;
  final cornerR = math.min(24.0, w * 0.46);
  if (dockOnLeft) {
    return Path()
      ..moveTo(0, 0)
      ..cubicTo(0, shoulder * 0.58, w, shoulder * 0.42, w, shoulder + cornerR)
      ..lineTo(w, h - shoulder - cornerR)
      ..cubicTo(w, h - shoulder * 0.42, 0, h - shoulder * 0.58, 0, h)
      ..close();
  }
  return Path()
    ..moveTo(w, 0)
    ..cubicTo(w, shoulder * 0.58, 0, shoulder * 0.42, 0, shoulder + cornerR)
    ..lineTo(0, h - shoulder - cornerR)
    ..cubicTo(0, h - shoulder * 0.42, w, h - shoulder * 0.58, w, h)
    ..close();
}

class _RightEarClipper extends CustomClipper<Path> {
  final bool dockOnLeft;
  final double shoulder;
  const _RightEarClipper({required this.dockOnLeft, required this.shoulder});

  @override
  Path getClip(Size size) => _buildRightEarPath(size, shoulder, dockOnLeft);

  @override
  bool shouldReclip(covariant _RightEarClipper oldClipper) =>
      oldClipper.shoulder != shoulder || oldClipper.dockOnLeft != dockOnLeft;
}

class _RightEarBorderPainter extends CustomPainter {
  final bool dockOnLeft;
  final double shoulder;
  final Color borderColor;

  const _RightEarBorderPainter({
    required this.dockOnLeft,
    required this.shoulder,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cornerR = math.min(24.0, w * 0.46);
    final openContour = dockOnLeft
        ? (Path()
          ..moveTo(0, 0)
          ..cubicTo(0, shoulder * 0.58, w, shoulder * 0.42, w, shoulder + cornerR)
          ..lineTo(w, h - shoulder - cornerR)
          ..cubicTo(w, h - shoulder * 0.42, 0, h - shoulder * 0.58, 0, h))
        : (Path()
          ..moveTo(w, 0)
          ..cubicTo(w, shoulder * 0.58, 0, shoulder * 0.42, 0, shoulder + cornerR)
          ..lineTo(0, h - shoulder - cornerR)
          ..cubicTo(0, h - shoulder * 0.42, w, h - shoulder * 0.58, w, h));

    canvas.drawPath(
      openContour,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant _RightEarBorderPainter oldDelegate) =>
      oldDelegate.borderColor != borderColor ||
      oldDelegate.shoulder != shoulder ||
      oldDelegate.dockOnLeft != dockOnLeft;
}

class _DockTouchRecognizer extends OneSequenceGestureRecognizer {
  void Function(Offset globalPosition)? onDown;
  void Function(Offset globalPosition)? onMove;
  void Function(Offset globalPosition)? onUp;
  VoidCallback? onCancelTouch;

  _DockTouchRecognizer({super.debugOwner});

  @override
  void addAllowedPointer(PointerDownEvent event) {
    startTrackingPointer(event.pointer, event.transform);
    resolve(GestureDisposition.accepted);
    onDown?.call(event.position);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      onMove?.call(event.position);
    } else if (event is PointerUpEvent) {
      stopTrackingPointer(event.pointer);
      onUp?.call(event.position);
    } else if (event is PointerCancelEvent) {
      stopTrackingPointer(event.pointer);
      onCancelTouch?.call();
    }
  }

  @override
  String get debugDescription => 'dockTouch';

  @override
  void didStopTrackingLastPointer(int pointer) {}
}
