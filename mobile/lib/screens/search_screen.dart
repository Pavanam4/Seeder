import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../theme/app_theme.dart';
import '../models/track.dart';
import '../services/music_service.dart';
import '../services/audio_player_handler.dart';
import '../services/christmas_gift_service.dart';
import '../services/storage_service.dart';
import '../widgets/add_to_playlist_sheet.dart';
import '../widgets/christmas_bottom_artwork.dart';
import '../widgets/mic_song_finder_sheet.dart';
import '../widgets/smooth_search_bar.dart';
import '../widgets/wave_pull_refresh.dart';

class SearchScreen extends StatefulWidget {
  final AudioPlayerHandler audioHandler;

  const SearchScreen({super.key, required this.audioHandler});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final MusicService _musicService = MusicService();
  final StorageService _storageService = StorageService();

  List<MusicTrack> _results = [];
  List<MusicTrack> _recommendations = [];
  List<MusicTrack> _searchBasedTracks = [];
  List<String> _recentSearches = [];
  List<String> _suggestions = [];

  bool _isLoading = false;
  bool _isLoadingRecommendations = true;
  bool _hasSearched = false;
  String _selectedMood = '';
  String _selectedLanguage = 'all';
  Timer? _debounce;

  static const List<Map<String, dynamic>> _moods = [
    {'key': 'chill', 'label': 'Chill', 'color': Color(0xFF818CF8), 'icon': Icons.nights_stay_rounded},
    {'key': 'happy', 'label': 'Happy', 'color': Color(0xFFFBBF24), 'icon': Icons.wb_sunny_rounded},
    {'key': 'romantic', 'label': 'Romantic', 'color': Color(0xFFFB7185), 'icon': Icons.favorite_rounded},
    {'key': 'sad', 'label': 'Sad', 'color': Color(0xFF38BDF8), 'icon': Icons.water_drop_rounded},
    {'key': 'party', 'label': 'Party', 'color': Color(0xFFF59E0B), 'icon': Icons.celebration_rounded},
    {'key': 'workout', 'label': 'Workout', 'color': Color(0xFFF87171), 'icon': Icons.bolt_rounded},
    {'key': 'focus', 'label': 'Focus', 'color': Color(0xFF34D399), 'icon': Icons.headphones_rounded},
  ];

  static const List<Map<String, String>> _languages = [
    {'key': 'all', 'label': 'Trending All'},
    {'key': 'malayalam', 'label': 'Malayalam'},
    {'key': 'hindi', 'label': 'Hindi'},
    {'key': 'tamil', 'label': 'Tamil'},
    {'key': 'english', 'label': 'English'},
    {'key': 'punjabi', 'label': 'Punjabi'},
  ];

  @override
  void initState() {
    super.initState();
    _loadRecommendations();
  }

