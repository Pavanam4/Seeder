import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../theme/app_theme.dart';
import '../models/track.dart';
import '../services/music_service.dart';
import '../services/audio_player_handler.dart';
import '../services/cloud_sync_service.dart';
import '../services/seasonal_theme_service.dart';
import '../services/storage_service.dart';
import '../services/update_service.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/christmas_gift_overlay.dart';
import '../widgets/christmas_theme_widgets.dart';
import '../widgets/connect_devices_sheet.dart';
import '../widgets/home_in_app_widgets.dart';
import '../widgets/login_sheet.dart';
import '../widgets/podcast_player_sheet.dart';
import '../widgets/smooth_search_bar.dart';
import '../widgets/wave_pull_refresh.dart';
import 'updates_screen.dart';

class HomeScreen extends StatefulWidget {
  final AudioPlayerHandler audioHandler;

  const HomeScreen({super.key, required this.audioHandler});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final MusicService _musicService = MusicService();
  final StorageService _storageService = StorageService();
  final CloudSyncService _cloudSync = CloudSyncService();
  String _selectedLanguage = 'all';
  bool _isPodcastMode = false;

  List<MusicTrack> _trendingTracks = [];
  List<MusicTrack> _regionalTracks = [];
  List<MusicTrack> _searchBasedTracks = [];
  List<MusicTrack> _moreTracks = [];
  List<MusicTrack> _recentTracks = [];
  List<MusicTrack> _podcasts = [];
  bool _isLoading = true;
  bool _isLoadingMore = false;
  bool _isLoadingPodcasts = false;
  int _feedPage = 0;
  Timer? _updateBadgeTimer;
  bool _updateBadgeVisible = true;
  bool _updateBadgePulse = false;

  final ScrollController _scrollController = ScrollController();
  final TextEditingController _podcastSearchController = TextEditingController();
  final GlobalKey _musicSwitcherKey = GlobalKey();

  final List<Map<String, String>> _languages = [
    {'key': 'all', 'name': 'All'},
    {'key': 'malayalam', 'name': 'Malayalam'},
    {'key': 'hindi', 'name': 'Hindi'},
    {'key': 'tamil', 'name': 'Tamil'},
    {'key': 'english', 'name': 'English'},
    {'key': 'punjabi', 'name': 'Punjabi'},
  ];

  @override
  void initState() {
    super.initState();
    _selectedLanguage = _cloudSync.musicLanguageNotifier.value;
    _cloudSync.userNotifier.addListener(_onCloudSyncUpdated);
    _cloudSync.lastSyncedAtNotifier.addListener(_onCloudSyncUpdated);
    _cloudSync.musicLanguageNotifier.addListener(_onCloudLanguageChanged);
    _scrollController.addListener(_onScroll);
    _storageService.getLikedTracks();
    _bootstrapHome();
    _updateBadgeTimer = Timer.periodic(const Duration(minutes: 5), (_) async {
      await UpdateService().checkForUpdates(silent: true);
      if (!mounted) return;
      if (UpdateService().availableUpdateNotifier.value != null) {
        setState(() {
          _updateBadgeVisible = true;
          _updateBadgePulse = !_updateBadgePulse;
        });
      }
    });
  }

