import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:audio_service/audio_service.dart';
import '../theme/app_theme.dart';
import '../services/audio_player_handler.dart';
import '../services/storage_service.dart';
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
                    final progress = duration.inMilliseconds > 0
                        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
                        : 0.0;

                if (isLandscapeDock) {
                  return GestureDetector(
                    onTap: () {
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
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
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 3,
                              backgroundColor: Colors.white12,
                              valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accent),
                            ),
                          ),
                          const SizedBox(height: 6),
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
                                  return IconButton(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    icon: Icon(
                                      isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                      size: 20,
                                      color: isLiked ? const Color(0xFFEF4444) : AppTheme.textSecondary,
                                    ),
                                    onPressed: () {
                                      final track = audioHandler.currentTrack;
                                      if (track != null) StorageService().toggleLike(track);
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
                        useSafeArea: true,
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
                              padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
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

                          // Like Button
                          ValueListenableBuilder(
                            valueListenable: StorageService().likedTracksNotifier,
                            builder: (context, likedTracks, _) {
                              final isLiked = likedTracks.any((t) => t.id == mediaItem.id);
                              return IconButton(
                                icon: Icon(
                                  isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                  size: 22,
                                  color: isLiked ? const Color(0xFFEF4444) : AppTheme.textSecondary,
                                ),
                                onPressed: () {
                                  final track = audioHandler.currentTrack;
                                  if (track != null) {
                                    StorageService().toggleLike(track);
                                  }
                                },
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

                    // Progress Bar Line flush along bottom of rounded MiniPlayer pill
                    LinearProgressIndicator(
                      value: progress,
                      minHeight: 2.5,
                      backgroundColor: Colors.white10,
                      valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accent),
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
