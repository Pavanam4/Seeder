import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import 'music_service.dart';

class BatchDownloadProgress {
  final String playlistId;
  final int completed;
  final int total;
  final String currentTitle;

  const BatchDownloadProgress({
    required this.playlistId,
    required this.completed,
    required this.total,
    required this.currentTitle,
  });

  double get fraction => total > 0 ? (completed / total).clamp(0.0, 1.0) : 0.0;
}

class DownloadService {
  static const String _downloadedTracksKey = 'seeder_downloaded_tracks';
  static const String _downloadedPathsKey = 'seeder_downloaded_paths';
  static const String downloadedPlaylistId = 'seeder_permanent_downloaded';

  static final DownloadService _instance = DownloadService._internal();
  factory DownloadService() => _instance;
  DownloadService._internal();

  final MusicService _musicService = MusicService();

  final ValueNotifier<List<MusicTrack>> downloadedTracksNotifier =
      ValueNotifier<List<MusicTrack>>([]);
  final ValueNotifier<Map<String, double>> downloadProgressNotifier =
      ValueNotifier<Map<String, double>>({});
  final ValueNotifier<BatchDownloadProgress?> batchDownloadProgressNotifier =
      ValueNotifier<BatchDownloadProgress?>(null);

  Map<String, String> _localPaths = {};
  bool _initialized = false;
  String? _pauseRequestedPlaylistId;

  // Downloads are device-global so offline songs never disappear across accounts.
  static const String _globalTracksKey = '${_downloadedTracksKey}_global_v1';
  static const String _globalPathsKey = '${_downloadedPathsKey}_global_v1';

