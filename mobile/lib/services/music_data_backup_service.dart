import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import 'app_settings_service.dart';
import 'cloud_sync_service.dart';
import 'smart_notification_service.dart';
import 'storage_service.dart';

class MusicBackupSummary {
  final String jsonString;
  final int playlistsCount;
  final int likedCount;
  final int recentCount;
  final int searchesCount;
  final int artistWeightsCount;
  final String sourceName;
  final String exportedAt;
  final String language;

  const MusicBackupSummary({
    required this.jsonString,
    required this.playlistsCount,
    required this.likedCount,
    required this.recentCount,
    required this.searchesCount,
    required this.artistWeightsCount,
    required this.sourceName,
    required this.exportedAt,
    required this.language,
  });
}

class MusicDataBackupService {
  static final MusicDataBackupService _instance = MusicDataBackupService._internal();
  factory MusicDataBackupService() => _instance;
  MusicDataBackupService._internal();

  static const MethodChannel _channel = MethodChannel('com.seeder.seeder_player/updater');

  String _cleanArtist(String raw) {
    return raw
        .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .replaceAll(RegExp(r'VEVO$', caseSensitive: false), '')
        .trim();
  }

  /// Packages all user music data: playlists, likes, listening history,
  /// recommendation algorithm artist weights + search seeds, language & settings.
  Future<MusicBackupSummary> buildExportBundle() async {
    final storage = StorageService();
    final cloud = CloudSyncService();
    final settings = AppSettingsService();

    final playlists = await storage.getPlaylists();
    final likedTracks = await storage.getLikedTracks();
    final recentTracks = await storage.getRecentTracks();
    final recentSearches = await storage.getRecentSearches();
    final user = cloud.userNotifier.value;
    final language = cloud.musicLanguageNotifier.value;

    final artistWeights = <String, double>{};
    for (final t in likedTracks) {
      final a = _cleanArtist(t.artist);
      if (a.isEmpty || a.toLowerCase() == 'unknown artist' || a.toLowerCase() == 'artist') {
        continue;
      }
      artistWeights[a] = (artistWeights[a] ?? 0) + 3.0;
    }
    for (var i = 0; i < recentTracks.length; i++) {
      final a = _cleanArtist(recentTracks[i].artist);
      if (a.isEmpty || a.toLowerCase() == 'unknown artist' || a.toLowerCase() == 'artist') {
        continue;
      }
      final w = ((recentTracks.length - i) / recentTracks.length) * 2.5;
      artistWeights[a] = double.parse(((artistWeights[a] ?? 0) + w).toStringAsFixed(2));
    }
    for (final p in playlists) {
      for (final t in p.tracks) {
        final a = _cleanArtist(t.artist);
        if (a.isEmpty || a.toLowerCase() == 'unknown artist' || a.toLowerCase() == 'artist') {
          continue;
        }
        artistWeights[a] = double.parse(((artistWeights[a] ?? 0) + 0.8).toStringAsFixed(2));
      }
    }

    final exportedAt = DateTime.now().toUtc().toIso8601String();
    final sourceName = user?.displayName ?? 'Guest Listener';

    final payload = <String, dynamic>{
      'app': 'Seeder.play',
      'schemaVersion': 1,
      'exportedAt': exportedAt,
      'sourceAccount': {
        'id': user?.id ?? 'guest',
        'displayName': sourceName,
        'provider': user?.provider ?? 'guest',
      },
      'musicLanguage': language,
      'playlists': playlists.map((p) => p.toJson()).toList(),
      'likedTracks': likedTracks.map((t) => t.toJson()).toList(),
      'recentTracks': recentTracks.map((t) => t.toJson()).toList(),
      'recentSearches': recentSearches,
      'algorithmProfile': {
        'artistWeights': artistWeights,
        'topSearches': recentSearches.take(10).toList(),
        'preferredLanguage': language,
      },
      'settings': {
        'streamingQuality': settings.streamingQualityNotifier.value.name,
        'autoPlay': settings.autoPlayNotifier.value,
        'wifiOnlyDownloads': settings.wifiOnlyDownloadsNotifier.value,
        'smartNotifications': settings.smartNotificationsNotifier.value,
      },
    };

    const encoder = JsonEncoder.withIndent('  ');
    return MusicBackupSummary(
      jsonString: encoder.convert(payload),
      playlistsCount: playlists.length,
      likedCount: likedTracks.length,
      recentCount: recentTracks.length,
      searchesCount: recentSearches.length,
      artistWeightsCount: artistWeights.length,
      sourceName: sourceName,
      exportedAt: exportedAt,
      language: language,
    );
  }

  Future<({String path, MusicBackupSummary summary})> exportToDownloads() async {
    final summary = await buildExportBundle();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final filename = 'seeder_music_backup_$stamp.json';

    String savedPath = filename;
    if (!kIsWeb && Platform.isAndroid) {
      final res = await _channel.invokeMethod<String>('saveBackupJsonToDownloads', {
        'filename': filename,
        'content': summary.jsonString,
      });
      if (res != null && res.isNotEmpty) savedPath = res;
    }
    return (path: savedPath, summary: summary);
  }

