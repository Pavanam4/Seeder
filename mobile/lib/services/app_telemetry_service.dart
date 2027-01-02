import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'audio_player_handler.dart';
import 'cloud_sync_service.dart';
import 'device_session_service.dart';
import 'update_service.dart';

/// Reports real-time installed-app status, device hardware info, active user,
/// and now-playing metadata to Firebase Realtime Database (`seeder_analytics`)
/// for instant streaming visibility in the Seeder Admin Portal.
class AppTelemetryService {
  static final AppTelemetryService _instance = AppTelemetryService._internal();
  factory AppTelemetryService() => _instance;
  AppTelemetryService._internal();

  static const String _rtdbBase =
      'https://playmusic-1bcca-default-rtdb.asia-southeast1.firebasedatabase.app/seeder_analytics';
  static const String _firstSeenKey = 'seeder_telemetry_first_seen_v1';
  static const String _accountFirstSeenPrefix = 'seeder_acct_seen_v1_';
  static const MethodChannel _platformChannel =
      MethodChannel('com.seeder.seeder_player/updater');

  bool _started = false;
  bool _isOnline = true;
  AudioPlayerHandler? _audioHandler;
  Timer? _heartbeatTimer;
  Timer? _debounceTimer;
  String? _deviceId;
  String _firstSeenAt = '';
  Map<String, dynamic> _hwInfo = const {};
  String _lastTrackSig = '';

  Future<void> initAndReportOpen({AudioPlayerHandler? audioHandler}) async {
    if (audioHandler != null) {
      _audioHandler = audioHandler;
    }
    if (_started) {
      _attachAudioListeners();
      return;
    }
    _started = true;
    _isOnline = true;

    try {
      _deviceId = await DeviceSessionService().getOrCreateDeviceId();
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now().toUtc().toIso8601String();
      final cachedFirst = prefs.getString(_firstSeenKey);
      final isFirstInstall = cachedFirst == null || cachedFirst.isEmpty;
      _firstSeenAt = isFirstInstall ? now : cachedFirst;
      if (isFirstInstall) {
        await prefs.setString(_firstSeenKey, now);
      }

      if (!kIsWeb && Platform.isAndroid) {
        try {
          final raw = await _platformChannel
              .invokeMapMethod<String, dynamic>('getDeviceTelemetry');
          if (raw != null && raw.isNotEmpty) {
            _hwInfo = raw;
          }
        } catch (_) {}
      }

      CloudSyncService().userNotifier.addListener(_onUserChanged);
      CloudSyncService().hasSkippedLoginNotifier.addListener(_onUserChanged);
      _attachAudioListeners();

      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 45), (_) {
        if (_isOnline) {
          _pushTelemetry(incrementOpen: false);
        }
      });