  Future<void> _loadRecommendations() async {
    setState(() => _isLoadingRecommendations = true);
    try {
      final recentSearches = await _storageService.getRecentSearches();
      final recentTracks = await _storageService.getRecentTracks();

      final results = await Future.wait([
        _selectedMood.isNotEmpty
            ? _musicService.getMoodFeed(_selectedMood)
            : _musicService.getRegionalFeed(_selectedLanguage),
        _musicService.getSearchBasedRecommendations(recentSearches, recentTracks),
      ]);

      if (mounted) {
        setState(() {
          _recentSearches = recentSearches;
          _recommendations = results[0];
          _searchBasedTracks = results[1];
          _isLoadingRecommendations = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingRecommendations = false);
      }
    }
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final q = value.trim();

    if (q.isEmpty) {
      setState(() {
        _suggestions = [];
        _results = [];
        _hasSearched = false;
      });
      return;
    }

    setState(() {
      _hasSearched = false;
    });

    _debounce = Timer(const Duration(milliseconds: 280), () async {
      final items = await _musicService.getSearchSuggestions(q);
      if (mounted && _controller.text.trim() == q && !_hasSearched) {
        setState(() {
          _suggestions = items;
        });
      }
    });
  }

  Future<void> _performSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;

    _debounce?.cancel();
    FocusScope.of(context).unfocus();

    if (_controller.text != q) {
      _controller.text = q;
      _controller.selection = TextSelection.fromPosition(TextPosition(offset: q.length));
    }

    setState(() {
      _isLoading = true;
      _hasSearched = true;
      _suggestions = [];
    });

    try {
      await _storageService.saveRecentSearch(q);
      final tracks = await _musicService.search(q, limit: 25);
      final updatedSearches = await _storageService.getRecentSearches();

      if (mounted) {
        setState(() {
          _results = tracks;
          _recentSearches = updatedSearches;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _clearSearch() {
    _debounce?.cancel();
    _controller.clear();
    setState(() {
      _results = [];
      _suggestions = [];
      _hasSearched = false;
      _isLoading = false;
    });
    _loadRecommendations();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;
    final hPad = isLandscape ? 12.0 : 16.0;

    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!isLandscape) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Search',
                      style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                    ),
                    const SizedBox(height: 14),
                  ] else
                    const SizedBox(height: 4),

                  // Search Bar Input (pinned near top in Car Mode so keyboard never overlaps)
                  ValueListenableBuilder<bool>(
                    valueListenable: ChristmasGiftService().earlyAccessMicUnlockedNotifier,
                    builder: (_, micUnlocked, __) => SmoothSearchBar(
                      controller: _controller,
                      hintText: micUnlocked
                          ? 'Search or sing via Mic...'
                          : 'What do you want to play?',
                      dense: isLandscape,
                      onChanged: _onQueryChanged,
                      onSubmitted: _performSearch,
                      onClear: _clearSearch,
                      trailingAction: micUnlocked
                          ? Tooltip(
                              message: 'Early Access: Find song by singing or speaking',
                              child: IconButton(
                                icon: Icon(
                                  Icons.mic_rounded,
                                  color: AppTheme.liveAccent(context),
                                  size: 20,
                                ),
                                onPressed: () => showMicSongFinderSheet(
                                  context,
                                  widget.audioHandler,
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),

                  SizedBox(height: isLandscape ? 8 : 14),
                ],
              ),
            ),

            // Content: Loading / Live Suggestions / Results / Recommendations
            Expanded(
              child: _buildBody(hPad),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(double hPad) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: AppTheme.accent));
    }

    // Live autocomplete suggestions while typing
    if (!_hasSearched && _controller.text.trim().isNotEmpty && _suggestions.isNotEmpty) {
      return ListView.separated(
        padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 24),
        itemCount: _suggestions.length,
        separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1),
        itemBuilder: (context, index) {
          final suggestion = _suggestions[index];
          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            leading: const Icon(Icons.search_rounded, color: AppTheme.textMuted, size: 20),
            title: Text(
              suggestion,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppTheme.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
            ),
            trailing: IconButton(
              icon: const Icon(Icons.north_west_rounded, color: AppTheme.textMuted, size: 18),
              onPressed: () {
                _controller.text = suggestion;
                _controller.selection = TextSelection.fromPosition(TextPosition(offset: suggestion.length));
                _onQueryChanged(suggestion);
              },
            ),
            onTap: () => _performSearch(suggestion),
          );
        },
      );
    }

    // Search results after submitting
    if (_hasSearched) {
      if (_results.isEmpty) {
        return Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.search_off_rounded, size: 52, color: Colors.white24),
              const SizedBox(height: 12),
              Text(
                'No results for "${_controller.text.trim()}"',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
              ),
              const SizedBox(height: 6),
              const Text(
                'Try another artist, song, or genre.',
                style: TextStyle(fontSize: 13, color: AppTheme.textMuted),
              ),
              const SizedBox(height: 16),
              TextButton(
                onPressed: _clearSearch,
                child: const Text('Back to Recommendations', style: TextStyle(color: AppTheme.accent)),
              ),
            ],
          ),
        );
      }

      return _buildTrackList(_results, hPad);
    }

    // Default state: Recent Searches + Search-Based + Moods + Languages + Trending
    return WavePullRefresh(
      onRefresh: _loadRecommendations,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
          if (_recentSearches.isNotEmpty) ...[
            const Text(
              'RECENT SEARCHES',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: Colors.white38,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _recentSearches.take(6).map((q) {
                return GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    _performSearch(q);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF16161A),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.history_rounded, size: 14, color: Colors.white38),
                        const SizedBox(width: 6),
                        Text(
                          q,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),
          ],

          // Moods Section (minimalist pill cards with subtle tinted icon badges)
          const Text(
            'MOODS',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: Colors.white38,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 42,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _moods.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final mood = _moods[index];
                final key = mood['key'] as String;
                final color = mood['color'] as Color;
                final icon = mood['icon'] as IconData;
                final isSelected = _selectedMood == key;
                return GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _selectedMood = isSelected ? '' : key;
                    });
                    _loadRecommendations();
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.fromLTRB(7, 6, 13, 6),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? color.withValues(alpha: 0.16)
                          : const Color(0xFF151519),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: isSelected
                            ? color.withValues(alpha: 0.65)
                            : Colors.white.withValues(alpha: 0.07),
                        width: isSelected ? 1.1 : 0.8,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: isSelected ? 0.28 : 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(icon, size: 15, color: color),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          mood['label'] as String,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                            color: isSelected ? Colors.white : Colors.white70,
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

          // Languages & Trending Selector
          const Text(
            'LANGUAGES & TRENDING',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: Colors.white38,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _languages.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final lang = _languages[index];
                final key = lang['key']!;
                final isSelected = _selectedMood.isEmpty && _selectedLanguage == key;
                return GestureDetector(
                  onTap: () {
                    if (!isSelected) {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _selectedMood = '';
                        _selectedLanguage = key;
                      });
                      _loadRecommendations();
                    }
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    decoration: BoxDecoration(
                      color: isSelected ? Colors.white : const Color(0xFF151519),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: isSelected
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.07),
                      ),
                    ),
                    child: Text(
                      lang['label']!,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                        color: isSelected ? Colors.black : Colors.white60,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          if (_searchBasedTracks.isNotEmpty) ...[
            const SizedBox(height: 22),
            const Text(
              'Based on Your Searches',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 175,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _searchBasedTracks.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (context, index) {
                  final track = _searchBasedTracks[index];
                  return GestureDetector(
                    onTap: () => widget.audioHandler.playTrack(track, _searchBasedTracks),
                    onLongPress: () => showAddToPlaylistSheet(context, track),
                    child: SizedBox(
                      width: 124,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: CachedNetworkImage(
                              imageUrl: track.thumbnailUrl,
                              width: 124,
                              height: 124,
                              fit: BoxFit.cover,
                              errorWidget: (_, __, ___) => Container(width: 124, height: 124, color: AppTheme.surface),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                          ),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, color: Colors.white54),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],

          const SizedBox(height: 22),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _selectedMood.isNotEmpty
                    ? '${_moods.firstWhere((m) => m['key'] == _selectedMood)['label']} Mix'
                    : '${_languages.firstWhere((l) => l['key'] == _selectedLanguage)['label']}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: AppTheme.textPrimary,
                ),
              ),
              if (_recommendations.isNotEmpty && !_isLoadingRecommendations)
                GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    widget.audioHandler.playTrack(_recommendations[0], _recommendations);
                  },
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.play_arrow_rounded, size: 17, color: Color(0xFFFBBF24)),
                      SizedBox(width: 2),
                      Text(
                        'Play all',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFFBBF24),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_isLoadingRecommendations)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Center(child: CircularProgressIndicator(color: AppTheme.accent)),
            )
          else if (_recommendations.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'Pull down to load recommendations',
                  style: TextStyle(fontSize: 13, color: Colors.white54),
                ),
              ),
            )
          else
            ..._recommendations.asMap().entries.map(
                  (entry) => _buildTrackTile(
                    entry.value,
                    _recommendations,
                    rank: entry.key + 1,
                  ),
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
    );
  }

  Widget _buildTrackList(List<MusicTrack> tracks, double hPad) {
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: hPad),
          sliver: SliverList.separated(
            itemCount: tracks.length,
            separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1),
            itemBuilder: (context, index) => _buildTrackTile(tracks[index], tracks),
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
    );
  }

  Widget _buildTrackTile(MusicTrack track, List<MusicTrack> queue, {int? rank}) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => widget.audioHandler.playTrack(track, queue),
      onLongPress: () => showAddToPlaylistSheet(context, track),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            if (rank != null) ...[
              SizedBox(
                width: 24,
                child: Text(
                  '$rank',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: rank <= 3 ? const Color(0xFFFBBF24) : Colors.white38,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: CachedNetworkImage(
                imageUrl: track.thumbnailUrl,
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorWidget: (_, __, ___) =>
                    Container(width: 48, height: 48, color: const Color(0xFF1A1A1F)),
              ),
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
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.playlist_add_rounded, size: 19, color: Colors.white38),
              onPressed: () => showAddToPlaylistSheet(context, track),
            ),
            ValueListenableBuilder<List<MusicTrack>>(
              valueListenable: _storageService.likedTracksNotifier,
              builder: (context, likedTracks, _) {
                final isLiked = likedTracks.any((t) => t.id == track.id);
                return IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    size: 18,
                    color: isLiked ? const Color(0xFFEF4444) : Colors.white38,
                  ),
                  onPressed: () => _storageService.toggleLike(track),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
