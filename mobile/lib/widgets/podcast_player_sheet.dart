import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/track.dart';
import '../services/audio_player_handler.dart';
import '../services/music_service.dart';
import '../theme/app_theme.dart';
import 'seeder_native_video_player.dart';

/// Integrated Seeder Podcast & Interview Player using native Media3 ExoPlayer
/// with custom Seeder controls and zero external YouTube thumbnails or branding.
class PodcastPlayerSheet extends StatefulWidget {
  final MusicTrack podcast;
  final AudioPlayerHandler audioHandler;

  const PodcastPlayerSheet({
    super.key,
    required this.podcast,
    required this.audioHandler,
  });

  @override
  State<PodcastPlayerSheet> createState() => _PodcastPlayerSheetState();
}

class _PodcastPlayerSheetState extends State<PodcastPlayerSheet>
    with WidgetsBindingObserver {
  final MusicService _musicService = MusicService();
  final SeederNativeVideoController _videoCtrl = SeederNativeVideoController();
  bool _handedOffToBg = false;
  bool _isFullscreen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.audioHandler.pause();
    _loadEpisodeStream();
  }

  Future<void> _loadEpisodeStream() async {
    _videoCtrl.isBuffering = true;
    _videoCtrl.errorMessage = null;
    if (mounted) setState(() {});
    try {
      final list = await _musicService
          .getIntegratedVideoCandidates(
            widget.podcast.id,
            fallbackQuery: '${widget.podcast.title} ${widget.podcast.artist}',
          )
          .timeout(const Duration(seconds: 8), onTimeout: () => const []);
      if (!mounted || _handedOffToBg) return;
      final ytId = await _musicService.resolveYoutubeVideoId(
        widget.podcast.id,
        fallbackQuery: '${widget.podcast.title} ${widget.podcast.artist}',
      );
      if (!mounted || _handedOffToBg) return;
      await _videoCtrl.loadCandidates(
        candidates: list
            .map((e) => SeederVideoCandidate(
                  videoUrl: e.videoUrl.toString(),
                  audioUrl: e.audioUrl?.toString(),
                ))
            .toList(),
        fallbackYoutubeId: ytId,
        muted: false,
        startMs: 0,
        autoplay: true,
      );
    } catch (_) {
      if (mounted) {
        _videoCtrl.setError('Could not load podcast stream.');
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if ((state == AppLifecycleState.paused || state == AppLifecycleState.hidden) &&
        !_handedOffToBg) {
      _switchToBackgroundAudio(closeSheet: false);
    }
  }

  Future<void> _switchToBackgroundAudio({required bool closeSheet}) async {
    if (_handedOffToBg) {
      if (closeSheet && mounted) Navigator.of(context).pop();
      return;
    }
    final resumePos = Duration(milliseconds: _videoCtrl.positionMs);
    if (mounted) {
      setState(() => _handedOffToBg = true);
    } else {
      _handedOffToBg = true;
    }
    await _videoCtrl.pause();
    await _restoreOrientations();
    final bgTrack = widget.podcast.isPodcast
        ? widget.podcast
        : MusicTrack(
            id: widget.podcast.id,
            title: widget.podcast.title,
            artist: widget.podcast.artist,
            album: 'Podcast',
            duration: widget.podcast.duration,
            durationSeconds: widget.podcast.durationSeconds,
            thumbnailUrl: widget.podcast.thumbnailUrl,
            youtubeUrl: widget.podcast.youtubeUrl,
            isEmbeddableCandidate: widget.podcast.isEmbeddableCandidate,
            source: 'podcast',
          );
    if (closeSheet && mounted) {
      Navigator.of(context).pop();
    }
    await widget.audioHandler.playTrack(
      bgTrack,
      null,
      resumePos.inSeconds > 2 ? resumePos : null,
    );
  }

  Future<void> _toggleFullscreen() async {
    final next = !_isFullscreen;
    setState(() => _isFullscreen = next);
    if (next) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await _restoreOrientations();
    }
  }

  Future<void> _restoreOrientations() async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _restoreOrientations();
    _videoCtrl.dispose();
    super.dispose();
  }

  Widget _buildVideoArea() {
    if (_handedOffToBg) {
      return Container(
        color: const Color(0xFF141316),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.headphones_rounded, color: AppTheme.accent, size: 42),
              SizedBox(height: 10),
              Text(
                'Playing in background',
                style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 4),
              Text(
                'Use your notification or MiniPlayer to control playback',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }

    return SeederNativeVideoPlayer(
      controller: _videoCtrl,
      posterUrl: widget.podcast.thumbnailUrl,
      showBuiltInControls: true,
      isFullscreen: _isFullscreen,
      onToggleFullscreen: _toggleFullscreen,
      onRetry: _loadEpisodeStream,
      onListenAudio: () => _switchToBackgroundAudio(closeSheet: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isFullscreen) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          left: false,
          right: false,
          top: false,
          bottom: false,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildVideoArea(),
              Positioned(
                top: 12,
                left: 12,
                child: SafeArea(
                  child: IconButton(
                    icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 30),
                    onPressed: _toggleFullscreen,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        toolbarHeight: isLandscape ? 42 : 54,
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.podcasts_rounded, color: AppTheme.accent, size: 18),
            SizedBox(width: 8),
            Text(
              'PODCAST',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
                color: Colors.white,
              ),
            ),
          ],
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: AppTheme.surfaceLight,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: const BorderSide(color: AppTheme.border),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              ),
              icon: const Icon(Icons.headphones_rounded, size: 16, color: AppTheme.accent),
              label: const Text(
                'Background',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
              onPressed: () => _switchToBackgroundAudio(closeSheet: true),
            ),
          ),
        ],
      ),
      body: isLandscape
          ? Row(
              children: [
                Expanded(
                  flex: 7,
                  child: _buildVideoArea(),
                ),
                Expanded(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          widget.podcast.title,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.podcast.artist,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          widget.podcast.duration,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: _buildVideoArea(),
                ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.podcast.title,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.podcast.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5, color: AppTheme.textSecondary),
                            ),
                          ),
                          Text(
                            widget.podcast.duration,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.accent,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