      await _pushTelemetry(incrementOpen: true, countUniqueDevice: isFirstInstall);
      _ensureHeartbeatTimer();
    } catch (_) {}
  }

  void _ensureHeartbeatTimer() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      final isPlaying = _audioHandler?.player.playing ?? false;
      if (_isOnline || isPlaying) {
        _pushTelemetry(incrementOpen: false);
      }
    });
  }

  void attachAudioHandler(AudioPlayerHandler handler) {
    _audioHandler = handler;
    _attachAudioListeners();
  }

  void _attachAudioListeners() {
    final handler = _audioHandler;
    if (handler == null) return;
    handler.mediaItem.listen((_) => _schedulePlaybackSync());
    handler.playbackState.listen((_) => _schedulePlaybackSync());
  }

  void _schedulePlaybackSync() {
    if (!_started) return;
    final handler = _audioHandler;
    final track = handler?.currentTrack;
    final playing = handler?.player.playing ?? false;
    final sig = '${track?.id ?? ''}|${track?.title ?? ''}|$playing';
    if (sig == _lastTrackSig) return;
    _lastTrackSig = sig;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 900), () {
      _pushTelemetry(incrementOpen: false);
    });
  }

  void _onUserChanged() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 400), () {
      _pushTelemetry(incrementOpen: false);
    });
  }

  Future<void> setAppOnline(bool online) async {
    _isOnline = online;
    if (!_started) return;
    await _pushTelemetry(incrementOpen: false);
  }

  Map<String, dynamic> _svInc([int n = 1]) => {
        '.sv': {'increment': n},
      };

  Future<void> _rtdbPatch(String path, Map<String, dynamic> body) async {
    try {
      await http
          .patch(
            Uri.parse('$_rtdbBase/$path.json'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 7));
    } catch (_) {}
  }

  Future<void> _pushTelemetry({
    required bool incrementOpen,
    bool countUniqueDevice = false,
  }) async {
    final deviceId = _deviceId ?? await DeviceSessionService().getOrCreateDeviceId();
    if (deviceId.isEmpty) return;

    final nowDt = DateTime.now();
    final now = nowDt.toUtc().toIso8601String();
    final todayKey =
        '${nowDt.year}-${nowDt.month.toString().padLeft(2, '0')}-${nowDt.day.toString().padLeft(2, '0')}';
    final firstParsed = DateTime.tryParse(_firstSeenAt)?.toLocal();
    final firstSeenDate = firstParsed != null
        ? '${firstParsed.year}-${firstParsed.month.toString().padLeft(2, '0')}-${firstParsed.day.toString().padLeft(2, '0')}'
        : todayKey;
    final safeDocId = deviceId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

    final user = CloudSyncService().userNotifier.value;
    final skipped = CloudSyncService().hasSkippedLoginNotifier.value;
    final manufacturer = (_hwInfo['manufacturer'] ?? '').toString().trim();
    final brand = (_hwInfo['brand'] ?? '').toString().trim();
    final model = (_hwInfo['model'] ?? '').toString().trim();
    final androidVer = (_hwInfo['androidVersion'] ?? '').toString().trim();
    final sdkInt = (_hwInfo['sdkInt'] as num?)?.toInt() ?? 0;
    final nativeAppVer = (_hwInfo['appVersion'] ?? '').toString().trim();
    final nativeBuild = (_hwInfo['buildNumber'] as num?)?.toInt() ?? 0;

    final appVersion = nativeAppVer.isNotEmpty ? nativeAppVer : UpdateService.currentVersion;
    final buildNumber = nativeBuild > 0 ? nativeBuild : UpdateService.currentBuildNumber;

    final displayModel = [
      if (manufacturer.isNotEmpty) manufacturer,
      if (model.isNotEmpty) model,
    ].join(' ').trim();

    final track = _audioHandler?.currentTrack;
    final isPlaying = _audioHandler?.player.playing ?? false;
    final effectiveOnline = _isOnline || isPlaying;

    final devicePayload = <String, dynamic>{
      'deviceId': deviceId,
      'platform': kIsWeb ? 'web' : (Platform.isAndroid ? 'android' : Platform.operatingSystem),
      'installState': 'installed',
      'manufacturer': manufacturer,
      'brand': brand,
      'model': model.isNotEmpty ? model : 'Android Device',
      'deviceLabel': displayModel.isNotEmpty ? displayModel : 'Android Phone',
      'androidVersion': androidVer,
      'sdkInt': sdkInt,
      'appVersion': appVersion,
      'buildNumber': buildNumber,
      'authState': user != null
          ? 'signed_in'
          : (skipped ? 'guest' : 'login_screen'),
      'userId': user?.id ?? '',
      'userName': user?.displayName ?? (skipped ? 'Guest Listener' : 'Login Screen'),
      'userEmail': user?.email ?? '',
      'provider': user?.provider ?? 'none',
      'isOnline': effectiveOnline,
      'isPlaying': isPlaying,
      'currentTrackTitle': track?.title ?? '',
      'currentTrackArtist': track?.artist ?? '',
      'language': CloudSyncService().musicLanguageNotifier.value,
      'firstSeenAt': _firstSeenAt.isNotEmpty ? _firstSeenAt : now,
      'firstSeenDate': firstSeenDate,
      'lastSeenAt': now,
      'lastBackgroundAliveAt': now,
      if (incrementOpen) 'openCount': _svInc(1),
    };

    final tasks = <Future<void>>[
      _rtdbPatch('app_devices/$safeDocId', devicePayload),
    ];

    if (incrementOpen) {
      final statsPayload = <String, dynamic>{
        'lastOpenAt': now,
        'latestAppVersion': appVersion,
        'lastDayKey': todayKey,
        'totalAppOpens': _svInc(1),
        'dailyOpens_$todayKey': _svInc(1),
      };
      if (countUniqueDevice) {
        statsPayload['registeredInstalls'] = _svInc(1);
        statsPayload['dailyNewInstalls_$todayKey'] = _svInc(1);
      }
      tasks.add(_rtdbPatch('app_stats', statsPayload));
    }

    if (user != null && user.id.isNotEmpty) {
      final safeUid = user.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      var acctFirstSeen = now;
      var acctFirstDate = todayKey;
      try {
        final prefs = await SharedPreferences.getInstance();
        final cachedAcct = prefs.getString('$_accountFirstSeenPrefix$safeUid');
        if (cachedAcct != null && cachedAcct.isNotEmpty) {
          acctFirstSeen = cachedAcct;
          final parsed = DateTime.tryParse(cachedAcct)?.toLocal();
          if (parsed != null) {
            acctFirstDate =
                '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}';
          }
        } else {
          await prefs.setString('$_accountFirstSeenPrefix$safeUid', now);
        }
      } catch (_) {}

      tasks.add(_rtdbPatch('accounts/$safeUid', {
        'userId': user.id,
        'displayName': user.displayName,
        'email': user.email ?? '',
        'provider': user.provider,
        'firstSeenAt': acctFirstSeen,
        'firstSeenDate': acctFirstDate,
        'lastSeenAt': now,
      }));
    }

    await Future.wait(tasks);
  }

  void dispose() {
    _heartbeatTimer?.cancel();
    _debounceTimer?.cancel();
  }
}
