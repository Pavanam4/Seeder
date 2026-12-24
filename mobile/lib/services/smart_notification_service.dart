import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/track.dart';
import 'app_settings_service.dart';
import 'cloud_sync_service.dart';
import 'music_service.dart';
import 'seasonal_theme_service.dart';
import 'storage_service.dart';

/// Dynamic personalized recommendation notification engine with strict anti-spam caps:
/// - Syncs searches, listening artists, likes, and language to native Android background service
/// - Max 1 smart notification per calendar day, minimum 10h gap between notifications
/// - Respects quiet hours (10:30 PM - 8:30 AM) and never notifies during active playback
/// - Never repeats recently played or recently notified songs
class SmartNotificationService {
  static final SmartNotificationService _instance = SmartNotificationService._internal();
  factory SmartNotificationService() => _instance;
  SmartNotificationService._internal();

  static const MethodChannel _channel = MethodChannel('com.seeder.seeder_player/updater');
  static const Duration _minCooldown = Duration(hours: 10);
  static const String _lastSmartMsKey = 'seeder_smart_notif_last_ms_v1';
  static const String _lastDateKey = 'seeder_smart_notif_date_v1';
  static const String _countTodayKey = 'seeder_smart_notif_count_today_v1';
  static const String _notifiedIdsKey = 'seeder_smart_notified_ids_v1';

  Timer? _debounceSync;
  bool _initialized = false;

