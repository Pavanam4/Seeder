import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import '../models/track.dart';
import '../models/playlist.dart';
import '../services/storage_service.dart';
import '../services/cloud_sync_service.dart';
import '../services/download_service.dart';
import '../services/music_service.dart';
import '../services/audio_player_handler.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/christmas_bottom_artwork.dart';
import '../widgets/smooth_search_bar.dart';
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
  bool _isPlaylistReorderUnlocked = false;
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
              Icon(Icons.library_music_rounded, color: Color(0xFFFBBF24)),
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
                const Center(child: CircularProgressIndicator(color: Color(0xFFFBBF24))),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: isImporting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFBBF24)),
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

  static const MethodChannel _platformChannel =
      MethodChannel('com.seeder.seeder_player/updater');

  String _formatDuration(Duration d) {
    final secs = d.inSeconds < 0 ? 0 : d.inSeconds;
    final mins = secs ~/ 60;
    final rem = secs % 60;
    return '$mins:${rem < 10 ? '0' : ''}$rem';
  }

  Widget _buildPlaylistArtwork(
    String? coverUrl, {
    double size = 48,
    double radius = 8,
    IconData fallbackIcon = Icons.queue_music_rounded,
  }) {
    final raw = (coverUrl ?? '').trim();
    Widget inner;
    if (raw.isEmpty) {
      inner = Icon(fallbackIcon, color: AppTheme.accent, size: size * 0.5);
    } else if (raw.startsWith('http://') || raw.startsWith('https://')) {
      inner = ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.network(
          raw,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) =>
              Icon(fallbackIcon, color: AppTheme.accent, size: size * 0.5),
        ),
      );
    } else {
      final file = File(raw);
      inner = file.existsSync()
          ? ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: Image.file(
                file,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    Icon(fallbackIcon, color: AppTheme.accent, size: size * 0.5),
              ),
            )
          : Icon(fallbackIcon, color: AppTheme.accent, size: size * 0.5);
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppTheme.surfaceLight,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: inner,
    );
  }

  Future<void> _showEditPlaylistDialog(Playlist playlist) async {
    final nameController = TextEditingController(text: playlist.name);
    final urlController = TextEditingController(
      text: (playlist.coverUrl != null && playlist.coverUrl!.startsWith('http'))
          ? playlist.coverUrl!
          : '',
    );
    String? selectedCover = playlist.coverUrl;
    final trackCovers = playlist.tracks
        .map((t) => t.thumbnailUrl)
        .where((u) => u.isNotEmpty)
        .toSet()
        .take(10)
        .toList();

    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF141316),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ),
                    const Text(
                      'Edit Playlist',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            _buildPlaylistArtwork(selectedCover, size: 84, radius: 16),
                            Positioned(
                              right: -4,
                              bottom: -4,
                              child: Container(
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: AppTheme.accent,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: const Color(0xFF141316), width: 2),
                                ),
                                child: const Icon(Icons.photo_camera_rounded, size: 13, color: Colors.black),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF1F1D22),
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: const StadiumBorder(),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                ),
                                icon: const Icon(Icons.image_rounded, size: 17, color: AppTheme.accent),
                                label: const Text('Choose Photo', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                                onPressed: () async {
                                  try {
                                    final pickedPath = await _platformChannel
                                        .invokeMethod<String>('pickPlaylistCoverImage');
                                    if (pickedPath != null && pickedPath.isNotEmpty) {
                                      setModalState(() {
                                        selectedCover = pickedPath;
                                        urlController.clear();
                                      });
                                    }
                                  } catch (_) {}
                                },
                              ),
                              const SizedBox(height: 4),
                              if (selectedCover != null && selectedCover!.isNotEmpty)
                                TextButton(
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    minimumSize: Size.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () => setModalState(() {
                                    selectedCover = '';
                                    urlController.clear();
                                  }),
                                  child: const Text(
                                    'Remove thumbnail',
                                    style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (trackCovers.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      const Text(
                        'Or pick from playlist tracks',
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 48,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: trackCovers.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            final cover = trackCovers[idx];
                            final active = selectedCover == cover;
                            return GestureDetector(
                              onTap: () => setModalState(() {
                                selectedCover = cover;
                                urlController.text = cover;
                              }),
                              child: Container(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: active ? AppTheme.accent : Colors.transparent,
                                    width: 2,
                                  ),
                                ),
                                child: _buildPlaylistArtwork(cover, size: 46, radius: 8),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    TextField(
                      controller: nameController,
                      style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.w600),
                      decoration: InputDecoration(
                        labelText: 'Playlist Name',
                        labelStyle: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                        filled: true,
                        fillColor: const Color(0xFF0A0A0C),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: Color(0xFF050507)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: Color(0xFF050507), width: 1.2),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: AppTheme.accent.withValues(alpha: 0.6), width: 1.4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: urlController,
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      onChanged: (v) {
                        if (v.trim().startsWith('http')) {
                          setModalState(() => selectedCover = v.trim());
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Custom Image URL (optional)',
                        hintText: 'https://...',
                        labelStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
                        hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
                        filled: true,
                        fillColor: const Color(0xFF0A0A0C),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: Color(0xFF050507)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(color: Color(0xFF050507), width: 1.2),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: AppTheme.accent.withValues(alpha: 0.6), width: 1.4),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.accent,
                          foregroundColor: Colors.black,
                          elevation: 0,
                          shape: const StadiumBorder(),
                        ),
                        onPressed: () async {
                          final newName = nameController.text.trim();
                          if (newName.isEmpty) return;
                          await _storageService.updatePlaylistDetails(
                            playlist.id,
                            name: newName,
                            coverUrl: selectedCover,
                          );
                          if (ctx.mounted) Navigator.of(ctx).pop();
                        },
                        child: const Text(
                          'Save Changes',
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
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
    );
    nameController.dispose();
    urlController.dispose();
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
              if (_playlists.indexWhere((p) => p.id == playlist.id) > 0)
                ListTile(
                  leading: const Icon(Icons.vertical_align_top_rounded, color: AppTheme.accent),
                  title: const Text('Move to Top', style: TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _storageService.movePlaylistToEdge(playlist.id, toTop: true);
                  },
                ),
              if (_playlists.indexWhere((p) => p.id == playlist.id) >= 0 &&
                  _playlists.indexWhere((p) => p.id == playlist.id) < _playlists.length - 1)
                ListTile(
                  leading: const Icon(Icons.vertical_align_bottom_rounded, color: AppTheme.accent),
                  title: const Text('Move to Bottom', style: TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _storageService.movePlaylistToEdge(playlist.id, toTop: false);
                  },
                ),
              ListTile(
                leading: const Icon(Icons.edit_rounded, color: AppTheme.accent),
                title: const Text('Edit Name & Thumbnail', style: TextStyle(fontWeight: FontWeight.w700)),
                onTap: () {
                  Navigator.pop(ctx);
                  _showEditPlaylistDialog(playlist);
                },
              ),
              if (playlist.tracks.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.download_for_offline_rounded, color: Color(0xFFFBBF24)),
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
                : const Color(0xFF141316),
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
            Icon(Icons.folder_rounded, color: Color(0xFFFBBF24)),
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
              style: const TextStyle(color: Color(0xFFFBBF24), fontWeight: FontWeight.w700, fontSize: 13),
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
                      // Row 1: Thumbnail + Full-width playlist title + Edit/Delete actions
                      Row(
                        children: [
                          GestureDetector(
                            onTap: (!isPermanentDownloaded && !isLikedSongs)
                                ? () => _showEditPlaylistDialog(playlist)
                                : null,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                _buildPlaylistArtwork(
                                  playlist.coverUrl,
                                  size: isLandscape ? 42 : 50,
                                  radius: 10,
                                  fallbackIcon: isPermanentDownloaded
                                      ? Icons.download_done_rounded
                                      : isLikedSongs
                                          ? Icons.favorite_rounded
                                          : Icons.queue_music_rounded,
                                ),
                                if (!isPermanentDownloaded && !isLikedSongs)
                                  Positioned(
                                    right: -3,
                                    bottom: -3,
                                    child: Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        color: AppTheme.accent,
                                        shape: BoxShape.circle,
                                        border: Border.all(color: AppTheme.surface, width: 1.5),
                                      ),
                                      child: const Icon(Icons.edit_rounded, size: 10, color: Colors.black),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  playlist.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: isLandscape ? 19 : 22,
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
                          if (!isPermanentDownloaded && !isLikedSongs) ...[
                            IconButton(
                              tooltip: 'Edit name & thumbnail',
                              icon: const Icon(Icons.edit_outlined, color: AppTheme.accent, size: 21),
                              onPressed: () => _showEditPlaylistDialog(playlist),
                            ),
                            IconButton(
                              tooltip: 'Delete playlist',
                              icon: const Icon(Icons.delete_outline_rounded, color: AppTheme.textMuted, size: 21),
                              onPressed: () async {
                                await _storageService.deletePlaylist(playlist.id);
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                            ),
                          ],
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
                                    foregroundColor: showPlaying ? const Color(0xFF141316) : Colors.white,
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
                                if (isDownloadingThis) {
                                  return Tooltip(
                                    message: 'Pause playlist download',
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(18),
                                      onTap: () => _downloadService.pausePlaylistDownload(playlist.id),
                                      child: Container(
                                        width: 38,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: AppTheme.accent.withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(18),
                                          border: Border.all(color: AppTheme.accent.withValues(alpha: 0.48)),
                                        ),
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            SizedBox(
                                              width: 24,
                                              height: 24,
                                              child: CircularProgressIndicator(
                                                value: batch!.fraction > 0 ? batch.fraction : null,
                                                strokeWidth: 2.2,
                                                backgroundColor: Colors.white12,
                                                valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accent),
                                              ),
                                            ),
                                            const Icon(Icons.pause_rounded, size: 15, color: AppTheme.accent),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                return _buildPlaylistActionPill(
                                  icon: allDownloaded
                                      ? Icons.download_done_rounded
                                      : Icons.download_for_offline_rounded,
                                  color: allDownloaded ? const Color(0xFFFBBF24) : Colors.white,
                                  active: allDownloaded,
                                  tooltip: allDownloaded
                                      ? 'All songs downloaded offline'
                                      : 'Download full playlist offline',
                                  onTap: () => _downloadService.downloadPlaylist(playlist),
                                );
                              },
                            ),
                          ],
                          if (isPermanentDownloaded) ...[
                            const SizedBox(width: 8),
                            _buildPlaylistActionPill(
                              icon: Icons.folder_outlined,
                              color: const Color(0xFFFBBF24),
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
                      AnimatedSize(
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic,
                        child: showTrackSearch
                            ? Padding(
                                padding: EdgeInsets.only(
                                  top: MediaQuery.of(ctx).orientation == Orientation.landscape ? 6 : 10,
                                  bottom: MediaQuery.of(ctx).orientation == Orientation.landscape ? 4 : 0,
                                ),
                                child: SmoothSearchBar(
                                  controller: trackSearchController,
                                  autofocus: true,
                                  dense: true,
                                  hintText: 'Search songs in "${playlist.name}"...',
                                  fillColor: AppTheme.surfaceLight,
                                  borderRadius: BorderRadius.circular(12),
                                  onChanged: (val) => setSheetState(() => trackSearchQuery = val),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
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
                                    builder: (_, progressMap, __) => StreamBuilder(
                                      stream: widget.audioHandler.playbackState,
                                      builder: (_, stateSnap) => StreamBuilder<Duration>(
                                        stream: widget.audioHandler.player.positionStream,
                                        builder: (_, posSnap) {
                                          final currentPlayingId = widget.audioHandler.currentTrack?.id;
                                          final isPlayingState = stateSnap.data?.playing ?? false;
                                          final totalDur = widget.audioHandler.player.duration;
                                          final curPos = posSnap.data ?? widget.audioHandler.player.position;

                                          return ListView.separated(
                                            controller: scrollController,
                                            itemCount: visibleTracks.length,
                                            separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1),
                                            itemBuilder: (_, index) {
                                              final track = visibleTracks[index];
                                              final dlProgress = progressMap[track.id];
                                              final isOffline = _downloadService.isDownloaded(track.id);
                                              final isCurrentTrack = currentPlayingId == track.id;

                                              final durSec = (totalDur != null && totalDur.inMilliseconds > 0)
                                                  ? totalDur.inMilliseconds
                                                  : (track.durationSeconds * 1000);
                                              final timelineVal = (durSec > 0)
                                                  ? (curPos.inMilliseconds / durSec).clamp(0.0, 1.0)
                                                  : 0.0;
                                              final durDisplay = (totalDur != null && totalDur.inSeconds > 0)
                                                  ? _formatDuration(totalDur)
                                                  : track.duration;

                                              return AnimatedContainer(
                                                duration: const Duration(milliseconds: 220),
                                                decoration: BoxDecoration(
                                                  color: isCurrentTrack
                                                      ? AppTheme.accent.withValues(alpha: 0.11)
                                                      : Colors.transparent,
                                                  borderRadius: BorderRadius.circular(12),
                                                  border: isCurrentTrack
                                                      ? Border.all(color: AppTheme.accent.withValues(alpha: 0.35))
                                                      : null,
                                                ),
                                                child: ListTile(
                                                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                  leading: Stack(
                                                    alignment: Alignment.center,
                                                    children: [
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
                                                      if (isCurrentTrack)
                                                        Container(
                                                          width: 44,
                                                          height: 44,
                                                          decoration: BoxDecoration(
                                                            color: Colors.black.withValues(alpha: 0.48),
                                                            borderRadius: BorderRadius.circular(8),
                                                          ),
                                                          child: Icon(
                                                            isPlayingState
                                                                ? Icons.equalizer_rounded
                                                                : Icons.pause_rounded,
                                                            color: AppTheme.accent,
                                                            size: 22,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                  title: Text(
                                                    track.title,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 14,
                                                      fontWeight: isCurrentTrack ? FontWeight.w800 : FontWeight.w700,
                                                      color: isCurrentTrack ? AppTheme.accent : Colors.white,
                                                    ),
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
                                                      : isCurrentTrack
                                                          ? Column(
                                                              crossAxisAlignment: CrossAxisAlignment.start,
                                                              children: [
                                                                Text(
                                                                  track.artist,
                                                                  maxLines: 1,
                                                                  overflow: TextOverflow.ellipsis,
                                                                  style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                                                                ),
                                                                const SizedBox(height: 5),
                                                                Row(
                                                                  children: [
                                                                    Text(
                                                                      _formatDuration(curPos),
                                                                      style: const TextStyle(
                                                                        fontSize: 10,
                                                                        fontWeight: FontWeight.w700,
                                                                        color: AppTheme.accent,
                                                                      ),
                                                                    ),
                                                                    const SizedBox(width: 6),
                                                                    Expanded(
                                                                      child: ClipRRect(
                                                                        borderRadius: BorderRadius.circular(3),
                                                                        child: LinearProgressIndicator(
                                                                          value: timelineVal,
                                                                          minHeight: 3.5,
                                                                          backgroundColor: Colors.white12,
                                                                          valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accent),
                                                                        ),
                                                                      ),
                                                                    ),
                                                                    const SizedBox(width: 6),
                                                                    Text(
                                                                      durDisplay,
                                                                      style: const TextStyle(
                                                                        fontSize: 10,
                                                                        color: AppTheme.textMuted,
                                                                      ),
                                                                    ),
                                                                  ],
                                                                ),
                                                              ],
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
                                                            color: Color(0xFFFBBF24),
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
                                                              color: Color(0xFFEF4444), size: 20),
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
                                                    if (isCurrentTrack) {
                                                      if (isPlayingState) {
                                                        widget.audioHandler.pause();
                                                      } else {
                                                        widget.audioHandler.play();
                                                      }
                                                    } else {
                                                      widget.audioHandler.playTrack(track, visibleTracks);
                                                    }
                                                  },
                                                  onLongPress: () => showAddToPlaylistSheet(context, track),
                                                ),
                                              );
                                            },
                                          );
                                        },
                                      ),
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
        bottom: false,
        child: WavePullRefresh(
          onRefresh: _loadLibrary,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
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
                            color: user != null ? const Color(0xFFFBBF24) : AppTheme.textSecondary,
                          ),
                          onPressed: () => showLoginSheet(context),
                        ),
                      ),
                      Tooltip(
                        message: 'Import from Spotify',
                        child: GestureDetector(
                          onTap: _showSpotifyImportDialog,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: const Color(0xFF161619),
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.10),
                              ),
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                CustomPaint(
                                  size: const Size(19, 19),
                                  painter: _SpotifyMarkPainter(
                                    circleColor: Colors.white.withValues(alpha: 0.86),
                                    waveColor: const Color(0xFF161619),
                                  ),
                                ),
                                Positioned(
                                  right: 4,
                                  bottom: 4,
                                  child: Container(
                                    width: 11,
                                    height: 11,
                                    decoration: const BoxDecoration(
                                      color: Color(0xFF161619),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.arrow_downward_rounded,
                                      size: 9,
                                      color: AppTheme.accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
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

              // Playlists Header with Reorder Lock (pencil) & Search Button
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Playlists',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_playlists.length > 1)
                        IconButton(
                          tooltip: _isPlaylistReorderUnlocked
                              ? 'Lock playlist order'
                              : 'Reorder playlists',
                          icon: Icon(
                            _isPlaylistReorderUnlocked
                                ? Icons.check_rounded
                                : Icons.edit_outlined,
                            size: 20,
                            color: _isPlaylistReorderUnlocked
                                ? AppTheme.accent
                                : AppTheme.textSecondary,
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _isPlaylistReorderUnlocked = !_isPlaylistReorderUnlocked;
                              if (_isPlaylistReorderUnlocked && _showPlaylistSearch) {
                                _showPlaylistSearch = false;
                                _playlistSearchQuery = '';
                                _playlistSearchController.clear();
                              }
                            });
                          },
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
                            if (_showPlaylistSearch) {
                              _isPlaylistReorderUnlocked = false;
                            } else {
                              _playlistSearchQuery = '';
                              _playlistSearchController.clear();
                            }
                          });
                        },
                      ),
                    ],
                  ),
                ],
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: _showPlaylistSearch
                    ? Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: SmoothSearchBar(
                          controller: _playlistSearchController,
                          autofocus: true,
                          dense: true,
                          hintText: 'Search your playlists...',
                          fillColor: AppTheme.surface,
                          borderRadius: BorderRadius.circular(12),
                          onChanged: (val) => setState(() => _playlistSearchQuery = val),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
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
                      side: BorderSide(color: const Color(0xFFFBBF24).withValues(alpha: 0.45)),
                    ),
                    tileColor: AppTheme.surface,
                    leading: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFFBBF24), Color(0xFF0E7A38)],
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
                      style: const TextStyle(color: Color(0xFFFBBF24), fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Storage folder',
                          icon: const Icon(Icons.folder_outlined, color: Color(0xFFFBBF24), size: 20),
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
                            Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                gradient: const LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: [Color(0xFF4ADE80), Color(0xFFFBBF24)],
                                ),
                              ),
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.transparent,
                                  shadowColor: Colors.transparent,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                ),
                                icon: const Icon(Icons.download_rounded, color: Colors.black, size: 18),
                                label: const Text('Spotify Import', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                                onPressed: _showSpotifyImportDialog,
                              ),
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

                    if (_isPlaylistReorderUnlocked && q.isEmpty) {
                      return ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: _playlists.length,
                        proxyDecorator: (child, index, animation) {
                          return Material(
                            color: Colors.transparent,
                            elevation: 6,
                            shadowColor: Colors.black54,
                            child: child,
                          );
                        },
                        onReorderItem: (oldIndex, newIndex) {
                          HapticFeedback.mediumImpact();
                          setState(() {
                            final updated = List<Playlist>.from(_playlists);
                            final item = updated.removeAt(oldIndex);
                            updated.insert(newIndex, item);
                            _playlists = updated;
                          });
                          _storageService.reorderPlaylists(oldIndex, newIndex);
                        },
                        itemBuilder: (context, index) {
                          final playlist = _playlists[index];
                          return Padding(
                            key: ValueKey('pl_order_${playlist.id}'),
                            padding: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(color: AppTheme.accent.withValues(alpha: 0.35)),
                              ),
                              tileColor: AppTheme.surface,
                              leading: _buildPlaylistArtwork(playlist.coverUrl, size: 48, radius: 8),
                              title: Text(playlist.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                              subtitle: Text(
                                '${playlist.tracks.length} tracks • Drag to reorder',
                                style: const TextStyle(color: AppTheme.accent, fontSize: 12),
                              ),
                              trailing: ReorderableDragStartListener(
                                index: index,
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                  child: Icon(
                                    Icons.drag_indicator_rounded,
                                    color: AppTheme.accent,
                                    size: 22,
                                  ),
                                ),
                              ),
                              onTap: () => _showPlaylistDetails(playlist),
                              onLongPress: () => _showPlaylistLongPressActions(playlist),
                            ),
                          );
                        },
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
                          leading: _buildPlaylistArtwork(playlist.coverUrl, size: 48, radius: 8),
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
                  ]),
                ),
              ),
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ChristmasBottomArtwork(topSpacing: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpotifyMarkPainter extends CustomPainter {
  final Color circleColor;
  final Color waveColor;

  const _SpotifyMarkPainter({
    required this.circleColor,
    required this.waveColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = circleColor
        ..isAntiAlias = true,
    );

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(-0.14); // Signature subtle Spotify tilt

    void drawWave(double y, double halfSpan, double arch, double strokeW) {
      final path = Path()
        ..moveTo(-halfSpan, y + arch * 0.45)
        ..quadraticBezierTo(0, y - arch, halfSpan, y + arch * 0.55);
      canvas.drawPath(
        path,
        Paint()
          ..color = waveColor
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = strokeW
          ..isAntiAlias = true,
      );
    }

    drawWave(-radius * 0.30, radius * 0.54, radius * 0.24, radius * 0.21);
    drawWave(radius * 0.02, radius * 0.46, radius * 0.19, radius * 0.17);
    drawWave(radius * 0.32, radius * 0.36, radius * 0.15, radius * 0.14);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SpotifyMarkPainter oldDelegate) =>
      oldDelegate.circleColor != circleColor || oldDelegate.waveColor != waveColor;
}
