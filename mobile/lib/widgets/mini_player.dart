import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:audio_service/audio_service.dart';
import '../theme/app_theme.dart';
import '../services/audio_player_handler.dart';
import '../services/storage_service.dart';
import 'animated_like_heart.dart';
import 'now_playing_theater.dart';

class MiniPlayer extends StatelessWidget {
  final AudioPlayerHandler audioHandler;
  final bool isLandscapeDock;

  const MiniPlayer({
    super.key,
    required this.audioHandler,
    this.isLandscapeDock = false,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MediaItem?>(
      stream: audioHandler.mediaItem,
      builder: (context, mediaSnapshot) {
        final mediaItem = mediaSnapshot.data;
        if (mediaItem == null) return const SizedBox.shrink();

        return StreamBuilder<PlaybackState>(
          stream: audioHandler.playbackState,
          builder: (context, stateSnapshot) {
            final isPlaying = stateSnapshot.data?.playing ?? false;
            final processingState =
                stateSnapshot.data?.processingState ?? AudioProcessingState.idle;
            final isLoading =
                processingState == AudioProcessingState.loading ||
                processingState == AudioProcessingState.buffering;
            final fallbackDuration = mediaItem.duration ?? Duration.zero;

            return StreamBuilder<Duration?>(
              stream: audioHandler.player.durationStream,
              initialData: audioHandler.player.duration,
              builder: (context, durSnapshot) {
                final realDuration = durSnapshot.data;
                final duration = (realDuration != null && realDuration > Duration.zero)
                    ? realDuration
                    : fallbackDuration;

                return StreamBuilder<Duration>(
                  stream: audioHandler.player.positionStream,
                  initialData: audioHandler.player.position,
                  builder: (context, posSnapshot) {
                    final position = posSnapshot.data ?? audioHandler.player.position;

                if (isLandscapeDock) {
                  return GestureDetector(
                    onTap: () {
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: false,
                        backgroundColor: Colors.transparent,
                        builder: (_) => NowPlayingTheater(audioHandler: audioHandler),
                      );
                    },
                    child: Container(
                      width: 224,
                      margin: const EdgeInsets.fromLTRB(0, 8, 8, 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.surface.withValues(alpha: 0.96),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppTheme.border, width: 1),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          // Top row: Artwork + Expand hint
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: AspectRatio(
                                    aspectRatio: 1,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: CachedNetworkImage(
                                        imageUrl: mediaItem.artUri?.toString() ?? '',
                                        fit: BoxFit.cover,
                                        errorWidget: (_, __, ___) => Container(
                                          color: AppTheme.surfaceLight,
                                          child: const Icon(Icons.music_note, color: AppTheme.accent, size: 32),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  mediaItem.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  mediaItem.artist ?? 'Unknown Artist',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          _MiniScrubTimeline(
                            duration: duration,
                            position: position,
                            compact: true,
                            onSeek: (target) => audioHandler.seek(target),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                icon: const Icon(Icons.skip_previous_rounded, size: 28, color: Colors.white),
                                onPressed: () => audioHandler.skipToPrevious(),
                              ),
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                icon: isLoading
                                    ? const SizedBox(
                                        width: 28,
                                        height: 28,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.8,
                                          valueColor: AlwaysStoppedAnimation<Color>(AppTheme.accent),
                                        ),
                                      )
                                    : Icon(
                                        isPlaying
                                            ? Icons.pause_circle_filled_rounded
                                            : Icons.play_circle_fill_rounded,
                                        size: 40,
                                        color: AppTheme.accent,
                                      ),
                                onPressed: isLoading
                                    ? null
                                    : () {
                                        if (isPlaying) {
                                          audioHandler.pause();
                                        } else {
                                          audioHandler.play();
                                        }
                                      },
                              ),
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                icon: const Icon(Icons.skip_next_rounded, size: 28, color: Colors.white),
                                onPressed: () => audioHandler.skipToNext(),
                              ),
                              ValueListenableBuilder(
                                valueListenable: StorageService().likedTracksNotifier,
                                builder: (context, likedTracks, _) {
                                  final isLiked = likedTracks.any((t) => t.id == mediaItem.id);
                                  return AnimatedLikeHeartButton(
                                    trackId: mediaItem.id,
                                    isLiked: isLiked,
                                    size: 20,
                                    compactConstraints: true,
                                    onToggle: () async {
                                      final track = audioHandler.currentTrack;
                                      if (track != null) await StorageService().toggleLike(track);
                                    },
                                  );
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return TweenAnimationBuilder<double>(
                  key: const ValueKey('mini_player_entrance'),
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.easeOutCubic,
                  builder: (context, anim, child) => Opacity(
                    opacity: anim,
                    child: Transform.translate(
                      offset: Offset(0, (1.0 - anim) * 34),
                      child: Transform.scale(
                        scale: 0.94 + (0.06 * anim),
                        child: child,
                      ),
                    ),
                  ),
                  child: GestureDetector(
                    onTap: () {
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: false,
                        backgroundColor: Colors.transparent,
                        builder: (_) => NowPlayingTheater(audioHandler: audioHandler),
                      );
                    },
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141316),
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.08), width: 1),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.48),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 7, 8, 0),
                              child: Row(
                                children: [
                                  // Circular Album Artwork matching bottom island style
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(20),
                                    child: CachedNetworkImage(
                                      imageUrl: mediaItem.artUri?.toString() ?? '',
                                      width: 42,
                                      height: 42,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, __, ___) => Container(
                                        width: 42,
                                        height: 42,
                                        color: AppTheme.surface,
                                        child: const Icon(Icons.music_note, color: AppTheme.textMuted),
                                      ),
                                    ),
                                  ),
                          const SizedBox(width: 12),

                          // Track Title & Artist
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  mediaItem.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isLoading
                                      ? 'Loading • may take a moment...'
                                      : (mediaItem.artist ?? 'Unknown Artist'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isLoading ? AppTheme.accent : AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Like Button (first-like-only micro celebration)
                          ValueListenableBuilder(
                            valueListenable: StorageService().likedTracksNotifier,
                            builder: (context, likedTracks, _) {
                              final isLiked = likedTracks.any((t) => t.id == mediaItem.id);
                              return Padding(
                                padding: const EdgeInsets.only(right: 2),
                                child: AnimatedLikeHeartButton(
                                  trackId: mediaItem.id,
                                  isLiked: isLiked,
                                  size: 22,
                                  onToggle: () async {
                                    final track = audioHandler.currentTrack;
                                    if (track != null) {
                                      await StorageService().toggleLike(track);
                                    }
                                  },
                                ),
                              );
                            },
                          ),

                          // Play / Pause / Loading Circle Button
                          IconButton(
                            icon: isLoading
                                ? const SizedBox(
                                    width: 28,
                                    height: 28,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.8,
                                      valueColor: AlwaysStoppedAnimation<Color>(AppTheme.accent),
                                    ),
                                  )
                                : Icon(
                                    isPlaying
                                        ? Icons.pause_circle_filled_rounded
                                        : Icons.play_circle_fill_rounded,
                                    size: 38,
                                    color: AppTheme.accent,
                                  ),
                            onPressed: isLoading
                                ? null
                                : () {
                                    if (isPlaying) {
                                      audioHandler.pause();
                                    } else {
                                      audioHandler.play();
                                    }
                                  },
                          ),
                        ],
                      ),
                    ),

                    // Interactive Scrubbing Timeline flush along bottom of MiniPlayer pill
                    _MiniScrubTimeline(
                      duration: duration,
                      position: position,
                      compact: false,
                      onSeek: (target) => audioHandler.seek(target),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
                  },
                );
              },
            );
          },
        );
      },
    );
  }
}