  Future<Directory> getOfflineDirectory() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final offlineDir = Directory('${docsDir.path}/offline_tracks/shared');
    if (!offlineDir.existsSync()) {
      offlineDir.createSync(recursive: true);
    }
    return offlineDir;
  }

  Future<({String folderPath, int fileCount, double totalMb})> getStorageInfo() async {
    final dir = await getOfflineDirectory();
    int count = 0;
    int totalBytes = 0;
    try {
      for (final entity in dir.listSync()) {
        if (entity is File) {
          count++;
          totalBytes += entity.lengthSync();
        }
      }
    } catch (_) {}
    return (
      folderPath: dir.path,
      fileCount: count,
      totalMb: totalBytes / (1024 * 1024),
    );
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await _loadFromStorage();
  }

  Future<void> reloadForActiveUser() async {
    // Downloads are device-global — just ensure they are loaded without clearing!
    await _loadFromStorage();
  }

  Future<void> _loadFromStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final mergedPaths = <String, String>{};
      final mergedTracksById = <String, MusicTrack>{};

      // Load global downloads first, then migrate any legacy account-scoped entries
      final pathKeys = prefs
          .getKeys()
          .where((k) => k == _globalPathsKey || k.startsWith('${_downloadedPathsKey}_'))
          .toList();
      for (final key in pathKeys) {
        final raw = prefs.getString(key);
        if (raw == null || raw.isEmpty) continue;
        try {
          final map = jsonDecode(raw) as Map<String, dynamic>;
          map.forEach((k, v) {
            final p = v.toString();
            if (p.isNotEmpty && File(p).existsSync()) {
              mergedPaths[k] = p;
            }
          });
        } catch (_) {}
      }

      final trackKeys = prefs
          .getKeys()
          .where((k) => k == _globalTracksKey || k.startsWith('${_downloadedTracksKey}_'))
          .toList();
      for (final key in trackKeys) {
        final raw = prefs.getString(key);
        if (raw == null || raw.isEmpty) continue;
        try {
          final list = jsonDecode(raw) as List<dynamic>;
          for (final item in list) {
            final track = MusicTrack.fromJson(item);
            if (mergedPaths.containsKey(track.id)) {
              mergedTracksById.putIfAbsent(track.id, () => track);
            }
          }
        } catch (_) {}
      }

      _localPaths = mergedPaths;
      downloadedTracksNotifier.value = List.unmodifiable(mergedTracksById.values.toList());
      await _saveToStorage();
    } catch (_) {
      // Keep any already-loaded downloads in memory rather than wiping them.
    }
  }

  Future<void> _saveToStorage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _globalTracksKey,
        jsonEncode(downloadedTracksNotifier.value.map((t) => t.toJson()).toList()),
      );
      await prefs.setString(_globalPathsKey, jsonEncode(_localPaths));
    } catch (_) {}
  }

  bool isDownloaded(String trackId) {
    final path = _localPaths[trackId];
    return path != null && File(path).existsSync();
  }

  String? getLocalPath(String trackId) {
    final path = _localPaths[trackId];
    if (path != null && File(path).existsSync()) {
      return path;
    }
    return null;
  }

  void _setTrackProgress(String trackId, double? progress) {
    final next = Map<String, double>.from(downloadProgressNotifier.value);
    if (progress == null) {
      next.remove(trackId);
    } else {
      next[trackId] = progress.clamp(0.0, 1.0);
    }
    downloadProgressNotifier.value = next;
  }

  Future<bool> downloadTrack(
    MusicTrack track, {
    bool Function()? shouldCancel,
  }) async {
    await init();
    if (shouldCancel?.call() == true) return false;
    if (isDownloaded(track.id)) return true;
    if (downloadProgressNotifier.value.containsKey(track.id)) return false;

    _setTrackProgress(track.id, 0.02);

    try {
      final candidates = await _musicService.getAudioStreamCandidates(
        track.id,
        fallbackQuery: '${track.title} ${track.artist}',
      );
      if (candidates.isEmpty || shouldCancel?.call() == true) {
        _setTrackProgress(track.id, null);
        return false;
      }

      final offlineDir = await getOfflineDirectory();

      final safeId = track.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final targetFile = File('${offlineDir.path}/$safeId.m4a');

      for (final uri in candidates) {
        if (shouldCancel?.call() == true) break;
        final client = http.Client();
        IOSink? sink;
        try {
          final request = http.Request('GET', uri);
          final response = await client.send(request).timeout(const Duration(seconds: 15));
          if (response.statusCode < 200 || response.statusCode >= 300) {
            client.close();
            continue;
          }

          final totalBytes = response.contentLength ?? 0;
          int receivedBytes = 0;
          sink = targetFile.openWrite();

          await for (final chunk in response.stream) {
            if (shouldCancel?.call() == true) {
              throw Exception('Download paused by user');
            }
            sink.add(chunk);
            receivedBytes += chunk.length;
            if (totalBytes > 0) {
              _setTrackProgress(track.id, (receivedBytes / totalBytes).clamp(0.02, 0.99));
            } else {
              // Indeterminate-style smooth progress increment
              final approx = (receivedBytes / (4 * 1024 * 1024)).clamp(0.05, 0.95);
              _setTrackProgress(track.id, approx);
            }
          }

          await sink.flush();
          await sink.close();
          sink = null;
          client.close();

          if (targetFile.existsSync() && targetFile.lengthSync() > 16384) {
            _localPaths[track.id] = targetFile.path;
            final updated = List<MusicTrack>.from(downloadedTracksNotifier.value)
              ..removeWhere((t) => t.id == track.id)
              ..insert(0, track);
            downloadedTracksNotifier.value = List.unmodifiable(updated);
            await _saveToStorage();
            _setTrackProgress(track.id, null);
            return true;
          }
        } catch (_) {
          try {
            await sink?.close();
          } catch (_) {}
          try {
            if (targetFile.existsSync()) targetFile.deleteSync();
          } catch (_) {}
          client.close();
        }
      }
    } catch (_) {}

    _setTrackProgress(track.id, null);
    return false;
  }

  void pausePlaylistDownload(String playlistId) {
    _pauseRequestedPlaylistId = playlistId;
    if (batchDownloadProgressNotifier.value?.playlistId == playlistId) {
      batchDownloadProgressNotifier.value = null;
    }
  }

  Future<void> downloadPlaylist(Playlist playlist) async {
    await init();
    if (playlist.tracks.isEmpty) return;
    if (batchDownloadProgressNotifier.value?.playlistId == playlist.id) return;

    _pauseRequestedPlaylistId = null;
    final total = playlist.tracks.length;
    int completed = 0;

    for (final track in playlist.tracks) {
      if (_pauseRequestedPlaylistId == playlist.id) break;
      batchDownloadProgressNotifier.value = BatchDownloadProgress(
        playlistId: playlist.id,
        completed: completed,
        total: total,
        currentTitle: track.title,
      );
      if (!isDownloaded(track.id)) {
        await downloadTrack(
          track,
          shouldCancel: () => _pauseRequestedPlaylistId == playlist.id,
        );
      }
      if (_pauseRequestedPlaylistId == playlist.id) break;
      completed++;
      batchDownloadProgressNotifier.value = BatchDownloadProgress(
        playlistId: playlist.id,
        completed: completed,
        total: total,
        currentTitle: track.title,
      );
    }

    batchDownloadProgressNotifier.value = null;
  }

  Future<void> removeDownload(String trackId) async {
    await init();
    final path = _localPaths.remove(trackId);
    if (path != null) {
      try {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
    final updated = downloadedTracksNotifier.value.where((t) => t.id != trackId).toList();
    downloadedTracksNotifier.value = List.unmodifiable(updated);
    await _saveToStorage();
  }
}
