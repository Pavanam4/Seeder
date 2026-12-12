import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../services/audio_player_handler.dart';
import '../services/storage_service.dart';
import '../widgets/mini_player.dart';
import '../widgets/now_playing_theater.dart';
import 'home_screen.dart';
import 'search_screen.dart';
import 'library_screen.dart';

class MainShell extends StatefulWidget {
  final AudioPlayerHandler audioHandler;

  const MainShell({super.key, required this.audioHandler});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;
  final StorageService _storageService = StorageService();

  late final List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    _pages = [
      HomeScreen(audioHandler: widget.audioHandler),
      SearchScreen(audioHandler: widget.audioHandler),
      LibraryScreen(audioHandler: widget.audioHandler),
    ];
    widget.audioHandler.statusNotifier.addListener(_onAudioStatusChanged);
  }

  @override
  void dispose() {
    widget.audioHandler.statusNotifier.removeListener(_onAudioStatusChanged);
    super.dispose();
  }

  void _onAudioStatusChanged() {
    final msg = widget.audioHandler.statusNotifier.value;
    if (msg == null || msg.isEmpty || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppTheme.surfaceLight,
          content: Text(
            msg,
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          action: SnackBarAction(
            label: 'Downloads',
            textColor: AppTheme.accent,
            onPressed: () {
              if (mounted) setState(() => _currentIndex = 2);
            },
          ),
        ),
      );
    widget.audioHandler.statusNotifier.value = null;
  }

  void _showCreateModal() {
    final controller = TextEditingController();
    const quickNames = ['Car Mix', 'Road Trip', 'Chill Drive', 'Workout', 'Late Night'];
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.surfaceLight,
        title: const Text('Create New Playlist', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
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
                  hintText: 'Playlist name...',
                  hintStyle: TextStyle(color: AppTheme.textMuted),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Quick Car Presets (1-Tap)',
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
                          if (mounted) setState(() => _currentIndex = 2);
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
                if (mounted) setState(() => _currentIndex = 2);
              }
            },
          ),
        ],
      ),
    );
  }

  void _openNowPlayingTheater() {
    if (widget.audioHandler.mediaItem.value == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a song first to open Now Playing')),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => NowPlayingTheater(audioHandler: widget.audioHandler),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    if (isLandscape) {
      return Scaffold(
        backgroundColor: AppTheme.background,
        body: SafeArea(
          child: Row(
            children: [
              // Car & Landscape Floating Pill Left Navigation Rail
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
                child: Container(
                  width: 74,
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF14131E),
                    borderRadius: BorderRadius.circular(36),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.08), width: 1),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _buildCarRailItem(0, Icons.home_outlined, Icons.home_rounded, 'Home'),
                        const SizedBox(height: 10),
                        _buildCarRailItem(1, Icons.search_rounded, Icons.search_rounded, 'Search'),
                        const SizedBox(height: 10),
                        _buildCarRailItem(2, Icons.library_music_outlined, Icons.library_music_rounded, 'Library'),
                        const SizedBox(height: 10),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _showCreateModal,
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: Icon(
                              Icons.add_rounded,
                              size: 24,
                              color: Colors.white.withValues(alpha: 0.78),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          child: Divider(color: Colors.white.withValues(alpha: 0.10), height: 1),
                        ),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _openNowPlayingTheater,
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: const Color(0xFF1DB954).withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: const Icon(
                              Icons.directions_car_rounded,
                              size: 22,
                              color: Color(0xFF1DB954),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // Full-Height Main Content + Right-Side Car Player Dock
              Expanded(
                child: IndexedStack(
                  index: _currentIndex,
                  children: _pages,
                ),
              ),
              MiniPlayer(
                audioHandler: widget.audioHandler,
                isLandscapeDock: true,
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(
        children: [
          // Current Tab Page View
          Expanded(
            child: IndexedStack(
              index: _currentIndex,
              children: _pages,
            ),
          ),

          // Docked MiniPlayer flush above Bottom Navigation
          MiniPlayer(audioHandler: widget.audioHandler),
        ],
      ),

      // Floating Animated Pill Switcher (matching exact 4 items: Home, Search, Your Library, +)
      bottomNavigationBar: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          4,
          16,
          (MediaQuery.of(context).padding.bottom > 0
                  ? MediaQuery.of(context).padding.bottom
                  : 10) +
              4,
        ),
        child: Container(
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFF14131E),
            borderRadius: BorderRadius.circular(36),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08), width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.50),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildPillNavItem(0, Icons.home_outlined, Icons.home_rounded, 'Home'),
              _buildPillNavItem(1, Icons.search_rounded, Icons.search_rounded, 'Search'),
              _buildPillNavItem(2, Icons.library_music_outlined, Icons.library_music_rounded, 'Your Library'),
              _buildCreatePillItem(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPillNavItem(
    int index,
    IconData inactiveIcon,
    IconData activeIcon,
    String label,
  ) {
    final isSelected = _currentIndex == index;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _currentIndex = index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.symmetric(
          horizontal: isSelected ? 18 : 14,
          vertical: 10,
        ),
        decoration: BoxDecoration(
          color: isSelected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSelected ? activeIcon : inactiveIcon,
              size: 22,
              color: isSelected ? const Color(0xFF14131E) : Colors.white.withValues(alpha: 0.58),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              child: isSelected
                  ? Padding(
                      padding: const EdgeInsets.only(left: 7),
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF14131E),
                          letterSpacing: -0.2,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCarRailItem(
    int index,
    IconData inactiveIcon,
    IconData activeIcon,
    String label,
  ) {
    final isSelected = _currentIndex == index;
    return Tooltip(
      message: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _currentIndex = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: isSelected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Icon(
            isSelected ? activeIcon : inactiveIcon,
            size: 23,
            color: isSelected ? const Color(0xFF14131E) : Colors.white.withValues(alpha: 0.60),
          ),
        ),
      ),
    );
  }

  Widget _buildCreatePillItem() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _showCreateModal,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Icon(
          Icons.add_circle_outline_rounded,
          size: 24,
          color: Colors.white.withValues(alpha: 0.68),
        ),
      ),
    );
  }

}