class _MiniScrubTimeline extends StatefulWidget {
  final Duration duration;
  final Duration position;
  final bool compact;
  final Future<void> Function(Duration target) onSeek;

  const _MiniScrubTimeline({
    required this.duration,
    required this.position,
    required this.compact,
    required this.onSeek,
  });

  @override
  State<_MiniScrubTimeline> createState() => _MiniScrubTimelineState();
}

class _MiniScrubTimelineState extends State<_MiniScrubTimeline> {
  bool _isScrubbing = false;
  double _dragProgress = 0.0;
  double? _pendingSeekProgress;
  Timer? _pendingTimer;

  @override
  void dispose() {
    _pendingTimer?.cancel();
    super.dispose();
  }

  double get _liveProgress {
    final totalMs = widget.duration.inMilliseconds;
    if (totalMs <= 0) return 0.0;
    return (widget.position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  double get _effectiveProgress {
    if (_isScrubbing) return _dragProgress;
    if (_pendingSeekProgress != null) return _pendingSeekProgress!;
    return _liveProgress;
  }

  double _fractionAt(double localX, double totalWidth) {
    final hInset = (widget.compact || _isScrubbing) ? 16.0 : 0.0;
    final usable = (totalWidth - hInset * 2).clamp(1.0, totalWidth);
    return ((localX - hInset) / usable).clamp(0.0, 1.0);
  }

  String _formatDuration(Duration d) {
    final totalSec = d.inSeconds.clamp(0, 359999);
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  void _startScrub(double localX, double width) {
    if (widget.duration.inMilliseconds <= 0) return;
    _pendingTimer?.cancel();
    HapticFeedback.selectionClick();
    setState(() {
      _isScrubbing = true;
      _dragProgress = _fractionAt(localX, width);
    });
  }

  void _updateScrub(double localX, double width) {
    if (!_isScrubbing || widget.duration.inMilliseconds <= 0) return;
    final next = _fractionAt(localX, width);
    if ((next - _dragProgress).abs() > 0.002) {
      setState(() => _dragProgress = next);
    }
  }

  void _commitScrub() {
    if (!_isScrubbing) return;
    final totalMs = widget.duration.inMilliseconds;
    final committed = _dragProgress.clamp(0.0, 1.0);
    setState(() {
      _isScrubbing = false;
      _pendingSeekProgress = committed;
    });
    _pendingTimer?.cancel();
    _pendingTimer = Timer(const Duration(milliseconds: 420), () {
      if (mounted) {
        setState(() => _pendingSeekProgress = null);
      }
    });
    if (totalMs > 0) {
      HapticFeedback.lightImpact();
      widget.onSeek(Duration(milliseconds: (totalMs * committed).round()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final effective = _effectiveProgress;
    final totalMs = widget.duration.inMilliseconds;
    final displayPos = Duration(milliseconds: (totalMs * effective).round());
    final containerHeight = widget.compact
        ? (_isScrubbing ? 26.0 : 16.0)
        : (_isScrubbing ? 34.0 : 15.0);
    final trackHeight = _isScrubbing ? (widget.compact ? 6.5 : 7.5) : 3.0;
    final hInset = widget.compact ? 2.0 : (_isScrubbing ? 16.0 : 0.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 280.0;
        final usableWidth = (width - hInset * 2).clamp(1.0, width);
        final thumbSize = widget.compact ? 12.0 : 14.0;
        final thumbLeft = (hInset + usableWidth * effective - thumbSize / 2)
            .clamp(hInset - thumbSize / 2, width - hInset - thumbSize / 2);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) => _startScrub(d.localPosition.dx, width),
          onHorizontalDragUpdate: (d) => _updateScrub(d.localPosition.dx, width),
          onHorizontalDragEnd: (_) => _commitScrub(),
          onHorizontalDragCancel: () {
            if (mounted && _isScrubbing) {
              setState(() => _isScrubbing = false);
            }
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 170),
            curve: Curves.easeOutCubic,
            height: containerHeight,
            width: double.infinity,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Live timestamp readout while dragging
                Positioned(
                  left: hInset,
                  right: hInset,
                  top: 2,
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 130),
                    opacity: _isScrubbing ? 1.0 : 0.0,
                    child: AnimatedSlide(
                      duration: const Duration(milliseconds: 150),
                      curve: Curves.easeOutCubic,
                      offset: _isScrubbing ? Offset.zero : const Offset(0, 0.25),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _formatDuration(displayPos),
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.accent,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          Text(
                            _formatDuration(widget.duration),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.62),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // Track background + active fill (animates taller on drag)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 170),
                  curve: Curves.easeOutCubic,
                  left: hInset,
                  right: hInset,
                  bottom: _isScrubbing ? 7.0 : 0.0,
                  height: trackHeight,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: _isScrubbing ? 0.18 : 0.10),
                      borderRadius: BorderRadius.circular(trackHeight),
                      boxShadow: _isScrubbing
                          ? [
                              BoxShadow(
                                color: AppTheme.accent.withValues(alpha: 0.28),
                                blurRadius: 10,
                                spreadRadius: 0.5,
                              ),
                            ]
                          : null,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: effective.clamp(0.0, 1.0),
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppTheme.accent,
                            borderRadius: BorderRadius.circular(trackHeight),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // Glowing playhead thumb that pops in smoothly while dragging
                AnimatedPositioned(
                  duration: _isScrubbing
                      ? Duration.zero
                      : const Duration(milliseconds: 140),
                  left: thumbLeft,
                  bottom: (_isScrubbing ? 7.0 : 0.0) + (trackHeight - thumbSize) / 2,
                  child: AnimatedScale(
                    duration: const Duration(milliseconds: 160),
                    curve: _isScrubbing ? Curves.easeOutBack : Curves.easeOutCubic,
                    scale: _isScrubbing ? 1.0 : 0.0,
                    child: Container(
                      width: thumbSize,
                      height: thumbSize,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppTheme.accent, width: 2.5),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.accent.withValues(alpha: 0.72),
                            blurRadius: 10,
                            spreadRadius: 1,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
