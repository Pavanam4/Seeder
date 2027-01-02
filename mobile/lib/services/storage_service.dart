import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/track.dart';
import '../models/playlist.dart';
import 'cloud_sync_service.dart';
import 'smart_notification_service.dart';

class StorageService {
  static const String _likedTracksKey = 'seeder_liked_tracks';
  static const String _playlistsKey = 'seeder_playlists';
  static const String _deletedPlaylistIdsKey = 'seeder_deleted_playlist_ids';
  static const String _knownCloudPlaylistIdsKey = 'seeder_known_cloud_playlist_ids';
  static const String _recentTracksKey = 'seeder_recent_tracks';
  static const String _recentSearchesKey = 'seeder_recent_searches';

  static final StorageService _instance = StorageService._internal();
  factory StorageService() => _instance;
  StorageService._internal();

  final ValueNotifier<List<MusicTrack>> likedTracksNotifier = ValueNotifier<List<MusicTrack>>([]);
  final ValueNotifier<List<Playlist>> playlistsNotifier = ValueNotifier<List<Playlist>>([]);

  String get _scopeSuffix {
    final uid = CloudSyncService().userNotifier.value?.id;
    if (uid == null || uid.isEmpty) return 'guest';
    return uid.replaceAll(RegExp(r'[^a-zA-Z0-9_@.-]'), '_');
  }

  String get _scopedLikedKey => '${_likedTracksKey}_$_scopeSuffix';
  String get _scopedPlaylistsKey => '${_playlistsKey}_$_scopeSuffix';
  String get _scopedDeletedPlaylistIdsKey => '${_deletedPlaylistIdsKey}_$_scopeSuffix';
  String get _scopedKnownCloudPlaylistIdsKey => '${_knownCloudPlaylistIdsKey}_$_scopeSuffix';
  String get _scopedRecentTracksKey => '${_recentTracksKey}_$_scopeSuffix';
  String get _scopedRecentSearchesKey => '${_recentSearchesKey}_$_scopeSuffix';

