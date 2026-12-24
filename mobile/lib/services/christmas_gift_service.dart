import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import '../theme/app_theme.dart';
import 'cloud_sync_service.dart';
import 'music_service.dart';
import 'seasonal_theme_service.dart';
import 'storage_service.dart';

enum ChristmasGiftType {
  customTheme,
  earlyAccessMicFinder,
  listeningBasedPlaylist,
}

class ChristmasGiftReward {
  final ChristmasGiftType type;
  final String title;
  final String subtitle;
  final SeederThemePreset? themePreset;
  final Playlist? playlist;
  final String? playlistId;
  final String? playlistCoverUrl;
  final int? playlistTrackCount;

  const ChristmasGiftReward({
    required this.type,
    required this.title,
    required this.subtitle,
    this.themePreset,
    this.playlist,
    this.playlistId,
    this.playlistCoverUrl,
    this.playlistTrackCount,
  });
}

class ChristmasGiftService {
  static final ChristmasGiftService _instance = ChristmasGiftService._internal();
  factory ChristmasGiftService() => _instance;
  ChristmasGiftService._internal();

  static const String _claimPrefix = 'seeder_xmas_gift_claim_v2_';
  static const String _activeThemePrefix = 'seeder_active_theme_preset_v2_';

  final ValueNotifier<bool> customThemeUnlockedNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> earlyAccessMicUnlockedNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isUnboxedNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> hasPendingBadgeNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<ChristmasGiftReward?> claimedRewardNotifier =
      ValueNotifier<ChristmasGiftReward?>(null);

  bool _initialized = false;
  String? _loadedScope;
  final Random _rng = Random();

