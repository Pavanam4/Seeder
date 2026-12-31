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

  static const MethodChannel _platformChannel =
      MethodChannel('com.seeder.seeder_player/updater');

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
    bool copied = false;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF121215),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(color: Colors.white.withValues(alpha: 0.07), width: 0.8),
            ),
          ),
          padding: EdgeInsets.fromLTRB(
            20,
            12,
            20,
            MediaQuery.of(ctx).padding.bottom + 18,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBBF24).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFFBBF24).withValues(alpha: 0.28),
                      ),
                    ),
                    child: const Icon(
                      Icons.folder_outlined,
                      color: Color(0xFFFBBF24),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Offline Storage',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${info.fileCount} offline ${info.fileCount == 1 ? 'song' : 'songs'} • ${info.totalMb.toStringAsFixed(1)} MB used',
                          style: const TextStyle(
                            color: Color(0xFFFBBF24),
                            fontWeight: FontWeight.w600,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'FILE PATH',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.0,
                      color: Colors.white38,
                    ),
                  ),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      Clipboard.setData(ClipboardData(text: info.folderPath));
                      setSheetState(() => copied = true);
                    },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          copied ? Icons.check_rounded : Icons.copy_rounded,
                          size: 13,
                          color: copied ? const Color(0xFF4ADE80) : const Color(0xFFFBBF24),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          copied ? 'Copied' : 'Copy path',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: copied ? const Color(0xFF4ADE80) : const Color(0xFFFBBF24),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF18181D),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
                ),
                child: SelectableText(
                  info.folderPath,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12.5,
                    height: 1.45,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.07),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text(
                    'Done',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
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
      backgroundColor: const Color(0xFF121215),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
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
              final headerArt = (playlist.coverUrl ?? '').trim().isNotEmpty
                  ? playlist.coverUrl
                  : (playlist.tracks.isNotEmpty ? playlist.tracks.first.thumbnailUrl : null);

              return Padding(
                padding: EdgeInsets.only(bottom: kbInset),
                child: DraggableScrollableSheet(
                  expand: false,
                  initialChildSize: isLandscape ? 0.96 : 0.78,
                  maxChildSize: isLandscape ? 0.98 : 0.94,
                  minChildSize: 0.45,
                  builder: (_, scrollController) => Container(
                    decoration: BoxDecoration(
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                      border: Border(
                        top: BorderSide(color: Colors.white.withValues(alpha: 0.07), width: 0.8),
                      ),
                    ),
                    padding: EdgeInsets.fromLTRB(16, isLandscape ? 8 : 12, 16, isLandscape ? 8 : 12),
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Sheet drag handle
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          margin: EdgeInsets.only(bottom: isLandscape ? 8 : 14),
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      // Row 1: Clean Playlist Header (no delete button, no yellow badge dot)
                      Row(
                        children: [
                          GestureDetector(
                            onTap: (!isPermanentDownloaded && !isLikedSongs)
                                ? () => _showEditPlaylistDialog(playlist)
                                : null,
                            child: _buildPlaylistArtwork(
                              headerArt,
                              size: isLandscape ? 48 : 58,
                              radius: 12,
                              fallbackIcon: isPermanentDownloaded
                                  ? Icons.download_done_rounded
                                  : isLikedSongs
                                      ? Icons.favorite_rounded
                                      : Icons.queue_music_rounded,
                            ),
                          ),
                          const SizedBox(width: 14),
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
                                    letterSpacing: -0.4,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  isEditing
                                      ? '${playlist.tracks.length} tracks • Drag to reorder'
                                      : isPermanentDownloaded
                                          ? '${playlist.tracks.length} offline songs'
                                          : '${playlist.tracks.length} ${playlist.tracks.length == 1 ? 'song' : 'songs'}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13, color: Colors.white54),
                                ),
                              ],
                            ),
                          ),
                          if (!isPermanentDownloaded && !isLikedSongs)
                            IconButton(
                              tooltip: 'Edit playlist',
                              icon: const Icon(Icons.edit_outlined, color: Colors.white60, size: 20),
                              onPressed: () => _showEditPlaylistDialog(playlist),
                            ),
                        ],
                      ),
                      SizedBox(height: isLandscape ? 10 : 14),
                      // Row 2: Clean action bar (Crisp white Play/Playing pill + subtle circular controls)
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
                                    backgroundColor: showPlaying
                                        ? const Color(0xFFFBBF24)
                                        : Colors.white,
                                    foregroundColor: Colors.black,
                                    elevation: 0,
                                    shape: const StadiumBorder(),
                                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                  ),
                                  icon: Icon(
                                    showPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                    size: 20,
                                  ),
                                  label: Text(
                                    showPlaying ? 'Pause' : 'Play',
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
                              icon: showTrackSearch ? Icons.close_rounded : Icons.search_rounded,
                              color: showTrackSearch ? const Color(0xFFFBBF24) : Colors.white70,
                              active: showTrackSearch,
                              tooltip: 'Search songs',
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
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFBBF24).withValues(alpha: 0.14),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: const Color(0xFFFBBF24).withValues(alpha: 0.45),
                                          ),
                                        ),
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            SizedBox(
                                              width: 22,
                                              height: 22,
                                              child: CircularProgressIndicator(
                                                value: batch!.fraction > 0 ? batch.fraction : null,
                                                strokeWidth: 2.0,
                                                backgroundColor: Colors.white12,
                                                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFFBBF24)),
                                              ),
                                            ),
                                            const Icon(Icons.pause_rounded, size: 14, color: Color(0xFFFBBF24)),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                return _buildPlaylistActionPill(
                                  icon: allDownloaded
                                      ? Icons.download_done_rounded
                                      : Icons.arrow_downward_rounded,
                                  color: allDownloaded ? const Color(0xFFFBBF24) : Colors.white70,
                                  active: allDownloaded,
                                  tooltip: allDownloaded
                                      ? 'Downloaded offline'
                                      : 'Download playlist',
                                  onTap: () => _downloadService.downloadPlaylist(playlist),
                                );
                              },
                            ),
                          ],
                          if (isPermanentDownloaded) ...[
                            const SizedBox(width: 8),
                            _buildPlaylistActionPill(
                              icon: Icons.folder_outlined,
                              color: Colors.white70,
                              active: false,
                              tooltip: 'View storage folder',
                              onTap: _showDownloadsFolderInfo,
                            ),
                          ],
                          if (!isPermanentDownloaded && !isLikedSongs && playlist.tracks.length > 1 && q.isEmpty) ...[
                            const SizedBox(width: 8),
                            _buildPlaylistActionPill(
                              icon: isEditing ? Icons.check_rounded : Icons.swap_vert_rounded,
                              color: isEditing ? const Color(0xFFFBBF24) : Colors.white70,
                              active: isEditing,
                              tooltip: isEditing ? 'Done reordering' : 'Reorder tracks',
                              onTap: () => setSheetState(() => isEditing = !isEditing),
                            ),
                          ],
                        ],
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        child: showTrackSearch
                            ? Padding(
                                padding: EdgeInsets.only(
                                  top: isLandscape ? 8 : 12,
                                  bottom: isLandscape ? 4 : 2,
                                ),
                                child: SmoothSearchBar(
                                  controller: trackSearchController,
                                  autofocus: true,
                                  dense: true,
                                  hintText: 'Search songs in "${playlist.name}"...',
                                  onChanged: (val) => setSheetState(() => trackSearchQuery = val),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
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
                            final showCountdown =
                                dur.inSeconds > 0 && remaining >= 0 && remaining <= 20;
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                HapticFeedback.lightImpact();
                                widget.audioHandler.skipToNext();
                              },
                              child: Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Row(
                                  children: [
                                    if (next.thumbnailUrl.isNotEmpty)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: Image.network(
                                          next.thumbnailUrl,
                                          width: 18,
                                          height: 18,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) => const Icon(
                                            Icons.skip_next_rounded,
                                            size: 14,
                                            color: Colors.white54,
                                          ),
                                        ),
                                      )
                                    else
                                      const Icon(
                                        Icons.skip_next_rounded,
                                        size: 14,
                                        color: Colors.white54,
                                      ),
                                    const SizedBox(width: 7),
                                    Text(
                                      showCountdown ? 'Next in ${remaining}s' : 'Up next',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: showCountdown
                                            ? const Color(0xFFFBBF24)
                                            : Colors.white38,
                                      ),
                                    ),
                                    const Text(
                                      ' • ',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: Colors.white24,
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        next.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white70,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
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
                            margin: const EdgeInsets.only(top: 12),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1A1A1F),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Downloading (${batch.completed}/${batch.total}): ${batch.currentTitle}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${(batch.fraction * 100).round()}%',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFFFBBF24),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: batch.fraction,
                                    minHeight: 3.5,
                                    backgroundColor: Colors.white12,
                                    valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFFBBF24)),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 10),
                      Divider(
                        height: 1,
                        thickness: 0.6,
                        color: Colors.white.withValues(alpha: 0.07),
                      ),
                      Expanded(
                        child: visibleTracks.isEmpty
                            ? Center(
                                child: Text(
                                  playlist.tracks.isEmpty
                                      ? (isPermanentDownloaded
                                          ? 'No offline songs yet.\nLong-press any song and tap Download.'
                                          : 'This playlist is empty.')
                                      : 'No songs match "$trackSearchQuery".',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white54, fontSize: 13),
                                ),
                              )
                            : (isEditing && !isPermanentDownloaded && q.isEmpty)
                                ? ReorderableListView.builder(
                                    scrollController: scrollController,
                                    buildDefaultDragHandles: false,
                                    padding: const EdgeInsets.only(top: 6),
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
                                      return InkWell(
                                        key: ValueKey('${playlist.id}_${track.id}_$index'),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 7),
                                          child: Row(
                                            children: [
                                              ReorderableDragStartListener(
                                                index: index,
                                                child: const Padding(
                                                  padding: EdgeInsets.only(right: 12),
                                                  child: Icon(
                                                    Icons.drag_handle_rounded,
                                                    color: Colors.white54,
                                                    size: 20,
                                                  ),
                                                ),
                                              ),
                                              Container(
                                                width: 46,
                                                height: 46,
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF1C1C21),
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                                child: track.thumbnailUrl.isNotEmpty
                                                    ? ClipRRect(
                                                        borderRadius: BorderRadius.circular(8),
                                                        child: Image.network(
                                                          track.thumbnailUrl,
                                                          fit: BoxFit.cover,
                                                          errorBuilder: (_, __, ___) =>
                                                              const Icon(Icons.music_note, color: Colors.white54),
                                                        ),
                                                      )
                                                    : const Icon(Icons.music_note, color: Colors.white54),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      track.title,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 14.5,
                                                        fontWeight: FontWeight.w600,
                                                        color: Colors.white,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      track.artist,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontSize: 12.5,
                                                        color: Colors.white54,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              IconButton(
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
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  )
                                : ValueListenableBuilder<Map<String, double>>(
                                    valueListenable: _downloadService.downloadProgressNotifier,
                                    builder: (_, progressMap, __) => StreamBuilder(
                                      stream: widget.audioHandler.playbackState,
                                      builder: (_, stateSnap) {
                                        final currentPlayingId = widget.audioHandler.currentTrack?.id;
                                        final isPlayingState = stateSnap.data?.playing ?? false;

                                        return ListView.builder(
                                          controller: scrollController,
                                          padding: const EdgeInsets.only(top: 6, bottom: 16),
                                          itemCount: visibleTracks.length,
                                          itemBuilder: (_, index) {
                                            final track = visibleTracks[index];
                                            final dlProgress = progressMap[track.id];
                                            final isOffline = _downloadService.isDownloaded(track.id);
                                            final isCurrentTrack = currentPlayingId == track.id;

                                            return InkWell(
                                              borderRadius: BorderRadius.circular(10),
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
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                                                child: Row(
                                                  children: [
                                                    Stack(
                                                      alignment: Alignment.center,
                                                      children: [
                                                        Container(
                                                          width: 48,
                                                          height: 48,
                                                          decoration: BoxDecoration(
                                                            color: const Color(0xFF1C1C21),
                                                            borderRadius: BorderRadius.circular(8),
                                                          ),
                                                          child: track.thumbnailUrl.isNotEmpty
                                                              ? ClipRRect(
                                                                  borderRadius: BorderRadius.circular(8),
                                                                  child: Image.network(
                                                                    track.thumbnailUrl,
                                                                    fit: BoxFit.cover,
                                                                    errorBuilder: (_, __, ___) =>
                                                                        const Icon(Icons.music_note, color: Colors.white54),
                                                                  ),
                                                                )
                                                              : const Icon(Icons.music_note, color: Colors.white54),
                                                        ),
                                                        if (isCurrentTrack)
                                                          Container(
                                                            width: 48,
                                                            height: 48,
                                                            decoration: BoxDecoration(
                                                              color: Colors.black.withValues(alpha: 0.55),
                                                              borderRadius: BorderRadius.circular(8),
                                                            ),
                                                            child: Icon(
                                                              isPlayingState
                                                                  ? Icons.equalizer_rounded
                                                                  : Icons.pause_rounded,
                                                              color: const Color(0xFFFBBF24),
                                                              size: 20,
                                                            ),
                                                          ),
                                                      ],
                                                    ),
                                                    const SizedBox(width: 12),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          Text(
                                                            track.title,
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: TextStyle(
                                                              fontSize: 14.5,
                                                              fontWeight: isCurrentTrack
                                                                  ? FontWeight.w700
                                                                  : FontWeight.w600,
                                                              color: isCurrentTrack
                                                                  ? const Color(0xFFFBBF24)
                                                                  : Colors.white,
                                                            ),
                                                          ),
                                                          const SizedBox(height: 3),
                                                          if (dlProgress != null)
                                                            Padding(
                                                              padding: const EdgeInsets.only(top: 3),
                                                              child: LinearProgressIndicator(
                                                                value: dlProgress,
                                                                minHeight: 3,
                                                                backgroundColor: Colors.white12,
                                                                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFFBBF24)),
                                                              ),
                                                            )
                                                          else
                                                            Row(
                                                              children: [
                                                                if (isOffline) ...[
                                                                  const Icon(
                                                                    Icons.arrow_circle_down_rounded,
                                                                    size: 13,
                                                                    color: Color(0xFFFBBF24),
                                                                  ),
                                                                  const SizedBox(width: 5),
                                                                ],
                                                                Expanded(
                                                                  child: Text(
                                                                    track.artist,
                                                                    maxLines: 1,
                                                                    overflow: TextOverflow.ellipsis,
                                                                    style: const TextStyle(
                                                                      fontSize: 12.5,
                                                                      color: Colors.white54,
                                                                    ),
                                                                  ),
                                                                ),
                                                              ],
                                                            ),
                                                        ],
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    if (isPermanentDownloaded)
                                                      IconButton(
                                                        icon: const Icon(
                                                          Icons.delete_outline_rounded,
                                                          color: Colors.white38,
                                                          size: 19,
                                                        ),
                                                        onPressed: () =>
                                                            _downloadService.removeDownload(track.id),
                                                      )
                                                    else if (isLikedSongs)
                                                      IconButton(
                                                        icon: const Icon(
                                                          Icons.favorite_rounded,
                                                          color: Color(0xFFEF4444),
                                                          size: 19,
                                                        ),
                                                        onPressed: () =>
                                                            _storageService.toggleLike(track),
                                                      )
                                                    else
                                                      Text(
                                                        track.duration,
                                                        style: const TextStyle(
                                                          fontSize: 12,
                                                          color: Colors.white38,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            );
                                          },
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
    final String q = _playlistSearchQuery.trim().toLowerCase();
    final List<Playlist> filteredPlaylists = q.isEmpty
        ? _playlists
        : _playlists.where((p) => p.name.toLowerCase().contains(q)).toList();
    final bool showPinnedLiked = q.isEmpty || 'liked songs'.contains(q);
    final bool showPinnedDownloaded = q.isEmpty || 'downloaded'.contains(q);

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
              // Clean Editorial Header (inline morph search, no + button)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 200),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeIn,
                    child: _showPlaylistSearch
                        ? Row(
                            key: const ValueKey('lib_search_header'),
                            children: [
                              Expanded(
                                child: SmoothSearchBar(
                                  controller: _playlistSearchController,
                                  autofocus: true,
                                  dense: true,
                                  hintText: 'Search your library...',
                                  onChanged: (val) =>
                                      setState(() => _playlistSearchQuery = val),
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _showPlaylistSearch = false;
                                    _playlistSearchQuery = '';
                                    _playlistSearchController.clear();
                                  });
                                },
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white70,
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                ),
                                child: const Text(
                                  'Cancel',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Row(
                            key: const ValueKey('lib_title_header'),
                            children: [
                              ValueListenableBuilder<CloudUserProfile?>(
                                valueListenable: CloudSyncService().userNotifier,
                                builder: (_, user, __) => GestureDetector(
                                  onTap: () {
                                    HapticFeedback.lightImpact();
                                    showLoginSheet(context);
                                  },
                                  child: Container(
                                    width: 32,
                                    height: 32,
                                    margin: const EdgeInsets.only(right: 12),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: user != null
                                          ? const Color(0xFFFBBF24).withValues(alpha: 0.16)
                                          : Colors.white.withValues(alpha: 0.08),
                                    ),
                                    child: Icon(
                                      user != null
                                          ? Icons.cloud_done_rounded
                                          : Icons.person_outline_rounded,
                                      size: 17,
                                      color: user != null
                                          ? const Color(0xFFFBBF24)
                                          : Colors.white70,
                                    ),
                                  ),
                                ),
                              ),
                              const Expanded(
                                child: Text(
                                  'Your Library',
                                  style: TextStyle(
                                    fontSize: 25,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.4,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Search library',
                                icon: const Icon(
                                  Icons.search_rounded,
                                  size: 24,
                                  color: Colors.white70,
                                ),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _showPlaylistSearch = true;
                                    _isPlaylistReorderUnlocked = false;
                                  });
                                },
                              ),
                              IconButton(
                                tooltip: 'Import from Spotify',
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  _showSpotifyImportDialog();
                                },
                                icon: const CustomPaint(
                                  size: Size(21, 21),
                                  painter: _SpotifyMarkPainter(
                                    circleColor: Color(0xFF1DB954),
                                    waveColor: Color(0xFF0A0A0C),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),

              // Unified Borderless List (Pinned Liked & Downloaded + Playlists)
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showPinnedLiked)
                      _buildEditorialLibraryRow(
                        artwork: Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF5B21B6), Color(0xFFBE185D)],
                            ),
                          ),
                          child: const Icon(
                            Icons.favorite_rounded,
                            color: Colors.white,
                            size: 26,
                          ),
                        ),
                        title: 'Liked Songs',
                        subtitle:
                            '${_likedTracks.length} ${_likedTracks.length == 1 ? 'song' : 'songs'}',
                        pinned: true,
                        trailing: _likedTracks.isNotEmpty
                            ? IconButton(
                                tooltip: 'Play Liked Songs',
                                icon: const Icon(
                                  Icons.play_circle_fill_rounded,
                                  size: 32,
                                  color: Colors.white,
                                ),
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  widget.audioHandler.playTrack(
                                    _likedTracks[0],
                                    _likedTracks,
                                  );
                                },
                              )
                            : null,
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
                      ),

                    if (showPinnedDownloaded)
                      _buildEditorialLibraryRow(
                        artwork: Container(
                          width: 58,
                          height: 58,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            color: const Color(0xFF231D10),
                          ),
                          child: const Icon(
                            Icons.download_done_rounded,
                            color: Color(0xFFFBBF24),
                            size: 26,
                          ),
                        ),
                        title: 'Downloaded',
                        subtitle: '${_downloadedTracks.length} offline',
                        pinned: true,
                        trailing: IconButton(
                          tooltip: 'Storage folder',
                          icon: const Icon(
                            Icons.folder_outlined,
                            size: 20,
                            color: Colors.white38,
                          ),
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            _showDownloadsFolderInfo();
                          },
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

                    // Subtle Playlists subheader + reorder toggle
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _playlists.isEmpty
                                ? 'PLAYLISTS'
                                : 'PLAYLISTS · ${_playlists.length}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.1,
                              color: Colors.white38,
                            ),
                          ),
                          if (_playlists.length > 1 && q.isEmpty)
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _isPlaylistReorderUnlocked =
                                      !_isPlaylistReorderUnlocked;
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      _isPlaylistReorderUnlocked
                                          ? Icons.check_rounded
                                          : Icons.edit_outlined,
                                      size: 14,
                                      color: _isPlaylistReorderUnlocked
                                          ? const Color(0xFFFBBF24)
                                          : Colors.white54,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      _isPlaylistReorderUnlocked ? 'Done' : 'Edit order',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: _isPlaylistReorderUnlocked
                                            ? const Color(0xFFFBBF24)
                                            : Colors.white54,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    if (_playlists.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        child: Column(
                          children: [
                            _buildEditorialLibraryRow(
                              artwork: Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  color: const Color(0xFF18181C),
                                ),
                                child: const Icon(
                                  Icons.add_rounded,
                                  size: 28,
                                  color: Colors.white70,
                                ),
                              ),
                              title: 'Create a playlist',
                              subtitle: 'Tap + to add your first mix',
                              onTap: _showCreatePlaylistDialog,
                            ),
                            _buildEditorialLibraryRow(
                              artwork: Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  color: const Color(0xFF18181C),
                                ),
                                child: const Center(
                                  child: CustomPaint(
                                    size: Size(24, 24),
                                    painter: _SpotifyMarkPainter(
                                      circleColor: Color(0xFF1DB954),
                                      waveColor: Color(0xFF18181C),
                                    ),
                                  ),
                                ),
                              ),
                              title: 'Import from Spotify',
                              subtitle: 'Paste a public playlist link',
                              onTap: _showSpotifyImportDialog,
                            ),
                          ],
                        ),
                      )
                    else if (filteredPlaylists.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            'No playlists match "$_playlistSearchQuery"',
                            style: const TextStyle(color: Colors.white54, fontSize: 13),
                          ),
                        ),
                      )
                    else if (_isPlaylistReorderUnlocked && q.isEmpty)
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        itemCount: _playlists.length,
                        proxyDecorator: (child, index, animation) {
                          return Material(
                            color: const Color(0xFF18181C),
                            elevation: 6,
                            shadowColor: Colors.black87,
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
                          final art = (playlist.coverUrl ?? '').trim().isNotEmpty
                              ? playlist.coverUrl
                              : (playlist.tracks.isNotEmpty
                                  ? playlist.tracks.first.thumbnailUrl
                                  : null);
                          return Container(
                            key: ValueKey('pl_order_${playlist.id}'),
                            child: _buildEditorialLibraryRow(
                              artwork: _buildPlaylistArtwork(art, size: 58, radius: 10),
                              title: playlist.name,
                              subtitle:
                                  '${playlist.tracks.length} ${playlist.tracks.length == 1 ? 'song' : 'songs'}',
                              trailing: ReorderableDragStartListener(
                                index: index,
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                  child: Icon(
                                    Icons.drag_handle_rounded,
                                    color: Color(0xFFFBBF24),
                                    size: 22,
                                  ),
                                ),
                              ),
                              onTap: () => _showPlaylistDetails(playlist),
                              onLongPress: () => _showPlaylistLongPressActions(playlist),
                            ),
                          );
                        },
                      )
                    else
                      for (final playlist in filteredPlaylists)
                        _buildEditorialLibraryRow(
                          artwork: _buildPlaylistArtwork(
                            (playlist.coverUrl ?? '').trim().isNotEmpty
                                ? playlist.coverUrl
                                : (playlist.tracks.isNotEmpty
                                    ? playlist.tracks.first.thumbnailUrl
                                    : null),
                            size: 58,
                            radius: 10,
                          ),
                          title: playlist.name,
                          subtitle:
                              'Playlist • ${playlist.tracks.length} ${playlist.tracks.length == 1 ? 'song' : 'songs'}',
                          trailing: IconButton(
                            tooltip: 'Playlist options',
                            icon: const Icon(
                              Icons.more_vert_rounded,
                              size: 20,
                              color: Colors.white38,
                            ),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              _showPlaylistLongPressActions(playlist);
                            },
                          ),
                          onTap: () => _showPlaylistDetails(playlist),
                          onLongPress: () => _showPlaylistLongPressActions(playlist),
                        ),
                  ],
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

  Widget _buildEditorialLibraryRow({
    required Widget artwork,
    required String title,
    required String subtitle,
    bool pinned = false,
    Widget? trailing,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            artwork,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (pinned) ...[
                        const Icon(
                          Icons.push_pin_rounded,
                          size: 12,
                          color: Color(0xFFFBBF24),
                        ),
                        const SizedBox(width: 5),
                      ],
                      Expanded(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: Colors.white54,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (trailing != null) trailing,
          ],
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