  Future<Set<String>> getPendingDeletedPlaylistIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_scopedDeletedPlaylistIdsKey);
      if (raw == null || raw.isEmpty) return <String>{};
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((e) => e.toString()).where((e) => e.isNotEmpty).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> _savePendingDeletedPlaylistIds(Set<String> ids) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (ids.isEmpty) {
        await prefs.remove(_scopedDeletedPlaylistIdsKey);
      } else {
        await prefs.setString(_scopedDeletedPlaylistIdsKey, jsonEncode(ids.toList()));
      }
    } catch (_) {}
  }

  Future<void> addPendingDeletedPlaylistIds(Iterable<String> ids) async {
    final next = await getPendingDeletedPlaylistIds();
    next.addAll(ids.where((id) => id.isNotEmpty));
    await _savePendingDeletedPlaylistIds(next);
  }

  Future<void> removePendingDeletedPlaylistIds(Iterable<String> ids) async {
    final removeSet = ids.toSet();
    if (removeSet.isEmpty) return;
    final next = await getPendingDeletedPlaylistIds();
    if (next.isEmpty) return;
    next.removeAll(removeSet);
    await _savePendingDeletedPlaylistIds(next);
  }

  Future<void> clearPendingDeletedPlaylistIds() async {
    await _savePendingDeletedPlaylistIds(<String>{});
  }

  Future<Set<String>> getKnownCloudPlaylistIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_scopedKnownCloudPlaylistIdsKey);
      if (raw == null || raw.isEmpty) return <String>{};
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((e) => e.toString()).where((e) => e.isNotEmpty).toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> saveKnownCloudPlaylistIds(Iterable<String> ids) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_scopedKnownCloudPlaylistIdsKey, jsonEncode(ids.toSet().toList()));
    } catch (_) {}
  }

  Future<void> reloadForActiveUser() async {
    likedTracksNotifier.value = const [];
    playlistsNotifier.value = const [];
    await Future.wait([
      getLikedTracks(),
      getPlaylists(),
    ]);
  }

  // Liked Tracks
  Future<List<MusicTrack>> getLikedTracks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = prefs.getString(_scopedLikedKey);
      if (data == null) {
        likedTracksNotifier.value = [];
        return [];
      }
      final list = jsonDecode(data) as List<dynamic>;
      final tracks = list.map((t) => MusicTrack.fromJson(t)).toList();
      likedTracksNotifier.value = List.unmodifiable(tracks);
      return tracks;
    } catch (_) {
      return likedTracksNotifier.value;
    }
  }

  Future<void> saveLikedTracksLocalOnly(List<MusicTrack> tracks) async {
    likedTracksNotifier.value = List.unmodifiable(tracks);
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonList = tracks.map((t) => t.toJson()).toList();
      await prefs.setString(_scopedLikedKey, jsonEncode(jsonList));
    } catch (_) {}
  }

  Future<void> saveLikedTracks(List<MusicTrack> tracks) async {
    await saveLikedTracksLocalOnly(tracks);
    CloudSyncService().pushToCloud(likedTracks: tracks);
    SmartNotificationService().scheduleSyncProfile();
  }

  Future<bool> isLiked(String trackId) async {
    if (likedTracksNotifier.value.any((t) => t.id == trackId)) return true;
    final list = await getLikedTracks();
    return list.any((t) => t.id == trackId);
  }

  Future<bool> toggleLike(MusicTrack track) async {
    final current = likedTracksNotifier.value.isNotEmpty
        ? likedTracksNotifier.value
        : await getLikedTracks();
    final list = List<MusicTrack>.from(current);
    final exists = list.any((t) => t.id == track.id);
    if (exists) {
      list.removeWhere((t) => t.id == track.id);
    } else {
      list.insert(0, track);
    }
    await saveLikedTracks(list);
    return !exists;
  }

  // Recent Searches (for Search-Based Recommendations)
  Future<void> saveRecentSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = List<String>.from(prefs.getStringList(_scopedRecentSearchesKey) ?? []);
      list.removeWhere((item) => item.toLowerCase() == q.toLowerCase());
      list.insert(0, q);
      if (list.length > 10) {
        list.removeRange(10, list.length);
      }
      await prefs.setStringList(_scopedRecentSearchesKey, list);
      SmartNotificationService().scheduleSyncProfile();
    } catch (_) {}
  }

  Future<void> saveRecentSearchesList(List<String> queries) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cleaned = <String>[];
      final seen = <String>{};
      for (final raw in queries) {
        final q = raw.trim();
        if (q.isNotEmpty && seen.add(q.toLowerCase())) {
          cleaned.add(q);
        }
        if (cleaned.length >= 20) break;
      }
      await prefs.setStringList(_scopedRecentSearchesKey, cleaned);
      SmartNotificationService().scheduleSyncProfile();
    } catch (_) {}
  }

  Future<List<String>> getRecentSearches() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return List<String>.from(prefs.getStringList(_scopedRecentSearchesKey) ?? []);
    } catch (_) {
      return [];
    }
  }

  Future<void> saveRecentTracksLocalOnly(List<MusicTrack> tracks) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_scopedRecentTracksKey, jsonEncode(tracks.map((t) => t.toJson()).toList()));
    } catch (_) {}
  }

  // Recent Played Tracks
  Future<void> addRecentTrack(MusicTrack track) async {
    try {
      final list = List<MusicTrack>.from(await getRecentTracks());
      list.removeWhere((t) => t.id == track.id);
      list.insert(0, track);
      if (list.length > 20) {
        list.removeRange(20, list.length);
      }
      await saveRecentTracksLocalOnly(list);
      CloudSyncService().pushToCloud(recentTracks: list);
      SmartNotificationService().scheduleSyncProfile();
    } catch (_) {}
  }

  Future<List<MusicTrack>> getRecentTracks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = prefs.getString(_scopedRecentTracksKey);
      if (data == null) return [];
      final list = jsonDecode(data) as List<dynamic>;
      return list.map((t) => MusicTrack.fromJson(t)).toList();
    } catch (_) {
      return [];
    }
  }

  // Playlists
  Future<List<Playlist>> getPlaylists() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = prefs.getString(_scopedPlaylistsKey);
      if (data == null) {
        playlistsNotifier.value = [];
        return [];
      }
      final list = jsonDecode(data) as List<dynamic>;
      final playlists = list.map((p) => Playlist.fromJson(p)).toList();
      playlistsNotifier.value = List.unmodifiable(playlists);
      return playlists;
    } catch (_) {
      return playlistsNotifier.value;
    }
  }

  Future<void> savePlaylistsLocalOnly(List<Playlist> playlists) async {
    playlistsNotifier.value = List.unmodifiable(playlists);
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonList = playlists.map((p) => p.toJson()).toList();
      await prefs.setString(_scopedPlaylistsKey, jsonEncode(jsonList));
    } catch (_) {}
  }

  Future<void> savePlaylists(List<Playlist> playlists) async {
    final previous = playlistsNotifier.value.isNotEmpty
        ? playlistsNotifier.value
        : await getPlaylists();
    final nextIds = playlists.map((p) => p.id).toSet();
    final removedIds = previous
        .map((p) => p.id)
        .where((id) => id.isNotEmpty && !nextIds.contains(id))
        .toList();

    final deletedSet = await getPendingDeletedPlaylistIds();
    deletedSet.removeAll(nextIds);
    deletedSet.addAll(removedIds);
    await _savePendingDeletedPlaylistIds(deletedSet);

    await savePlaylistsLocalOnly(playlists);

    final ok = await CloudSyncService().pushToCloud(playlists: playlists);
    debugPrint('[PlaylistSync] savePlaylists count=${playlists.length} removed=$removedIds pushOk=$ok');
    if (ok) {
      await clearPendingDeletedPlaylistIds();
      await saveKnownCloudPlaylistIds(nextIds);
    }
  }

  Future<void> createPlaylist(String name, [MusicTrack? initialTrack]) async {
    final current = playlistsNotifier.value.isNotEmpty
        ? playlistsNotifier.value
        : await getPlaylists();
    final list = List<Playlist>.from(current);
    final newPlaylist = Playlist(
      id: 'playlist_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      description: 'Custom created playlist',
      coverUrl: initialTrack?.thumbnailUrl,
      createdAt: DateTime.now().toIso8601String(),
      tracks: initialTrack != null ? [initialTrack] : [],
    );
    list.insert(0, newPlaylist);
    await savePlaylists(list);
  }

  Future<void> addImportedPlaylist(Playlist playlist) async {
    final current = playlistsNotifier.value.isNotEmpty
        ? playlistsNotifier.value
        : await getPlaylists();
    final list = List<Playlist>.from(current);
    list.insert(0, playlist);
    await savePlaylists(list);
  }

  Future<void> addTrackToPlaylist(String playlistId, MusicTrack track) async {
    final current = playlistsNotifier.value.isNotEmpty
        ? playlistsNotifier.value
        : await getPlaylists();
    final list = List<Playlist>.from(current);
    final idx = list.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return;
    final p = list[idx];
    if (p.tracks.any((t) => t.id == track.id)) return;
    list[idx] = Playlist(
      id: p.id,
      name: p.name,
      description: p.description,
      coverUrl: p.coverUrl ?? track.thumbnailUrl,
      createdAt: p.createdAt,
      tracks: [...p.tracks, track],
    );
    await savePlaylists(list);
  }

  Future<void> reorderPlaylistTracks(String playlistId, int oldIndex, int newIndex) async {
    final current = playlistsNotifier.value.isNotEmpty
        ? playlistsNotifier.value
        : await getPlaylists();
    final list = List<Playlist>.from(current);
    final idx = list.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return;
    final p = list[idx];
    final tracks = List<MusicTrack>.from(p.tracks);
    if (oldIndex < 0 || oldIndex >= tracks.length) return;
    if (newIndex < 0 || newIndex >= tracks.length || oldIndex == newIndex) return;
    final moved = tracks.removeAt(oldIndex);
    tracks.insert(newIndex, moved);
    list[idx] = Playlist(
      id: p.id,
      name: p.name,
      description: p.description,
      coverUrl: p.coverUrl,
      createdAt: p.createdAt,
      tracks: tracks,
    );
    await savePlaylists(list);
  }

  Future<void> reorderPlaylists(int oldIndex, int newIndex) async {
    final current = playlistsNotifier.value.isNotEmpty
        ? playlistsNotifier.value
        : await getPlaylists();
    final list = List<Playlist>.from(current);
    if (oldIndex < 0 || oldIndex >= list.length) return;
    if (newIndex < 0 || newIndex >= list.length || oldIndex == newIndex) return;
    final moved = list.removeAt(oldIndex);
    list.insert(newIndex, moved);
    await savePlaylists(list);
  }

  Future<void> movePlaylistToEdge(String playlistId, {required bool toTop}) async {
    final current = playlistsNotifier.value.isNotEmpty
        ? playlistsNotifier.value
        : await getPlaylists();
    final list = List<Playlist>.from(current);
    final idx = list.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return;
    final targetIdx = toTop ? 0 : list.length - 1;
    if (idx == targetIdx) return;
    final moved = list.removeAt(idx);
    list.insert(targetIdx, moved);
    await savePlaylists(list);
  }

  Future<void> removeTrackFromPlaylist(String playlistId, String trackId) async {
    final current = playlistsNotifier.value.isNotEmpty
        ? playlistsNotifier.value
        : await getPlaylists();
    final list = List<Playlist>.from(current);
    final idx = list.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return;
    final p = list[idx];
    final tracks = p.tracks.where((t) => t.id != trackId).toList();
    list[idx] = Playlist(
      id: p.id,
      name: p.name,
      description: p.description,
      coverUrl: p.coverUrl,
      createdAt: p.createdAt,
      tracks: tracks,
    );
    await savePlaylists(list);
  }

  Future<void> updatePlaylistDetails(
    String playlistId, {
    required String name,
    String? coverUrl,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) return;
    final current = playlistsNotifier.value.isNotEmpty
        ? playlistsNotifier.value
        : await getPlaylists();
    final list = List<Playlist>.from(current);
    final idx = list.indexWhere((p) => p.id == playlistId);
    if (idx == -1) return;
    final p = list[idx];
    list[idx] = Playlist(
      id: p.id,
      name: cleanName,
      description: p.description,
      coverUrl: (coverUrl != null && coverUrl.trim().isNotEmpty)
          ? coverUrl.trim()
          : (coverUrl == '' ? null : p.coverUrl),
      createdAt: p.createdAt,
      tracks: p.tracks,
    );
    await savePlaylists(list);
  }

  Future<void> deletePlaylist(String playlistId) async {
    await addPendingDeletedPlaylistIds([playlistId]);
    final current = playlistsNotifier.value.isNotEmpty
        ? playlistsNotifier.value
        : await getPlaylists();
    final list = List<Playlist>.from(current)..removeWhere((p) => p.id == playlistId);
    await savePlaylists(list);
  }

  // Cross-Device Continuous Playback & Cloud Sync
  static const String _playbackSessionKey = 'seeder_playback_session';
  static const String _userIdKey = 'seeder_auth_user_id';

  Future<String?> getUserId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_userIdKey);
  }

  Future<void> saveUserId(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userIdKey, userId);
  }

  Future<Map<String, dynamic>?> getPlaybackSession() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_playbackSessionKey);
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> savePlaybackSession(Map<String, dynamic> session) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_playbackSessionKey, jsonEncode(session));
  }

  // Instant Home Feed Disk Cache (avoids re-fetching & slow loading on every app restart)
  static const String _homeCacheKey = 'seeder_home_feed_cache_v1';

  Future<void> saveHomeFeedCache({
    required String language,
    required String mood,
    required List<MusicTrack> trending,
    required List<MusicTrack> regional,
    required List<MusicTrack> searchBased,
    required List<MusicTrack> moodTracks,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _homeCacheKey,
        jsonEncode({
          'language': language,
          'mood': mood,
          'cachedAt': DateTime.now().millisecondsSinceEpoch,
          'trending': trending.map((t) => t.toJson()).toList(),
          'regional': regional.map((t) => t.toJson()).toList(),
          'searchBased': searchBased.map((t) => t.toJson()).toList(),
          'moodTracks': moodTracks.map((t) => t.toJson()).toList(),
        }),
      );
    } catch (_) {}
  }

  Future<({
    String language,
    String mood,
    int cachedAtMs,
    List<MusicTrack> trending,
    List<MusicTrack> regional,
    List<MusicTrack> searchBased,
    List<MusicTrack> moodTracks,
  })?> getHomeFeedCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_homeCacheKey);
      if (raw == null) return null;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      List<MusicTrack> parseList(dynamic v) => (v as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((m) => MusicTrack.fromJson(Map<String, dynamic>.from(m)))
          .toList();

      return (
        language: (data['language'] ?? 'all').toString(),
        mood: (data['mood'] ?? 'chill').toString(),
        cachedAtMs: (data['cachedAt'] as num?)?.toInt() ?? 0,
        trending: parseList(data['trending']),
        regional: parseList(data['regional']),
        searchBased: parseList(data['searchBased']),
        moodTracks: parseList(data['moodTracks']),
      );
    } catch (_) {
      return null;
    }
  }
}