  String get _scopeSuffix {
    final uid = CloudSyncService().userNotifier.value?.id;
    if (uid == null || uid.trim().isEmpty) return 'guest';
    return uid.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_@.-]'), '_');
  }

  String get _claimKey => '$_claimPrefix$_scopeSuffix';
  String get _activeThemeKey => '$_activeThemePrefix$_scopeSuffix';

  Future<void> init() async {
    if (_initialized && _loadedScope == _scopeSuffix) return;
    _initialized = true;
    await reloadForActiveUser();
  }

  Future<void> reloadForActiveUser() async {
    _loadedScope = _scopeSuffix;
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawClaim = prefs.getString(_claimKey);
      if (rawClaim == null || rawClaim.isEmpty) {
        _resetStateLocked();
        return;
      }
      final map = jsonDecode(rawClaim) as Map<String, dynamic>;
      await _hydrateFromMap(map, prefs: prefs);
    } catch (_) {
      _resetStateLocked();
    }
  }

  void _resetStateLocked() {
    customThemeUnlockedNotifier.value = false;
    earlyAccessMicUnlockedNotifier.value = false;
    isUnboxedNotifier.value = false;
    hasPendingBadgeNotifier.value = true;
    claimedRewardNotifier.value = null;
    AppTheme.activePresetNotifier.value = SeederThemePreset.solarGold;
  }

  Future<void> applyCloudClaim(Map<String, dynamic>? cloudClaim) async {
    if (cloudClaim == null || cloudClaim.isEmpty) return;
    final typeName = cloudClaim['type']?.toString();
    final matchedType = ChristmasGiftType.values.where((t) => t.name == typeName).firstOrNull;
    if (matchedType == null) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_claimKey, jsonEncode(cloudClaim));
      await _hydrateFromMap(cloudClaim, prefs: prefs);
    } catch (_) {}
  }

  Future<void> _hydrateFromMap(
    Map<String, dynamic> map, {
    SharedPreferences? prefs,
  }) async {
    final typeName = map['type']?.toString();
    final type = ChristmasGiftType.values.where((t) => t.name == typeName).firstOrNull;
    if (type == null) {
      _resetStateLocked();
      return;
    }

    isUnboxedNotifier.value = true;
    hasPendingBadgeNotifier.value = false;
    customThemeUnlockedNotifier.value = type == ChristmasGiftType.customTheme;
    earlyAccessMicUnlockedNotifier.value = type == ChristmasGiftType.earlyAccessMicFinder;

    final p = prefs ?? await SharedPreferences.getInstance();
    if (type == ChristmasGiftType.customTheme) {
      final presetName =
          p.getString(_activeThemeKey) ?? map['themePreset']?.toString();
      final preset = SeederThemePreset.values
              .where((e) => e.name == presetName)
              .firstOrNull ??
          SeederThemePreset.festiveRuby;
      AppTheme.activePresetNotifier.value =
          SeasonalThemeService().christmasActiveNotifier.value
              ? preset
              : SeederThemePreset.solarGold;
      final info = AppTheme.presetColors(preset);
      claimedRewardNotifier.value = ChristmasGiftReward(
        type: ChristmasGiftType.customTheme,
        title: '${info.name} Theme',
        subtitle: 'Custom accent palette unlocked for your account',
        themePreset: preset,
      );
    } else if (type == ChristmasGiftType.earlyAccessMicFinder) {
      AppTheme.activePresetNotifier.value = SeederThemePreset.solarGold;
      claimedRewardNotifier.value = const ChristmasGiftReward(
        type: ChristmasGiftType.earlyAccessMicFinder,
        title: 'Mic & Sing Search',
        subtitle: 'Early access in Search to find songs by singing or speaking',
      );
    } else {
      AppTheme.activePresetNotifier.value = SeederThemePreset.solarGold;
      final plId = map['playlistId']?.toString();
      final plName = (map['playlistName']?.toString() ?? '').trim();
      final plCover = map['playlistCoverUrl']?.toString();
      final plCount = (map['playlistTrackCount'] as num?)?.toInt();

      Playlist? matchedPlaylist;
      if (plId != null && plId.isNotEmpty) {
        final existing = await StorageService().getPlaylists();
        matchedPlaylist = existing.where((e) => e.id == plId).firstOrNull;
      }

      claimedRewardNotifier.value = ChristmasGiftReward(
        type: ChristmasGiftType.listeningBasedPlaylist,
        title: matchedPlaylist?.name ??
            (plName.isNotEmpty ? plName : 'Your Christmas Mix'),
        subtitle: matchedPlaylist != null
            ? '${matchedPlaylist.tracks.length} songs from your listening taste'
            : 'Saved to Your Library',
        playlist: matchedPlaylist,
        playlistId: plId,
        playlistCoverUrl: matchedPlaylist?.coverUrl ?? plCover,
        playlistTrackCount: matchedPlaylist?.tracks.length ?? plCount,
      );
    }
  }

  Future<void> applyCustomTheme(SeederThemePreset preset) async {
    if (!customThemeUnlockedNotifier.value) return;
    AppTheme.activePresetNotifier.value = preset;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_activeThemeKey, preset.name);

      final rawClaim = prefs.getString(_claimKey);
      if (rawClaim != null && rawClaim.isNotEmpty) {
        final map = jsonDecode(rawClaim) as Map<String, dynamic>;
        map['themePreset'] = preset.name;
        await prefs.setString(_claimKey, jsonEncode(map));
        CloudSyncService().pushToCloud(christmasGift: map);
      }

      final info = AppTheme.presetColors(preset);
      claimedRewardNotifier.value = ChristmasGiftReward(
        type: ChristmasGiftType.customTheme,
        title: '${info.name} Theme',
        subtitle: 'Custom accent palette unlocked for your account',
        themePreset: preset,
      );
    } catch (_) {}
  }

  /// Opens the single random Christmas gift for the active account.
  /// Once opened for an account, subsequent calls return that exact claimed gift.
  Future<ChristmasGiftReward> openAccountGift() async {
    await init();
    final existing = claimedRewardNotifier.value;
    if (isUnboxedNotifier.value && existing != null) {
      if (existing.type == ChristmasGiftType.listeningBasedPlaylist &&
          existing.playlistId != null) {
        final playlists = await StorageService().getPlaylists();
        final fresh = playlists.where((p) => p.id == existing.playlistId).firstOrNull;
        if (fresh != null) {
          final refreshed = ChristmasGiftReward(
            type: existing.type,
            title: fresh.name,
            subtitle: '${fresh.tracks.length} songs from your listening taste',
            playlist: fresh,
            playlistId: fresh.id,
            playlistCoverUrl: fresh.coverUrl,
            playlistTrackCount: fresh.tracks.length,
          );
          claimedRewardNotifier.value = refreshed;
          return refreshed;
        }
      }
      return existing;
    }

    final chosen = ChristmasGiftType.values[_rng.nextInt(ChristmasGiftType.values.length)];
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final prefs = await SharedPreferences.getInstance();
    late final Map<String, dynamic> claimMap;

    switch (chosen) {
      case ChristmasGiftType.customTheme:
        const themes = [
          SeederThemePreset.festiveRuby,
          SeederThemePreset.winterFrost,
          SeederThemePreset.emeraldPine,
        ];
        final pickedPreset = themes[_rng.nextInt(themes.length)];
        await prefs.setString(_activeThemeKey, pickedPreset.name);
        claimMap = {
          'type': ChristmasGiftType.customTheme.name,
          'themePreset': pickedPreset.name,
          'claimedAtMs': nowMs,
        };
        break;

      case ChristmasGiftType.earlyAccessMicFinder:
        claimMap = {
          'type': ChristmasGiftType.earlyAccessMicFinder.name,
          'claimedAtMs': nowMs,
        };
        break;

      case ChristmasGiftType.listeningBasedPlaylist:
        final playlist = await _buildListeningGiftPlaylist();
        claimMap = {
          'type': ChristmasGiftType.listeningBasedPlaylist.name,
          'playlistId': playlist.id,
          'playlistName': playlist.name,
          if (playlist.coverUrl != null) 'playlistCoverUrl': playlist.coverUrl,
          'playlistTrackCount': playlist.tracks.length,
          'claimedAtMs': nowMs,
        };
        break;
    }

    await prefs.setString(_claimKey, jsonEncode(claimMap));
    await _hydrateFromMap(claimMap, prefs: prefs);
    CloudSyncService().pushToCloud(christmasGift: claimMap);
    return claimedRewardNotifier.value!;
  }

  Future<Playlist> _buildListeningGiftPlaylist() async {
    final storage = StorageService();
    final music = MusicService();
    final cloud = CloudSyncService();

    final recent = await storage.getRecentTracks();
    final liked = await storage.getLikedTracks();
    final searches = await storage.getRecentSearches();
    final lang = cloud.musicLanguageNotifier.value;
    final userName = (cloud.userNotifier.value?.displayName ?? '').trim().split(' ').first;

    final tracks = <MusicTrack>[];
    final seenIds = <String>{};

    void addAllUnique(List<MusicTrack> list) {
      for (final t in list) {
        if (seenIds.add(t.id)) {
          tracks.add(t);
        }
        if (tracks.length >= 12) break;
      }
    }

    final seedTrack = liked.isNotEmpty ? liked.first : (recent.isNotEmpty ? recent.first : null);
    if (seedTrack != null) {
      try {
        addAllUnique(await music.getRelatedTracks(seedTrack, limit: 8));
      } catch (_) {}
    }

    if (tracks.length < 10) {
      try {
        addAllUnique(
          await music.getSearchBasedRecommendations(
            searches,
            recent,
            likedTracks: liked,
            languageKey: lang,
          ),
        );
      } catch (_) {}
    }

    if (tracks.length < 8) {
      try {
        addAllUnique(await music.getMadeForYouFeed(languageKey: lang));
      } catch (_) {}
    }

    final playlistNames = [
      userName.isNotEmpty ? "$userName's Christmas Mix" : 'Christmas Gift Mix',
      userName.isNotEmpty ? "Winter Picks for $userName" : 'Winter Picks',
      'Holiday Radio • $lang',
    ];
    final chosenName = playlistNames[_rng.nextInt(playlistNames.length)];

    final playlist = Playlist(
      id: 'xmas_gift_${DateTime.now().millisecondsSinceEpoch}',
      name: chosenName,
      description: 'Christmas gift curated from your listening history',
      coverUrl: tracks.isNotEmpty ? tracks.first.thumbnailUrl : null,
      createdAt: DateTime.now().toIso8601String(),
      tracks: tracks.take(12).toList(),
    );

    await storage.addImportedPlaylist(playlist);
    return playlist;
  }
}
