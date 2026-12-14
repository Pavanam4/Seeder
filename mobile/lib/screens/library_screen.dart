import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../models/track.dart';
import '../models/playlist.dart';
import '../services/storage_service.dart';
import '../services/cloud_sync_service.dart';
import '../services/download_service.dart';
import '../services/music_service.dart';
import '../services/audio_player_handler.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/wave_pull_refresh.dart';
import '../widgets/login_sheet.dart';

class LibraryScreen extends StatefulWidget {
  final AudioPlayerHandler audioHandler;

  const LibraryScreen({super.key, required this.audioHandler});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final StorageService _storageService = StorageService();
  final DownloadService _downloadService = DownloadService();
  final MusicService _musicService = MusicService();

  List<MusicTrack> _likedTracks = [];
  List<Playlist> _playlists = [];
  List<MusicTrack> _downloadedTracks = [];
  bool _showPlaylistSearch = false;
  String _playlistSearchQuery = '';
  final TextEditingController _playlistSearchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _storageService.likedTracksNotifier.addListener(_onLikedTracksChanged);
    _storageService.playlistsNotifier.addListener(_onPlaylistsChanged);
    _downloadService.downloadedTracksNotifier.addListener(_onDownloadedTracksChanged);
    _loadLibrary();
  }

  void _onLikedTracksChanged() {
    if (mounted) {
      setState(() {
        _likedTracks = List.from(_storageService.likedTracksNotifier.value);
      });
    }
  }

  void _onPlaylistsChanged() {
    if (mounted) {
      setState(() {
        _playlists = List.from(_storageService.playlistsNotifier.value);
      });
    }
  }

  void _onDownloadedTracksChanged() {
    if (mounted) {
      setState(() {
        _downloadedTracks = List.from(_downloadService.downloadedTracksNotifier.value);
      });
    }
  }

  @override
  void dispose() {
    _storageService.likedTracksNotifier.removeListener(_onLikedTracksChanged);
    _storageService.playlistsNotifier.removeListener(_onPlaylistsChanged);
    _downloadService.downloadedTracksNotifier.removeListener(_onDownloadedTracksChanged);
    _playlistSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadLibrary() async {
    await _downloadService.init();
    if (CloudSyncService().userNotifier.value != null) {
      await CloudSyncService().pullFromCloud();
    }
    final liked = await _storageService.getLikedTracks();
    final playlists = await _storageService.getPlaylists();

    if (mounted) {
      setState(() {
        _likedTracks = liked;
        _playlists = playlists;
        _downloadedTracks = List.from(_downloadService.downloadedTracksNotifier.value);
      });
    }
  }

  void _showCreatePlaylistDialog() {
    final controller = TextEditingController();
    const quickNames = ['Car Mix', 'Road Trip', 'Chill Drive', 'Workout', 'Late Night'];
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceLight,
        title: const Text('New Playlist', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                autofocus: MediaQuery.of(context).orientation != Orientation.landscape,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  hintText: 'My Playlist #1',
                  hintStyle: TextStyle(color: AppTheme.textMuted),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Quick Presets (1-Tap)',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppTheme.textMuted),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: quickNames
                    .map(
                      (preset) => ActionChip(
                        backgroundColor: AppTheme.surface,
                        side: const BorderSide(color: AppTheme.border),
                        label: Text(
                          preset,
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        onPressed: () async {
                          await _storageService.createPlaylist(preset);
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted)),
            onPressed: () => Navigator.pop(ctx),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.accent),
            child: const Text('Create', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
            onPressed: () async {
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                await _storageService.createPlaylist(name);
                if (ctx.mounted) Navigator.pop(ctx);
              }
            },
          ),
        ],
      ),
    );
  }

  void _showSpotifyImportDialog() {
    final controller = TextEditingController();
    bool isImporting = false;
    String? errorMsg;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.surfaceLight,
          title: const Row(
            children: [
              Icon(Icons.library_music_rounded, color: Color(0xFF1DB954)),
              SizedBox(width: 8),
              Text('Import from Spotify', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Paste a public Spotify playlist, album, or track link:',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: controller,
                autofocus: true,
                enabled: !isImporting,
                style: const TextStyle(color: Colors.white, fontSize: 13),
                decoration: const InputDecoration(
                  hintText: 'https://open.spotify.com/playlist/...',
                  hintStyle: TextStyle(color: AppTheme.textMuted),
                ),
              ),
              if (errorMsg != null) ...[
                const SizedBox(height: 8),
                Text(errorMsg!, style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
              ],
              if (isImporting) ...[
                const SizedBox(height: 14),
                const Center(child: CircularProgressIndicator(color: Color(0xFF1DB954))),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: isImporting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1DB954)),
              onPressed: isImporting
                  ? null
                  : () async {
                      final url = controller.text.trim();
                      if (url.isEmpty) return;
                      setDialogState(() {
                        isImporting = true;
                        errorMsg = null;
                      });
                      final playlist = await _musicService.importSpotifyPlaylist(url);
                      if (playlist != null) {
                        await _storageService.addImportedPlaylist(playlist);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Imported "${playlist.name}" (${playlist.tracks.length} tracks)')),
                          );
                        }
                      } else {
                        setDialogState(() {
                          isImporting = false;
                          errorMsg = 'Could not import. Make sure the Spotify link is public and valid.';
                        });
                      }
                    },
              child: const Text('Import', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmDeletePlaylist(Playlist playlist) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceLight,
        title: const Text('Delete Playlist?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: Text(
          'Delete "${playlist.name}"? This cannot be undone.',
          style: const TextStyle(color: AppTheme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () async {
              await _storageService.deletePlaylist(playlist.id);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Delete', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _confirmDeleteAllPlaylists() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceLight,
        title: const Text('Delete All Playlists?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        content: const Text(
          'This will delete all your playlists. Your permanent Downloaded playlist will remain safe.',
          style: TextStyle(color: AppTheme.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () async {
              await _storageService.savePlaylists([]);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Delete All', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showPlaylistLongPressActions(Playlist playlist) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Text(
                playlist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
              ),
              const SizedBox(height: 12),
              if (playlist.tracks.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.download_for_offline_rounded, color: Color(0xFF1DB954)),
                  title: const Text('Download Full Playlist (Offline)', style: TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _downloadService.downloadPlaylist(playlist);
                    _showPlaylistDetails(playlist);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                title: const Text('Delete Playlist', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w700)),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmDeletePlaylist(playlist);
                },
              ),
              if (_playlists.length > 1)
                ListTile(
                  leading: const Icon(Icons.delete_sweep_rounded, color: Colors.redAccent),
                  title: const Text('Delete All Playlists', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w700)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _confirmDeleteAllPlaylists();
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaylistActionPill({
    required IconData icon,
    required Color color,
    required bool active,
    required String tooltip,
    required VoidCallback? onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: active
                ? color.withValues(alpha: 0.16)
                : const Color(0xFF14131E),
            shape: BoxShape.circle,
            border: Border.all(
              color: active
                  ? color.withValues(alpha: 0.45)
                  : Colors.white.withValues(alpha: 0.08),
            ),
          ),
          child: Icon(icon, color: color, size: 20),
        ),
      ),
    );
  }

  Future<void> _showDownloadsFolderInfo() async {
    final info = await _downloadService.getStorageInfo();
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceLight,
        title: const Row(
          children: [
            Icon(Icons.folder_rounded, color: Color(0xFF1DB954)),
            SizedBox(width: 8),
            Text('Offline Storage Folder', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${info.fileCount} offline audio file${info.fileCount == 1 ? '' : 's'} • ${info.totalMb.toStringAsFixed(1)} MB',
              style: const TextStyle(color: Color(0xFF1DB954), fontWeight: FontWeight.w700, fontSize: 13),
            ),
            const SizedBox(height: 10),
            const Text('Stored inside app folder:', style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.border),
              ),
              child: SelectableText(
                info.folderPath,
                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontFamily: 'monospace'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close', style: TextStyle(color: AppTheme.accent, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  void _showPlaylistDetails(
    Playlist initialPlaylist, {
    bool isPermanentDownloaded = false,
    bool isLikedSongs = false,
  }) {
    if (!isPermanentDownloaded && initialPlaylist.tracks.isNotEmpty) {
      _musicService.prefetchTracks(initialPlaylist.tracks, limit: 5);
    }
    bool isEditing = false;
    bool showTrackSearch = false;
    String trackSearchQuery = '';
    final trackSearchController = TextEditingController();

    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => ValueListenableBuilder<List<Playlist>>(
          valueListenable: _storageService.playlistsNotifier,
          builder: (_, allPlaylists, __) => ValueListenableBuilder<List<MusicTrack>>(
            valueListenable: _downloadService.downloadedTracksNotifier,
            builder: (_, downloadedTracks, __) => ValueListenableBuilder<List<MusicTrack>>(
              valueListenable: _storageService.likedTracksNotifier,
              builder: (_, likedTracks, __) {
                final playlist = isPermanentDownloaded
                    ? Playlist(
                        id: DownloadService.downloadedPlaylistId,
                        name: 'Downloaded',
                        description: 'Offline songs ready to play anywhere',
                        createdAt: '',
                        tracks: downloadedTracks,
                      )
                    : isLikedSongs
                        ? Playlist(
                            id: 'seeder_liked_songs',
                            name: 'Liked Songs',
                            description: 'Your favorite tracks',
                            createdAt: '',
                            tracks: likedTracks,
                          )
                        : allPlaylists.firstWhere(
                            (p) => p.id == initialPlaylist.id,
                            orElse: () => initialPlaylist,
                          );

              final q = trackSearchQuery.trim().toLowerCase();
              final visibleTracks = q.isEmpty
                  ? playlist.tracks
                  : playlist.tracks
                      .where((t) =>
                          t.title.toLowerCase().contains(q) ||
                          t.artist.toLowerCase().contains(q))
                      .toList();

              final isLandscape = MediaQuery.of(ctx).orientation == Orientation.landscape;
              final kbInset = MediaQuery.of(ctx).viewInsets.bottom;

              return Padding(
                padding: EdgeInsets.only(bottom: kbInset),
                child: DraggableScrollableSheet(
                  expand: false,
                  initialChildSize: isLandscape ? 0.96 : 0.72,
                  maxChildSize: isLandscape ? 0.98 : 0.94,
                  minChildSize: 0.4,
                  builder: (_, scrollController) => Padding(
                    padding: EdgeInsets.fromLTRB(16, isLandscape ? 6 : 16, 16, isLandscape ? 6 : 16),
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Sheet drag handle
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          margin: EdgeInsets.only(bottom: isLandscape ? 6 : 12),
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      // Row 1: Full-width playlist title + subtitle (never crushed!)
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  playlist.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: isLandscape ? 19 : 23,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  isEditing
                                      ? '${playlist.tracks.length} tracks • Drag handles to reorder'
                                      : isPermanentDownloaded
                                          ? '${playlist.tracks.length} offline tracks • Saved on device'
                                          : '${playlist.tracks.length} tracks',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                                ),
                              ],
                            ),
                          ),
                          if (!isPermanentDownloaded && !isLikedSongs)
                            IconButton(
                              tooltip: 'Delete playlist',
                              icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.textMuted, size: 22),
                              onPressed: () async {
                                await _storageService.deletePlaylist(playlist.id);
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                            ),
                        ],
                      ),
                      SizedBox(height: isLandscape ? 6 : 12),
                      // Row 2: Clean action pill bar (Play/Playing + Search + Download + Edit)
                      Row(
                        children: [
                          if (visibleTracks.isNotEmpty)
                            StreamBuilder(
                              stream: widget.audioHandler.playbackState,
                              builder: (_, stateSnap) {
                                final isPlayingNow = stateSnap.data?.playing ?? false;
                                final activeId = widget.audioHandler.currentTrack?.id;
                                final isFromThisList = activeId != null &&
                                    visibleTracks.any((t) => t.id == activeId);
                                final showPlaying = isPlayingNow && isFromThisList;
                                return ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: showPlaying ? Colors.white : AppTheme.accent,
                                    foregroundColor: showPlaying ? const Color(0xFF14131E) : Colors.white,
                                    elevation: 0,
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                  ),
                                  icon: Icon(
                                    showPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                    size: 20,
                                  ),
                                  label: Text(
                                    showPlaying ? 'Playing' : 'Play',
                                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                                  ),
                                  onPressed: () {
                                    if (showPlaying) {
                                      widget.audioHandler.pause();
                                    } else if (isFromThisList) {
                                      widget.audioHandler.play();
                                    } else {
                                      Navigator.pop(ctx);
                                      widget.audioHandler.playTrack(visibleTracks[0], visibleTracks);
                                    }
                                  },
                                );
                              },
                            ),
                          const Spacer(),
                          if (playlist.tracks.isNotEmpty)
                            _buildPlaylistActionPill(
                              icon: showTrackSearch ? Icons.search_off_rounded : Icons.search_rounded,
                              color: showTrackSearch ? AppTheme.accent : Colors.white,
                              active: showTrackSearch,
                              tooltip: 'Search songs in playlist',
                              onTap: () {
                                setSheetState(() {
                                  showTrackSearch = !showTrackSearch;
                                  if (!showTrackSearch) {
                                    trackSearchQuery = '';
                                    trackSearchController.clear();
                                  }
                                });
                              },
                            ),
                          if (!isPermanentDownloaded && playlist.tracks.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            ValueListenableBuilder<BatchDownloadProgress?>(
                              valueListenable: _downloadService.batchDownloadProgressNotifier,
                              builder: (_, batch, __) {
                                final isDownloadingThis = batch?.playlistId == playlist.id;
                                final allDownloaded = playlist.tracks.every(
                                  (t) => _downloadService.isDownloaded(t.id),
                                );
                                return _buildPlaylistActionPill(
                                  icon: allDownloaded
                                      ? Icons.download_done_rounded
                                      : Icons.download_for_offline_rounded,
                                  color: allDownloaded
                                      ? const Color(0xFF1DB954)
                                      : isDownloadingThis
                                          ? AppTheme.accent
                                          : Colors.white,
                                  active: allDownloaded || isDownloadingThis,
                                  tooltip: allDownloaded
                                      ? 'All songs downloaded offline'
                                      : 'Download full playlist offline',
                                  onTap: isDownloadingThis
                                      ? null
                                      : () => _downloadService.downloadPlaylist(playlist),
                                );
                              },
                            ),
                          ],
                          if (isPermanentDownloaded) ...[
                            const SizedBox(width: 8),
                            _buildPlaylistActionPill(
                              icon: Icons.folder_outlined,
                              color: const Color(0xFF1DB954),
                              active: true,
                              tooltip: 'View storage folder',
                              onTap: _showDownloadsFolderInfo,
                            ),
                          ],
                          if (!isPermanentDownloaded && !isLikedSongs && playlist.tracks.length > 1 && q.isEmpty) ...[
                            const SizedBox(width: 8),
                            _buildPlaylistActionPill(
                              icon: isEditing ? Icons.check_rounded : Icons.swap_vert_rounded,
                              color: isEditing ? AppTheme.accent : Colors.white,
                              active: isEditing,
                              tooltip: isEditing ? 'Done reordering' : 'Reorder tracks',
                              onTap: () => setSheetState(() => isEditing = !isEditing),
                            ),
                          ],
                        ],
                      ),
                      if (showTrackSearch) ...[
                        SizedBox(height: MediaQuery.of(ctx).orientation == Orientation.landscape ? 4 : 10),
                        Padding(
                          padding: EdgeInsets.only(
                            bottom: MediaQuery.of(ctx).orientation == Orientation.landscape ? 4 : 0,
                          ),
                          child: TextField(
                            controller: trackSearchController,
                            autofocus: true,
                            style: const TextStyle(color: Colors.white, fontSize: 14),
                            decoration: InputDecoration(
                              isDense: MediaQuery.of(ctx).orientation == Orientation.landscape,
                              hintText: 'Search songs in "${playlist.name}"...',
                              hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                              prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.textMuted, size: 20),
                              suffixIcon: trackSearchQuery.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.close_rounded, color: AppTheme.textMuted, size: 18),
                                      onPressed: () {
                                        setSheetState(() {
                                          trackSearchQuery = '';
                                          trackSearchController.clear();
                                        });
                                      },
                                    )
                                  : null,
                              filled: true,
                              fillColor: AppTheme.surfaceLight,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: MediaQuery.of(ctx).orientation == Orientation.landscape ? 6 : 8,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide.none,
                              ),
                            ),
                            onChanged: (val) => setSheetState(() => trackSearchQuery = val),
                          ),
                        ),
                      ],
                      // Live "Next song" preview banner (playlists, Downloads & Liked)
                      if (visibleTracks.length > 1)
                        StreamBuilder<Duration>(
                          stream: widget.audioHandler.player.positionStream,
                          builder: (_, posSnap) {
                            final next = widget.audioHandler.nextTrack;
                            final current = widget.audioHandler.currentTrack;
                            final isFromThisList = current != null &&
                                visibleTracks.any((t) => t.id == current.id);
                            if (!isFromThisList || next == null) {
                              return const SizedBox.shrink();
                            }
                            final dur = widget.audioHandler.player.duration ?? Duration.zero;
                            final pos = posSnap.data ?? widget.audioHandler.player.position;
                            final remaining = (dur - pos).inSeconds;
                            final showCountdown = dur.inSeconds > 0 && remaining >= 0 && remaining <= 25;
                            return Container(
                              margin: const EdgeInsets.only(top: 8),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: AppTheme.accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppTheme.accent.withValues(alpha: 0.3)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.skip_next_rounded, size: 16, color: AppTheme.accent),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      showCountdown
                                          ? 'Next in ${remaining}s: ${next.title}'
                                          : 'Up next: ${next.title}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ValueListenableBuilder<BatchDownloadProgress?>(
                        valueListenable: _downloadService.batchDownloadProgressNotifier,
                        builder: (_, batch, __) {
                          if (batch == null || batch.playlistId != playlist.id) {
                            return const SizedBox.shrink();
                          }
                          return Container(
                            margin: const EdgeInsets.only(top: 10),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: AppTheme.surfaceLight,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppTheme.accent.withValues(alpha: 0.4)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Downloading offline (${batch.completed}/${batch.total}): ${batch.currentTitle}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${(batch.fraction * 100).round()}%',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: AppTheme.accent,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: batch.fraction,
                                    minHeight: 5,
                                    backgroundColor: Colors.white12,
                                    valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accent),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      const Divider(color: Colors.white10),
                      Expanded(
                        child: visibleTracks.isEmpty
                            ? Center(
                                child: Text(
                                  playlist.tracks.isEmpty
                                      ? (isPermanentDownloaded
                                          ? 'No offline songs yet. Long-press any song and tap Download!'
                                          : 'This playlist is empty.')
                                      : 'No songs match "$trackSearchQuery".',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                                ),
                              )
                            : (isEditing && !isPermanentDownloaded && q.isEmpty)
                                ? ReorderableListView.builder(
                                    scrollController: scrollController,
                                    buildDefaultDragHandles: false,
                                    itemCount: playlist.tracks.length,
                                    onReorderItem: (oldIndex, newIndex) async {
                                      await _storageService.reorderPlaylistTracks(
                                        playlist.id,
                                        oldIndex,
                                        newIndex,
                                      );
                                    },
                                    itemBuilder: (_, index) {
                                      final track = playlist.tracks[index];
                                      return Container(
                                        key: ValueKey('${playlist.id}_${track.id}_$index'),
                                        decoration: const BoxDecoration(
                                          border: Border(
                                            bottom: BorderSide(color: Colors.white10, width: 0.5),
                                          ),
                                        ),
                                        child: ListTile(
                                          contentPadding: const EdgeInsets.symmetric(vertical: 2),
                                          leading: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              ReorderableDragStartListener(
                                                index: index,
                                                child: const Padding(
                                                  padding: EdgeInsets.only(right: 10),
                                                  child: Icon(
                                                    Icons.drag_handle_rounded,
                                                    color: AppTheme.textSecondary,
                                                  ),
                                                ),
                                              ),
                                              Container(
                                                width: 44,
                                                height: 44,
                                                decoration: BoxDecoration(
                                                  color: AppTheme.surfaceLight,
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: track.thumbnailUrl.isNotEmpty
                                                    ? ClipRRect(
                                                        borderRadius: BorderRadius.circular(8),
                                                        child: Image.network(
                                                          track.thumbnailUrl,
                                                          fit: BoxFit.cover,
                                                          errorBuilder: (_, __, ___) =>
                                                              const Icon(Icons.music_note, color: AppTheme.accent),
                                                        ),
                                                      )
                                                    : const Icon(Icons.music_note, color: AppTheme.accent),
                                              ),
                                            ],
                                          ),
                                          title: Text(
                                            track.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                                          ),
                                          subtitle: Text(
                                            track.artist,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                          ),
                                          trailing: IconButton(
                                            icon: const Icon(
                                              Icons.remove_circle_outline_rounded,
                                              color: Colors.redAccent,
                                              size: 20,
                                            ),
                                            onPressed: () => _storageService.removeTrackFromPlaylist(
                                              playlist.id,
                                              track.id,
                                            ),
                                          ),
                                        ),
                                      );
                                    },
                                  )
                                : ValueListenableBuilder<Map<String, double>>(
                                    valueListenable: _downloadService.downloadProgressNotifier,
                                    builder: (_, progressMap, __) => ListView.separated(
                                      controller: scrollController,
                                      itemCount: visibleTracks.length,
                                      separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1),
                                      itemBuilder: (_, index) {
                                        final track = visibleTracks[index];
                                        final dlProgress = progressMap[track.id];
                                        final isOffline = _downloadService.isDownloaded(track.id);
                                        return ListTile(
                                          contentPadding: const EdgeInsets.symmetric(vertical: 2),
                                          leading: Container(
                                            width: 44,
                                            height: 44,
                                            decoration: BoxDecoration(
                                              color: AppTheme.surfaceLight,
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: track.thumbnailUrl.isNotEmpty
                                                ? ClipRRect(
                                                    borderRadius: BorderRadius.circular(8),
                                                    child: Image.network(
                                                      track.thumbnailUrl,
                                                      fit: BoxFit.cover,
                                                      errorBuilder: (_, __, ___) =>
                                                          const Icon(Icons.music_note, color: AppTheme.accent),
                                                    ),
                                                  )
                                                : const Icon(Icons.music_note, color: AppTheme.accent),
                                          ),
                                          title: Text(
                                            track.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                                          ),
                                          subtitle: dlProgress != null
                                              ? Padding(
                                                  padding: const EdgeInsets.only(top: 4),
                                                  child: LinearProgressIndicator(
                                                    value: dlProgress,
                                                    minHeight: 4,
                                                    backgroundColor: Colors.white12,
                                                    valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accent),
                                                  ),
                                                )
                                              : Text(
                                                  track.artist,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                                ),
                                          trailing: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (isOffline)
                                                const Padding(
                                                  padding: EdgeInsets.only(right: 6),
                                                  child: Icon(
                                                    Icons.download_done_rounded,
                                                    size: 18,
                                                    color: Color(0xFF1DB954),
                                                  ),
                                                ),
                                              if (isPermanentDownloaded)
                                                IconButton(
                                                  icon: const Icon(Icons.delete_outline_rounded,
                                                      color: AppTheme.textMuted, size: 20),
                                                  onPressed: () => _downloadService.removeDownload(track.id),
                                                )
                                              else if (isLikedSongs)
                                                IconButton(
                                                  icon: const Icon(Icons.favorite_rounded,
                                                      color: AppTheme.accent, size: 20),
                                                  onPressed: () => _storageService.toggleLike(track),
                                                )
                                              else
                                                Text(
                                                  track.duration,
                                                  style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                                                ),
                                            ],
                                          ),
                                          onTap: () {
                                            Navigator.pop(ctx);
                                            widget.audioHandler.playTrack(track, visibleTracks);
                                          },
                                          onLongPress: () => showAddToPlaylistSheet(context, track),
                                        );
                                      },
                                    ),
                                  ),
                      ),
                    ],
                  ),
                ),
              ),
              );
            },
          ),
        ),
      ),
    ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: WavePullRefresh(
          onRefresh: _loadLibrary,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Your Library',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                  ),
                  Row(
                    children: [
                      ValueListenableBuilder<CloudUserProfile?>(
                        valueListenable: CloudSyncService().userNotifier,
                        builder: (_, user, __) => IconButton(
                          tooltip: user != null ? 'Synced as ${user.displayName}' : 'Sign In & Sync',
                          icon: Icon(
                            user != null ? Icons.cloud_done_rounded : Icons.account_circle_outlined,
                            size: 26,
                            color: user != null ? const Color(0xFF1DB954) : AppTheme.textSecondary,
                          ),
                          onPressed: () => showLoginSheet(context),
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          backgroundColor: const Color(0xFF1DB954).withValues(alpha: 0.16),
                          foregroundColor: const Color(0xFF1DB954),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        ),
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Spotify', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                        onPressed: _showSpotifyImportDialog,
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        icon: const Icon(Icons.add_circle_outline_rounded, size: 28, color: AppTheme.accent),
                        onPressed: _showCreatePlaylistDialog,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Liked Songs Hero Card (tap card to open Liked Songs sheet; tap play button to play immediately)
              GestureDetector(
                onTap: () => _showPlaylistDetails(
                  Playlist(
                    id: 'seeder_liked_songs',
                    name: 'Liked Songs',
                    description: 'Your favorite tracks',
                    createdAt: '',
                    tracks: _likedTracks,
                  ),
                  isLikedSongs: true,
                ),
                child: Container(
                  height: 130,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xFF450af5), Color(0xFF8e8ee5), Color(0xFFf59e0b)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF450af5).withValues(alpha: 0.35),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.favorite_rounded, size: 32, color: Colors.white),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Text(
                              'Liked Songs',
                              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${_likedTracks.length} tracks saved • Tap to open',
                              style: const TextStyle(fontSize: 13, color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                      if (_likedTracks.isNotEmpty)
                        GestureDetector(
                          onTap: () => widget.audioHandler.playTrack(_likedTracks[0], _likedTracks),
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.play_arrow_rounded, color: Colors.black, size: 28),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // Playlists Header with Search Button
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Playlists',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                  ),
                  IconButton(
                    tooltip: 'Search playlists',
                    icon: Icon(
                      _showPlaylistSearch ? Icons.search_off_rounded : Icons.search_rounded,
                      color: _showPlaylistSearch ? AppTheme.accent : AppTheme.textSecondary,
                    ),
                    onPressed: () {
                      setState(() {
                        _showPlaylistSearch = !_showPlaylistSearch;
                        if (!_showPlaylistSearch) {
                          _playlistSearchQuery = '';
                          _playlistSearchController.clear();
                        }
                      });
                    },
                  ),
                ],
              ),
              if (_showPlaylistSearch) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _playlistSearchController,
                  autofocus: true,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Search your playlists...',
                    hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                    prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.textMuted, size: 20),
                    suffixIcon: _playlistSearchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, color: AppTheme.textMuted, size: 18),
                            onPressed: () {
                              setState(() {
                                _playlistSearchQuery = '';
                                _playlistSearchController.clear();
                              });
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: AppTheme.surface,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: AppTheme.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: AppTheme.border),
                    ),
                  ),
                  onChanged: (val) => setState(() => _playlistSearchQuery = val),
                ),
              ],
              const SizedBox(height: 12),

              // Permanent Downloaded Playlist (always visible, cannot be deleted)
              if (_playlistSearchQuery.trim().isEmpty ||
                  'downloaded'.contains(_playlistSearchQuery.trim().toLowerCase()))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: BorderSide(color: const Color(0xFF1DB954).withValues(alpha: 0.45)),
                    ),
                    tileColor: AppTheme.surface,
                    leading: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF1DB954), Color(0xFF0E7A38)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.download_done_rounded, color: Colors.white, size: 26),
                    ),
                    title: const Text(
                      'Downloaded',
                      style: TextStyle(fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                    ),
                    subtitle: Text(
                      '${_downloadedTracks.length} offline songs • Permanent',
                      style: const TextStyle(color: Color(0xFF1DB954), fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Storage folder',
                          icon: const Icon(Icons.folder_outlined, color: Color(0xFF1DB954), size: 20),
                          onPressed: _showDownloadsFolderInfo,
                        ),
                        const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
                      ],
                    ),
                    onTap: () => _showPlaylistDetails(
                      Playlist(
                        id: DownloadService.downloadedPlaylistId,
                        name: 'Downloaded',
                        description: 'Offline songs',
                        createdAt: '',
                        tracks: _downloadedTracks,
                      ),
                      isPermanentDownloaded: true,
                    ),
                  ),
                ),

              if (_playlists.isEmpty)
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Center(
                    child: Column(
                      children: [
                        const Icon(Icons.queue_music_rounded, size: 40, color: AppTheme.textMuted),
                        const SizedBox(height: 8),
                        const Text('Create or import a playlist', style: TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        const Text('Tap + to create or Spotify to import.', style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.accent),
                              icon: const Icon(Icons.add, color: Colors.black, size: 18),
                              label: const Text('Create', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                              onPressed: _showCreatePlaylistDialog,
                            ),
                            const SizedBox(width: 10),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1DB954)),
                              icon: const Icon(Icons.download_rounded, color: Colors.black, size: 18),
                              label: const Text('Spotify Import', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                              onPressed: _showSpotifyImportDialog,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                )
              else
                Builder(
                  builder: (context) {
                    final q = _playlistSearchQuery.trim().toLowerCase();
                    final filteredPlaylists = q.isEmpty
                        ? _playlists
                        : _playlists.where((p) => p.name.toLowerCase().contains(q)).toList();

                    if (filteredPlaylists.isEmpty) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Center(
                          child: Text(
                            'No playlists match "$_playlistSearchQuery"',
                            style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                          ),
                        ),
                      );
                    }

                    return ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: filteredPlaylists.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final playlist = filteredPlaylists[index];
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: const BorderSide(color: AppTheme.border),
                          ),
                          tileColor: AppTheme.surface,
                          leading: Container(
                            width: 48,
                            height: 48,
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
                                      errorBuilder: (_, __, ___) => const Icon(Icons.queue_music_rounded, color: AppTheme.accent),
                                    ),
                                  )
                                : const Icon(Icons.queue_music_rounded, color: AppTheme.accent),
                          ),
                          title: Text(playlist.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text('${playlist.tracks.length} tracks • Hold for options', style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                          trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
                          onTap: () => _showPlaylistDetails(playlist),
                          onLongPress: () => _showPlaylistLongPressActions(playlist),
                        );
                      },
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
