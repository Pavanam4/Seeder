import 'dart:async';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../services/audio_player_handler.dart';
import '../services/earbuds_service.dart';
import '../services/seasonal_theme_service.dart';
import '../services/smart_notification_service.dart';
import '../services/storage_service.dart';
import '../services/update_service.dart';
import '../widgets/christmas_theme_widgets.dart';
import '../widgets/connect_devices_sheet.dart';
import '../widgets/earbuds_status_banner.dart';
import '../widgets/mini_player.dart';
import '../widgets/now_playing_theater.dart';
import 'home_screen.dart';
import 'search_screen.dart';
import 'library_screen.dart';
import 'updates_screen.dart';

class MainShell extends StatefulWidget {
  final AudioPlayerHandler audioHandler;

  const MainShell({super.key, required this.audioHandler});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;
  final StorageService _storageService = StorageService();
  final GlobalKey _portraitIslandKey = GlobalKey();
  final GlobalKey _landscapeRailKey = GlobalKey();
  final SnowTouchController _snowTouchController = SnowTouchController();
  Timer? _bgAlertPollTimer;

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
    EarbudsService().init();
    EarbudsService().attachAudioHandler(widget.audioHandler);
    UpdateService().checkOnStartup();
    UpdateService().triggerBackgroundCheckNow();
    _bgAlertPollTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      UpdateService().triggerBackgroundCheckNow();
    });
    UpdateService().availableUpdateNotifier.addListener(_onUpdateAvailable);
    SmartNotificationService().pendingTappedTrackNotifier.addListener(_onNotificationTrackTapped);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SmartNotificationService().consumePendingNotificationTrack();
      _onNotificationTrackTapped();
    });
  }

  @override
  void dispose() {
    _bgAlertPollTimer?.cancel();
    widget.audioHandler.statusNotifier.removeListener(_onAudioStatusChanged);
    UpdateService().availableUpdateNotifier.removeListener(_onUpdateAvailable);
    SmartNotificationService().pendingTappedTrackNotifier.removeListener(_onNotificationTrackTapped);
    super.dispose();
  }

  void _onNotificationTrackTapped() {
    final track = SmartNotificationService().pendingTappedTrackNotifier.value;
    if (track == null || !mounted) return;
    SmartNotificationService().pendingTappedTrackNotifier.value = null;
    setState(() => _currentIndex = 0);
    widget.audioHandler.playTrack(track, [track]);
    Future.delayed(const Duration(milliseconds: 220), () {
      if (mounted) _openNowPlayingTheater();
    });
  }

  bool _updateDialogShown = false;

  void _onUpdateAvailable() {
    final update = UpdateService().availableUpdateNotifier.value;
    if (update == null || !mounted || _updateDialogShown) return;
    _updateDialogShown = true;

    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppTheme.accent.withValues(alpha: 0.24),
                const Color(0xFF141316),
              ],
            ),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.system_update_rounded, color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'NEW UPDATE',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.3,
                            color: AppTheme.accent,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Seeder v${update.version}',
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (update.notes.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  update.notes,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, height: 1.4, color: AppTheme.textSecondary),
                ),
              ],
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white70,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: const StadiumBorder(),
                      ),
                      onPressed: () => Navigator.pop(dialogCtx),
                      child: const Text('Later', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: ValueListenableBuilder<UpdateDownloadState>(
                      valueListenable: UpdateService().downloadStateNotifier,
                      builder: (_, dlState, __) {
                        final isDownloaded = dlState == UpdateDownloadState.downloaded;
                        final isPaused = dlState == UpdateDownloadState.paused;
                        return ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isDownloaded ? const Color(0xFF4ADE80) : Colors.white,
                            foregroundColor: const Color(0xFF141316),
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: const StadiumBorder(),
                          ),
                          icon: Icon(
                            isDownloaded
                                ? Icons.install_mobile_rounded
                                : (isPaused ? Icons.play_arrow_rounded : Icons.download_rounded),
                            size: 18,
                          ),
                          label: Text(
                            isDownloaded
                                ? 'Install Update'
                                : (isPaused ? 'Resume Update' : 'Get Update'),
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                          ),
                          onPressed: () {
                            Navigator.pop(dialogCtx);
                            if (isDownloaded) {
                              UpdateService().installDownloadedUpdate(update);
                            } else {
                              Navigator.of(context).push(
                                MaterialPageRoute(builder: (_) => const UpdatesScreen()),
                              );
                            }
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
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
    const quickNames = ['Car Mix', 'Road Trip', 'Chill', 'Workout', 'Night'];
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          decoration: BoxDecoration(
            color: const Color(0xFF141316),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'New Playlist',
                style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: MediaQuery.of(context).orientation != Orientation.landscape,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Give it a name...',
                  hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 13.5),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.06),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 30,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: quickNames.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final preset = quickNames[i];
                    return GestureDetector(
                      onTap: () async {
                        await _storageService.createPlaylist(preset);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) setState(() => _currentIndex = 2);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.07),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                        ),
                        child: Text(
                          preset,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white60,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF141316),
                      elevation: 0,
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                    ),
                    onPressed: () async {
                      final name = controller.text.trim();
                      if (name.isNotEmpty) {
                        await _storageService.createPlaylist(name);
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) setState(() => _currentIndex = 2);
                      }
                    },
                    child: const Text('Create', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                  ),
                ],
              ),
            ],
          ),
        ),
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
      return ValueListenableBuilder<bool>(
        valueListenable: SeasonalThemeService().christmasActiveNotifier,
        builder: (_, xmasActive, child) => Stack(
          children: [
            child!,
            if (xmasActive)
              Positioned.fill(
                child: ChristmasSnowfallOverlay(
                  key: const ValueKey('xmas_snow_landscape'),
                  islandKey: _landscapeRailKey,
                  touchController: _snowTouchController,
                ),
              ),
            const Positioned.fill(
              child: RampFloatingSpeakerControl(),
            ),
          ],
        ),
        child: Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          body: SafeArea(
            child: Row(
              children: [
                // Car & Landscape Floating Pill Left Navigation Rail
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
                  child: Container(
                    key: _landscapeRailKey,
                    width: 74,
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141316),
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
                              color: const Color(0xFFFBBF24).withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: const Icon(
                              Icons.directions_car_rounded,
                              size: 22,
                              color: Color(0xFFFBBF24),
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
                child: Column(
                  children: [
                    EarbudsStatusBanner(
                      audioHandler: widget.audioHandler,
                    ),
                    const RampStatusStrip(),
                    Expanded(
                      child: IndexedStack(
                        index: _currentIndex,
                        children: _pages,
                      ),
                    ),
                  ],
                ),
              ),
              MiniPlayer(
                audioHandler: widget.audioHandler,
                isLandscapeDock: true,
              ),
            ],
          ),
        ),
      ),
      );
    }

    return ValueListenableBuilder<bool>(
      valueListenable: SeasonalThemeService().christmasActiveNotifier,
      builder: (_, xmasActive, child) => Stack(
        children: [
          child!,
          if (xmasActive)
            Positioned.fill(
              child: ChristmasSnowfallOverlay(
                key: const ValueKey('xmas_snow_portrait'),
                islandKey: _portraitIslandKey,
                touchController: _snowTouchController,
              ),
            ),
          const Positioned.fill(
            child: RampFloatingSpeakerControl(),
          ),
        ],
      ),
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EarbudsStatusBanner(audioHandler: widget.audioHandler),
                  const RampStatusStrip(),
                ],
              ),
            ),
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
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerMove: (event) {
              final width =
                  (_portraitIslandKey.currentContext?.findRenderObject() as RenderBox?)
                          ?.size
                          .width ??
                      340.0;
              _snowTouchController.handleDrag(
                event.localPosition.dx,
                event.delta.dx,
                width,
              );
            },
            child: Container(
              key: _portraitIslandKey,
              height: 62,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF141316),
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
      onTap: () {
        if (index != 0) {
          EarbudsService().setTopBannerVisible(true);
        }
        setState(() => _currentIndex = index);
      },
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
              color: isSelected ? const Color(0xFF141316) : Colors.white.withValues(alpha: 0.58),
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
                          color: Color(0xFF141316),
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
            color: isSelected ? const Color(0xFF141316) : Colors.white.withValues(alpha: 0.60),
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