  void _onScroll() {
    if (_isPodcastMode || _isLoadingMore) return;
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 360) {
      _loadMoreRecommendations();
    }
  }

  Future<void> _loadMoreRecommendations() async {
    if (_isLoadingMore) return;
    setState(() => _isLoadingMore = true);
    try {
      final recentSearches = await _storageService.getRecentSearches();
      final recentTracks = await _storageService.getRecentTracks();
      final likedTracks = await _storageService.getLikedTracks();

      final extra = await _musicService.getMoreRecommendations(
        languageKey: _selectedLanguage,
        page: _feedPage++,
        likedTracks: likedTracks,
        recentTracks: recentTracks,
        recentSearches: recentSearches,
      );
      if (mounted) {
        final existingIds = {
          ..._trendingTracks.map((t) => t.id),
          ..._regionalTracks.map((t) => t.id),
          ..._moreTracks.map((t) => t.id),
        };
        final fresh = extra.where((t) => !existingIds.contains(t.id)).toList();
        setState(() {
          _moreTracks = [..._moreTracks, ...fresh];
          _isLoadingMore = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingMore = false);
    }
  }

  Future<void> _loadPodcasts([String query = '']) async {
    setState(() => _isLoadingPodcasts = true);
    try {
      final results = await _musicService.searchPodcasts(
        query,
        languageKey: _selectedLanguage,
        limit: 18,
      );
      if (mounted) {
        setState(() {
          _podcasts = results;
          _isLoadingPodcasts = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoadingPodcasts = false);
    }
  }

  Future<void> _bootstrapHome() async {
    final recentTracks = await _storageService.getRecentTracks();
    final cached = await _storageService.getHomeFeedCache();

    if (cached != null &&
        cached.trending.isNotEmpty &&
        cached.language == _selectedLanguage) {
      if (mounted) {
        setState(() {
          _trendingTracks = cached.trending;
          _regionalTracks = cached.regional;
          _searchBasedTracks = cached.searchBased;
          _recentTracks = recentTracks;
          _isLoading = false;
        });
      }
      final ageMs = DateTime.now().millisecondsSinceEpoch - cached.cachedAtMs;
      if (ageMs > 30 * 60 * 1000) {
        _loadFeeds(showLoading: false);
      }
      return;
    }

    await _loadFeeds(showLoading: true);
  }

  void _onCloudSyncUpdated() {
    if (mounted) {
      _loadFeeds(showLoading: _trendingTracks.isEmpty);
    }
  }

  void _onCloudLanguageChanged() {
    final nextLang = _cloudSync.musicLanguageNotifier.value;
    if (mounted && nextLang != _selectedLanguage) {
      setState(() {
        _selectedLanguage = nextLang;
        _moreTracks = [];
        _feedPage = 0;
      });
      _loadFeeds(showLoading: true);
      if (_isPodcastMode) _loadPodcasts(_podcastSearchController.text);
    }
  }

  @override
  void dispose() {
    _updateBadgeTimer?.cancel();
    _scrollController.dispose();
    _podcastSearchController.dispose();
    _cloudSync.userNotifier.removeListener(_onCloudSyncUpdated);
    _cloudSync.lastSyncedAtNotifier.removeListener(_onCloudSyncUpdated);
    _cloudSync.musicLanguageNotifier.removeListener(_onCloudLanguageChanged);
    super.dispose();
  }

  Future<void> _loadFeeds({bool showLoading = true}) async {
    if (showLoading && _trendingTracks.isEmpty) {
      setState(() => _isLoading = true);
    }
    try {
      final recentSearches = await _storageService.getRecentSearches();
      final recentTracks = await _storageService.getRecentTracks();
      final likedTracks = await _storageService.getLikedTracks();

      final results = await Future.wait([
        _musicService.getMadeForYouFeed(
          languageKey: _selectedLanguage,
          likedTracks: likedTracks,
          recentTracks: recentTracks,
        ),
        _musicService.getRegionalFeed(_selectedLanguage),
        _musicService.getSearchBasedRecommendations(
          recentSearches,
          recentTracks,
          likedTracks: likedTracks,
          languageKey: _selectedLanguage,
        ),
      ]);

      await _storageService.saveHomeFeedCache(
        language: _selectedLanguage,
        mood: 'none',
        trending: results[0],
        regional: results[1],
        searchBased: results[2],
        moodTracks: const [],
      );

      if (mounted) {
        setState(() {
          if (results[0].isNotEmpty) _trendingTracks = results[0];
          if (results[1].isNotEmpty) _regionalTracks = results[1];
          if (results[2].isNotEmpty) _searchBasedTracks = results[2];
          _recentTracks = recentTracks;
          _isLoading = false;
        });
        for (final t in _trendingTracks.take(2)) {
          _musicService.prefetchStream(t);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning';
    if (hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  Future<void> _handlePullRefresh() async {
    if (_isPodcastMode) {
      await _loadPodcasts(_podcastSearchController.text);
    } else {
      await _loadFeeds(showLoading: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        clipBehavior: Clip.none,
        children: [
          SafeArea(
            child: WavePullRefresh(
          onRefresh: _handlePullRefresh,
          child: Builder(
            builder: (context) {
              final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;
              return ListView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: const EdgeInsets.only(bottom: 28),
                children: [
                  // Header: Top-left round profile icon + Greeting
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, isLandscape ? 8 : 16, 16, isLandscape ? 6 : 10),
                    child: Row(
                      children: [
                        ValueListenableBuilder<CloudUserProfile?>(
                          valueListenable: _cloudSync.userNotifier,
                          builder: (_, user, __) => GestureDetector(
                            onTap: () => showLoginSheet(context),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                CircleAvatar(
                                  radius: isLandscape ? 17 : 19,
                                  backgroundColor: AppTheme.surfaceLight,
                                  backgroundImage: (user?.photoUrl != null && user!.photoUrl!.isNotEmpty)
                                      ? NetworkImage(user.photoUrl!)
                                      : null,
                                  child: (user == null || user.photoUrl == null || user.photoUrl!.isEmpty)
                                      ? (user != null && user.displayName.isNotEmpty
                                          ? Text(
                                              user.displayName[0].toUpperCase(),
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            )
                                          : const Icon(
                                              Icons.person_outline_rounded,
                                              size: 20,
                                              color: AppTheme.textPrimary,
                                            ))
                                      : null,
                                ),
                                if (user != null)
                                  Positioned(
                                    right: -1,
                                    bottom: -1,
                                    child: Container(
                                      width: 11,
                                      height: 11,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFBBF24),
                                        shape: BoxShape.circle,
                                        border: Border.all(color: AppTheme.background, width: 2),
                                      ),
                                    ),
                                  ),
                                ValueListenableBuilder<bool>(
                                  valueListenable: SeasonalThemeService().christmasActiveNotifier,
                                  builder: (_, xmasActive, __) {
                                    if (!xmasActive) return const SizedBox.shrink();
                                    return Positioned(
                                      left: 1,
                                      top: isLandscape ? -14 : -16,
                                      child: IgnorePointer(
                                        child: Image.asset(
                                          'assets/christmas/profile_santa_hat.png',
                                          width: isLandscape ? 38 : 42,
                                          height: isLandscape ? 28 : 31,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _getGreeting(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: isLandscape ? 20 : 24,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                        const ConnectDevicesButton(),
                        ValueListenableBuilder<bool>(
                          valueListenable: SeasonalThemeService().christmasActiveNotifier,
                          builder: (_, xmasActive, __) {
                            if (!xmasActive) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: ChristmasGiftHeaderButton(
                                onTap: () => showChristmasGiftUnboxingModal(
                                  context,
                                  widget.audioHandler,
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                  // Music | Podcasts Switcher + small Update badge on right (re-surfaces every 5 min)
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 2, 16, isLandscape ? 6 : 10),
                    child: Row(
                      children: [
                        Container(
                          key: _musicSwitcherKey,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF141316),
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildTopModeChip('Music', Icons.music_note_rounded, !_isPodcastMode, () {
                                setState(() => _isPodcastMode = false);
                              }),
                              const SizedBox(width: 4),
                              _buildTopModeChip('Podcasts', Icons.podcasts_rounded, _isPodcastMode, () {
                                setState(() => _isPodcastMode = true);
                                if (_podcasts.isEmpty) _loadPodcasts();
                              }),
                            ],
                          ),
                        ),
                        const Spacer(),
                        ValueListenableBuilder<AppUpdateInfo?>(
                          valueListenable: UpdateService().availableUpdateNotifier,
                          builder: (_, upd, __) {
                            if (upd == null || !_updateBadgeVisible) {
                              return const SizedBox.shrink();
                            }
                            return AnimatedScale(
                              duration: const Duration(milliseconds: 280),
                              scale: _updateBadgePulse ? 1.04 : 1.0,
                              child: GestureDetector(
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(builder: (_) => const UpdatesScreen()),
                                  );
                                },
                                child: Container(
                                  height: 32,
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  decoration: BoxDecoration(
                                    color: AppTheme.accent.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: AppTheme.accent.withValues(alpha: 0.55),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.system_update_rounded,
                                        size: 14,
                                        color: AppTheme.accent,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        'v${upd.version}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => setState(() => _updateBadgeVisible = false),
                                        child: Icon(
                                          Icons.close_rounded,
                                          size: 13,
                                          color: Colors.white.withValues(alpha: 0.65),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),

                  SizedBox(height: isLandscape ? 6 : 10),

              if (_isPodcastMode) ...[
                // Podcast Mode: Video-first UI for Mobile & Car Mode with its own Search
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SmoothSearchBar(
                    controller: _podcastSearchController,
                    hintText: _selectedLanguage == 'all'
                        ? 'Search podcasts, interviews & talks...'
                        : 'Search ${_languages.firstWhere((l) => l['key'] == _selectedLanguage)['name']} podcasts & interviews...',
                    onSubmitted: (q) => _loadPodcasts(q),
                    onClear: () => _loadPodcasts(),
                  ),
                ),
                const SizedBox(height: 16),
                _buildSectionHeader(
                  _selectedLanguage == 'all'
                      ? 'Video Podcasts & Interviews'
                      : '${_languages.firstWhere((l) => l['key'] == _selectedLanguage)['name']} Podcasts',
                  'Tap any episode to watch in video mode',
                ),
                if (_isLoadingPodcasts)
                  const Padding(
                    padding: EdgeInsets.all(36),
                    child: Center(child: CircularProgressIndicator(color: AppTheme.accent)),
                  )
                else if (_podcasts.isEmpty)
                  _buildEmptyState()
                else if (isLandscape)
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: 14,
                      childAspectRatio: 1.35,
                    ),
                    itemCount: _podcasts.length,
                    itemBuilder: (context, index) => _buildPodcastCard(_podcasts[index]),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _podcasts.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 16),
                    itemBuilder: (context, index) => _buildPodcastCard(_podcasts[index]),
                  ),
              ] else ...[
              // Interactive In-App Home Widgets (Spotlight, Quick Stats, Utility Pills)
              HomeInAppWidgets(
                audioHandler: widget.audioHandler,
                trendingTracks: _trendingTracks,
                recentTracks: _recentTracks,
                isLandscape: isLandscape,
              ),

              // Quick Picks 2-Column Spotify-style Grid
              if (_trendingTracks.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 3.1,
                    ),
                    itemCount: _trendingTracks.length >= 6 ? 6 : _trendingTracks.length,
                    itemBuilder: (context, index) {
                      final track = _trendingTracks[index];
                      return GestureDetector(
                        onTap: () => widget.audioHandler.playTrack(track, _trendingTracks),
                        onLongPress: () => showAddToPlaylistSheet(context, track),
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceLight,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: const BorderRadius.horizontal(left: Radius.circular(8)),
                                child: CachedNetworkImage(
                                  imageUrl: track.thumbnailUrl,
                                  width: 52,
                                  height: 52,
                                  fit: BoxFit.cover,
                                  errorWidget: (_, __, ___) => Container(
                                    width: 52,
                                    height: 52,
                                    color: AppTheme.surface,
                                    child: const Icon(Icons.music_note, size: 18, color: AppTheme.accent),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Text(
                                    track.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 18),
              ],

              // Jump Back In (Recently Played)
              if (_recentTracks.isNotEmpty) ...[
                _buildSectionHeader('Jump Back In', 'Recently played tracks'),
                SizedBox(
                  height: 205,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _recentTracks.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (context, index) => _buildTrackCard(_recentTracks[index], _recentTracks),
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // Section 1: Made For You Carousel
              _buildSectionHeader('Made For You', 'Popular hits tailored to your taste'),
              if (_isLoading && _trendingTracks.isEmpty)
                _buildSkeletonHorizontalList()
              else if (_trendingTracks.isEmpty)
                _buildEmptyState()
              else
                SizedBox(
                  height: 205,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _trendingTracks.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (context, index) {
                      final track = _trendingTracks[index];
                      return _buildTrackCard(track, _trendingTracks);
                    },
                  ),
                ),

              // Section 2: Based on Your Searches (algorithmic, language-scoped)
              if (_searchBasedTracks.isNotEmpty) ...[
                const SizedBox(height: 20),
                _buildSectionHeader('Based on Your Searches', 'Inspired by what you searched & played'),
                SizedBox(
                  height: 205,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _searchBasedTracks.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (context, index) {
                      final track = _searchBasedTracks[index];
                      return _buildTrackCard(track, _searchBasedTracks);
                    },
                  ),
                ),
              ],

              const SizedBox(height: 24),

              // Section 3: Regional Hits (e.g. Malayalam, Hindi, Tamil)
              _buildSectionHeader(
                _selectedLanguage == 'all'
                    ? 'Trending Worldwide'
                    : '${_languages.firstWhere((l) => l['key'] == _selectedLanguage)['name']} Hot Hits',
                'Top streamed tracks right now',
              ),
              if (_isLoading && _regionalTracks.isEmpty)
                _buildSkeletonVerticalList()
              else if (_regionalTracks.isEmpty)
                _buildEmptyState()
              else
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _regionalTracks.length,
                  itemBuilder: (context, index) {
                    final track = _regionalTracks[index];
                    return _buildTrackListItem(track, _regionalTracks);
                  },
                ),

              // Infinite-scroll "More For You" algorithmic recommendations
              if (_moreTracks.isNotEmpty) ...[
                const SizedBox(height: 20),
                _buildSectionHeader(
                  'More For You',
                  'Keep scrolling for fresh recommendations',
                ),
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _moreTracks.length,
                  itemBuilder: (context, index) {
                    final track = _moreTracks[index];
                    return _buildTrackListItem(track, _moreTracks);
                  },
                ),
              ],
              if (_isLoadingMore)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2.2, color: AppTheme.accent),
                    ),
                  ),
                ),
              ],
            ],
          );
            },
          ),
        ),
      ),
          ValueListenableBuilder<bool>(
            valueListenable: SeasonalThemeService().christmasActiveNotifier,
            builder: (_, xmasActive, __) => Positioned.fill(
              child: SantaSleighStageOverlay(
                switcherKey: _musicSwitcherKey,
                active: xmasActive,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopModeChip(String label, IconData icon, bool isActive, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isActive ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: isActive ? const Color(0xFF141316) : AppTheme.textSecondary),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: isActive ? const Color(0xFF141316) : AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPodcastCard(MusicTrack podcast) {
    return GestureDetector(
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PodcastPlayerSheet(
              podcast: podcast,
              audioHandler: widget.audioHandler,
            ),
          ),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CachedNetworkImage(
                    imageUrl: podcast.thumbnailUrl,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => Container(
                      color: AppTheme.surfaceLight,
                      child: const Icon(Icons.podcasts_rounded, color: AppTheme.accent, size: 42),
                    ),
                  ),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.62),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 28),
                    ),
                  ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.78),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        podcast.duration,
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    podcast.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    podcast.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
          const SizedBox(height: 2),
          Text(subtitle, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
        ],
      ),
    );
  }

  Widget _buildTrackCard(MusicTrack track, List<MusicTrack> queue) {
    return GestureDetector(
      onTap: () => widget.audioHandler.playTrack(track, queue),
      onLongPress: () => showAddToPlaylistSheet(context, track),
      child: Container(
        width: 140,
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.border),
        ),
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(
                children: [
                  CachedNetworkImage(
                    imageUrl: track.thumbnailUrl,
                    width: 120,
                    height: 120,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => Container(
                      width: 120,
                      height: 120,
                      color: AppTheme.surfaceLight,
                      child: const Icon(Icons.music_note, color: AppTheme.accent),
                    ),
                  ),
                  Positioned(
                    bottom: 6,
                    left: 6,
                    child: GestureDetector(
                      onTap: () => showAddToPlaylistSheet(context, track),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.65),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.add_rounded, size: 16, color: Colors.white),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: AppTheme.accent,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.play_arrow_rounded, size: 16, color: Colors.white),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
            ),
            const SizedBox(height: 2),
            Text(
              track.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrackListItem(MusicTrack track, List<MusicTrack> queue) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: AppTheme.surface.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.border),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: CachedNetworkImage(
            imageUrl: track.thumbnailUrl,
            width: 50,
            height: 50,
            fit: BoxFit.cover,
            errorWidget: (_, __, ___) => Container(
              width: 50,
              height: 50,
              color: AppTheme.surfaceLight,
              child: const Icon(Icons.music_note, color: AppTheme.accent),
            ),
          ),
        ),
        title: Text(
          track.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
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
              icon: const Icon(Icons.playlist_add_rounded, size: 20, color: AppTheme.textMuted),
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
            Text(track.duration, style: const TextStyle(fontSize: 12, color: AppTheme.textMuted)),
          ],
        ),
        onTap: () => widget.audioHandler.playTrack(track, queue),
        onLongPress: () => showAddToPlaylistSheet(context, track),
      ),
    );
  }

  Widget _buildSkeletonHorizontalList() {
    return SizedBox(
      height: 205,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: 4,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (_, __) => Container(
          width: 140,
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceLight,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(height: 10),
              Container(width: 80, height: 12, color: AppTheme.surfaceLight),
              const SizedBox(height: 6),
              Container(width: 50, height: 10, color: AppTheme.surfaceLight),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSkeletonVerticalList() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: List.generate(
          4,
          (_) => Container(
            margin: const EdgeInsets.only(bottom: 8),
            height: 64,
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: ElevatedButton.icon(
          onPressed: _loadFeeds,
          icon: const Icon(Icons.refresh_rounded, color: Colors.white),
          label: const Text('Refresh Music Feed', style: TextStyle(color: Colors.white)),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.accent,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
        ),
      ),
    );
  }
}
