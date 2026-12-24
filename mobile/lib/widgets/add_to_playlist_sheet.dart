import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../services/download_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';

Future<void> showAddToPlaylistSheet(BuildContext context, MusicTrack track) async {
  final storageService = StorageService();
  final downloadService = DownloadService();
  await Future.wait([
    storageService.getPlaylists(),
    downloadService.init(),
  ]);
  if (!context.mounted) return;

  await showModalBottomSheet(
    context: context,
    backgroundColor: AppTheme.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (ctx) => _AddToPlaylistSheet(track: track, storageService: storageService),
  );
}

class _AddToPlaylistSheet extends StatelessWidget {
  final MusicTrack track;
  final StorageService storageService;

  const _AddToPlaylistSheet({
    required this.track,
    required this.storageService,
  });

  void _showCreateAndAddDialog(BuildContext context, BuildContext sheetCtx) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: AppTheme.surfaceLight,
        title: const Text(
          'New Playlist',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(
            hintText: 'Playlist name',
            hintStyle: TextStyle(color: AppTheme.textMuted),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.accent),
            onPressed: () async {
              final name = controller.text.trim();
              if (name.isEmpty) return;
              await storageService.createPlaylist(name, track);
              if (dialogCtx.mounted) Navigator.pop(dialogCtx);
              if (sheetCtx.mounted) Navigator.pop(sheetCtx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Added "${track.title}" to "$name"')),
                );
              }
            },
            child: const Text(
              'Create & Add',
              style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: track.thumbnailUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: track.thumbnailUrl,
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => Container(
                            width: 44,
                            height: 44,
                            color: AppTheme.surfaceLight,
                            child: const Icon(Icons.music_note, color: AppTheme.accent),
                          ),
                        )
                      : Container(
                          width: 44,
                          height: 44,
                          color: AppTheme.surfaceLight,
                          child: const Icon(Icons.music_note, color: AppTheme.accent),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Add to Playlist',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      Text(
                        '${track.title} • ${track.artist}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ValueListenableBuilder<Map<String, double>>(
              valueListenable: DownloadService().downloadProgressNotifier,
              builder: (context, progressMap, _) {
                return ValueListenableBuilder<List<MusicTrack>>(
                  valueListenable: DownloadService().downloadedTracksNotifier,
                  builder: (context, downloadedTracks, _) {
                    final downloadService = DownloadService();
                    final progress = progressMap[track.id];
                    final isDownloading = progress != null;
                    final isDownloaded = downloadedTracks.any((t) => t.id == track.id);

                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceLight,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDownloaded
                              ? const Color(0xFFFBBF24).withValues(alpha: 0.5)
                              : AppTheme.border,
                        ),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                        leading: Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: (isDownloaded ? const Color(0xFFFBBF24) : AppTheme.accent)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            isDownloaded
                                ? Icons.download_done_rounded
                                : Icons.download_for_offline_rounded,
                            color: isDownloaded ? const Color(0xFFFBBF24) : AppTheme.accent,
                            size: 24,
                          ),
                        ),
                        title: Text(
                          isDownloading
                              ? 'Downloading for Offline... ${(progress * 100).round()}%'
                              : isDownloaded
                                  ? 'Downloaded Offline'
                                  : 'Download for Offline',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: isDownloaded ? const Color(0xFFFBBF24) : AppTheme.textPrimary,
                          ),
                        ),
                        subtitle: isDownloading
                            ? Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: progress,
                                    minHeight: 5,
                                    backgroundColor: Colors.white12,
                                    valueColor:
                                        const AlwaysStoppedAnimation<Color>(AppTheme.accent),
                                  ),
                                ),
                              )
                            : Text(
                                isDownloaded
                                    ? 'Saved in Downloaded playlist • Tap to remove'
                                    : 'Save song to play anytime without internet',
                                style: const TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
                              ),
                        onTap: isDownloading
                            ? null
                            : () async {
                                if (isDownloaded) {
                                  await downloadService.removeDownload(track.id);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text('Removed "${track.title}" from offline downloads'),
                                      ),
                                    );
                                  }
                                } else {
                                  final ok = await downloadService.downloadTrack(track);
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          ok
                                              ? 'Downloaded "${track.title}" for offline playback'
                                              : 'Failed to download "${track.title}". Please try again.',
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                      ),
                    );
                  },
                );
              },
            ),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppTheme.accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(Icons.add_rounded, color: AppTheme.accent, size: 26),
              ),
              title: const Text(
                'Create New Playlist',
                style: TextStyle(fontWeight: FontWeight.w700, color: AppTheme.accent),
              ),
              onTap: () => _showCreateAndAddDialog(context, context),
            ),
            const Divider(color: Colors.white10),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.42,
              ),
              child: ValueListenableBuilder<List<Playlist>>(
                valueListenable: storageService.playlistsNotifier,
                builder: (context, playlists, _) {
                  if (playlists.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(
                        child: Text(
                          'No playlists yet. Tap "Create New Playlist" above.',
                          style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    shrinkWrap: true,
                    itemCount: playlists.length,
                    separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1),
                    itemBuilder: (ctx, index) {
                      final playlist = playlists[index];
                      final alreadyAdded = playlist.tracks.any((t) => t.id == track.id);
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        leading: Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceLight,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: (playlist.coverUrl != null && playlist.coverUrl!.isNotEmpty)
                              ? ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: Image.network(
                                    playlist.coverUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        const Icon(Icons.queue_music_rounded, color: AppTheme.accent),
                                  ),
                                )
                              : const Icon(Icons.queue_music_rounded, color: AppTheme.accent),
                        ),
                        title: Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                        ),
                        subtitle: Text(
                          '${playlist.tracks.length} tracks',
                          style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                        ),
                        trailing: Icon(
                          alreadyAdded ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
                          color: alreadyAdded ? const Color(0xFFFBBF24) : AppTheme.textSecondary,
                        ),
                        onTap: () async {
                          if (!alreadyAdded) {
                            await storageService.addTrackToPlaylist(playlist.id, track);
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  alreadyAdded
                                      ? '"${track.title}" is already in "${playlist.name}"'
                                      : 'Added "${track.title}" to "${playlist.name}"',
                                ),
                              ),
                            );
                          }
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