  /// Populated whenever the user launches or resumes the app by tapping
  /// a personalized song notification. Consumed by MainShell to start playing.
  final ValueNotifier<MusicTrack?> pendingTappedTrackNotifier =
      ValueNotifier<MusicTrack?>(null);

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    if (!kIsWeb && Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onNotificationTrackTap') {
          _handleRawTrackJson(call.arguments?.toString());
        }
      });
    }
    await rescheduleXmasAlarm();
    await consumePendingNotificationTrack();
    await syncProfile();
  }

  void _handleRawTrackJson(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      final track = MusicTrack.fromJson(decoded);
      if (track.id.isNotEmpty) {
        pendingTappedTrackNotifier.value = track;
      }
    } catch (_) {}
  }

  Future<void> consumePendingNotificationTrack() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final raw = await _channel.invokeMethod<String>('consumePendingNotificationTrack');
      _handleRawTrackJson(raw);
    } catch (_) {}
  }

  Future<void> rescheduleXmasAlarm() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('rescheduleXmasAlarm');
    } catch (_) {}
  }

  void scheduleSyncProfile() {
    _debounceSync?.cancel();
    _debounceSync = Timer(const Duration(seconds: 2), () {
      syncProfile();
    });
  }

  String _cleanArtist(String raw) {
    return raw
        .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .replaceAll(RegExp(r'VEVO$', caseSensitive: false), '')
        .trim();
  }

  Future<({
    List<String> searches,
    List<String> topArtists,
    List<String> recentIds,
    List<MusicTrack> liked,
    List<MusicTrack> recent,
    String language,
  })> _collectSignals() async {
    final storage = StorageService();
    final searches = await storage.getRecentSearches();
    final recent = await storage.getRecentTracks();
    final liked = await storage.getLikedTracks();
    final lang = CloudSyncService().musicLanguageNotifier.value;

    final artistScores = <String, double>{};
    for (var i = 0; i < liked.length && i < 20; i++) {
      final artist = _cleanArtist(liked[i].artist);
      if (artist.isEmpty || artist.toLowerCase() == 'unknown artist' || artist.toLowerCase() == 'artist') {
        continue;
      }
      artistScores[artist] = (artistScores[artist] ?? 0) + 3.0;
    }

    for (var i = 0; i < recent.length && i < 20; i++) {
      final artist = _cleanArtist(recent[i].artist);
      if (artist.isEmpty || artist.toLowerCase() == 'unknown artist' || artist.toLowerCase() == 'artist') {
        continue;
      }
      final recencyWeight = (20 - i) / 20.0 * 2.5;
      artistScores[artist] = (artistScores[artist] ?? 0) + recencyWeight;
    }

    final sortedArtists = artistScores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return (
      searches: searches.take(5).toList(),
      topArtists: sortedArtists.take(5).map((e) => e.key).toList(),
      recentIds: recent.take(25).map((t) => t.id).toList(),
      liked: liked,
      recent: recent,
      language: lang,
    );
  }

  Future<void> syncProfile() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final signals = await _collectSignals();
      await _channel.invokeMethod('syncNotificationProfile', {
        'searches': jsonEncode(signals.searches),
        'artists': jsonEncode(signals.topArtists),
        'recentIds': jsonEncode(signals.recentIds),
        'language': signals.language,
        'smartEnabled': AppSettingsService().smartNotificationsNotifier.value,
      });
    } catch (_) {}
  }

  /// Evaluates whether a smart personalized music notification is due (e.g. when
  /// the app moves to background while not playing), enforcing strict anti-spam caps.
  Future<void> evaluateAndNotifyIfDue({required bool isPlaying}) async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (isPlaying) return;
    if (!AppSettingsService().smartNotificationsNotifier.value) return;
    if (!SeasonalThemeService().smartNotifsAdminEnabledNotifier.value) return;

    final now = DateTime.now();
    final minuteOfDay = now.hour * 60 + now.minute;
    // Quiet hours: 10:30 PM - 8:30 AM
    if (minuteOfDay >= 22 * 60 + 30 || minuteOfDay < 8 * 60 + 30) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final nowMs = now.millisecondsSinceEpoch;
      final lastMs = prefs.getInt(_lastSmartMsKey) ?? 0;
      if (nowMs - lastMs < _minCooldown.inMilliseconds) return;

      final todayKey = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
      final savedDate = prefs.getString(_lastDateKey) ?? '';
      final countToday = savedDate == todayKey ? (prefs.getInt(_countTodayKey) ?? 0) : 0;
      if (countToday >= 1) return;

      final signals = await _collectSignals();
      if (signals.searches.isEmpty && signals.topArtists.isEmpty && signals.liked.isEmpty && signals.recent.isEmpty) {
        return; // Wait until user actually searches or plays something first
      }

      final notifiedIds = List<String>.from(prefs.getStringList(_notifiedIdsKey) ?? []);
      final excludedIds = {...signals.recentIds, ...notifiedIds};

      MusicTrack? pick;
      String title = 'Recommended for You 🎧';
      final music = MusicService();

      if (signals.searches.isNotEmpty) {
        final q = signals.searches.first;
        final candidates = await music.search('$q songs', limit: 10);
        for (final c in candidates) {
          if (!excludedIds.contains(c.id) && c.durationSeconds >= 90 && c.durationSeconds <= 600) {
            pick = c;
            title = 'Based on your "$q" search 🎵';
            break;
          }
        }
      }

      if (pick == null && signals.liked.isNotEmpty) {
        final seed = signals.liked.first;
        final related = await music.getRelatedTracks(seed, limit: 10);
        for (final c in related) {
          if (!excludedIds.contains(c.id) && !music.isSameSong(seed, c)) {
            pick = c;
            title = 'Picked from your Likes ❤️';
            break;
          }
        }
      }

      if (pick == null && signals.topArtists.isNotEmpty) {
        final artist = signals.topArtists.first;
        final candidates = await music.search('$artist hits', limit: 10);
        for (final c in candidates) {
          if (!excludedIds.contains(c.id) && c.durationSeconds >= 90 && c.durationSeconds <= 600) {
            pick = c;
            title = 'Fresh $artist vibe ✨';
            break;
          }
        }
      }

      if (pick == null) return;

      final body = '${pick.title} • ${pick.artist} — Tap to play on Seeder.';
      final sent = await _channel.invokeMethod<bool>('showNotification', {
        'id': 5003,
        'title': title,
        'body': body,
        'channel': 'picks',
        'trackJson': jsonEncode(pick.toJson()),
      });
      if (sent != true) return;

      final updatedIds = [pick.id, ...notifiedIds].take(30).toList();
      await prefs.setInt(_lastSmartMsKey, nowMs);
      await prefs.setString(_lastDateKey, todayKey);
      await prefs.setInt(_countTodayKey, countToday + 1);
      await prefs.setStringList(_notifiedIdsKey, updatedIds);

      await _channel.invokeMethod('markSmartNotifSent', {
        'trackId': pick.id,
        'titleKey': pick.title.toLowerCase(),
      });
    } catch (_) {}
  }
}