  Future<String?> pickBackupFile() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    return _channel.invokeMethod<String>('pickBackupJsonFile');
  }

  MusicBackupSummary parsePreview(String rawJson) {
    final decoded = jsonDecode(rawJson.trim()) as Map<String, dynamic>;
    final playlists = (decoded['playlists'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(Playlist.fromJson)
        .toList();
    final likes = (decoded['likedTracks'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(MusicTrack.fromJson)
        .toList();
    final recent = (decoded['recentTracks'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(MusicTrack.fromJson)
        .toList();
    final searches = (decoded['recentSearches'] as List<dynamic>? ?? [])
        .map((e) => e.toString())
        .where((s) => s.trim().isNotEmpty)
        .toList();
    final weights =
        (decoded['algorithmProfile']?['artistWeights'] as Map<String, dynamic>?) ?? {};
    final sourceName =
        (decoded['sourceAccount']?['displayName'] as String?) ?? 'Previous Account';
    final exportedAt = (decoded['exportedAt'] as String?) ?? '';
    final language = (decoded['musicLanguage'] as String?) ?? 'all';

    return MusicBackupSummary(
      jsonString: rawJson,
      playlistsCount: playlists.length,
      likedCount: likes.length,
      recentCount: recent.length,
      searchesCount: searches.length,
      artistWeightsCount: weights.length,
      sourceName: sourceName,
      exportedAt: exportedAt,
      language: language,
    );
  }

  /// Imports playlists, likes, listening history, recommendation search seeds,
  /// language, and preferences into the currently active account and syncs to Firestore.
  Future<MusicBackupSummary> importBundle(String rawJson, {bool merge = true}) async {
    final decoded = jsonDecode(rawJson.trim()) as Map<String, dynamic>;

    final incomingPlaylists = (decoded['playlists'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(Playlist.fromJson)
        .toList();
    final incomingLikes = (decoded['likedTracks'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(MusicTrack.fromJson)
        .toList();
    final incomingRecent = (decoded['recentTracks'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(MusicTrack.fromJson)
        .toList();
    final incomingSearches = (decoded['recentSearches'] as List<dynamic>? ?? [])
        .map((e) => e.toString().trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final storage = StorageService();
    final cloud = CloudSyncService();

    List<Playlist> finalPlaylists;
    List<MusicTrack> finalLikes;
    List<MusicTrack> finalRecent;
    List<String> finalSearches;

    if (merge) {
      final existingPlaylists = await storage.getPlaylists();
      finalPlaylists = List<Playlist>.from(existingPlaylists);
      for (final inc in incomingPlaylists) {
        final matchIdx = finalPlaylists.indexWhere(
          (e) => e.id == inc.id || e.name.toLowerCase() == inc.name.toLowerCase(),
        );
        if (matchIdx == -1) {
          finalPlaylists.add(inc);
        } else {
          final cur = finalPlaylists[matchIdx];
          final mergedTracks = List<MusicTrack>.from(cur.tracks);
          for (final t in inc.tracks) {
            if (!mergedTracks.any((x) => x.id == t.id)) {
              mergedTracks.add(t);
            }
          }
          finalPlaylists[matchIdx] = Playlist(
            id: cur.id,
            name: cur.name,
            description: cur.description,
            coverUrl: cur.coverUrl ?? inc.coverUrl,
            createdAt: cur.createdAt,
            tracks: mergedTracks,
          );
        }
      }

      final existingLikes = await storage.getLikedTracks();
      finalLikes = List<MusicTrack>.from(existingLikes);
      for (final t in incomingLikes) {
        if (!finalLikes.any((e) => e.id == t.id)) {
          finalLikes.add(t);
        }
      }

      final existingRecent = await storage.getRecentTracks();
      finalRecent = List<MusicTrack>.from(existingRecent);
      for (final t in incomingRecent) {
        if (!finalRecent.any((e) => e.id == t.id)) {
          finalRecent.add(t);
        }
      }
      if (finalRecent.length > 30) {
        finalRecent = finalRecent.sublist(0, 30);
      }

      final existingSearches = await storage.getRecentSearches();
      finalSearches = [...existingSearches, ...incomingSearches];
    } else {
      finalPlaylists = incomingPlaylists;
      finalLikes = incomingLikes;
      finalRecent = incomingRecent.take(30).toList();
      finalSearches = incomingSearches;
    }

    await storage.savePlaylistsLocalOnly(finalPlaylists);
    await storage.saveLikedTracksLocalOnly(finalLikes);
    await storage.saveRecentTracksLocalOnly(finalRecent);
    await storage.saveRecentSearchesList(finalSearches);

    final incomingLang = decoded['musicLanguage'] as String?;
    if (incomingLang != null && incomingLang.isNotEmpty) {
      await cloud.saveMusicLanguage(incomingLang);
    }

    final s = decoded['settings'] as Map<String, dynamic>?;
    if (s != null) {
      final settings = AppSettingsService();
      final q = s['streamingQuality'] as String?;
      if (q == 'low') {
        await settings.setStreamingQuality(StreamingQuality.low);
      } else if (q == 'high') {
        await settings.setStreamingQuality(StreamingQuality.high);
      } else if (q == 'normal') {
        await settings.setStreamingQuality(StreamingQuality.normal);
      }
      if (s['autoPlay'] is bool) await settings.setAutoPlay(s['autoPlay'] as bool);
      if (s['wifiOnlyDownloads'] is bool) {
        await settings.setWifiOnlyDownloads(s['wifiOnlyDownloads'] as bool);
      }
      if (s['smartNotifications'] is bool) {
        await settings.setSmartNotifications(s['smartNotifications'] as bool);
      }
    }

    if (cloud.userNotifier.value != null) {
      await cloud.pushToCloud(
        playlists: finalPlaylists,
        likedTracks: finalLikes,
        recentTracks: finalRecent,
        musicLanguage: incomingLang,
      );
    }
    await SmartNotificationService().syncProfile();
    return buildExportBundle();
  }
}
