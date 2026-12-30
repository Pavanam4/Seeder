import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'audio_player_handler.dart';

class EarbudsState {
  final bool connected;
  final String rawName;
  final String brandName;
  final String transport;
  final int batteryLevel;
  final bool hasBluetoothPermission;
  final int volume;
  final int maxVolume;
  final String soundMode;
  final int bassStrength;

  const EarbudsState({
    required this.connected,
    required this.rawName,
    required this.brandName,
    required this.transport,
    required this.batteryLevel,
    required this.hasBluetoothPermission,
    required this.volume,
    required this.maxVolume,
    required this.soundMode,
    required this.bassStrength,
  });

  static const empty = EarbudsState(
    connected: false,
    rawName: '',
    brandName: '',
    transport: 'speaker',
    batteryLevel: -1,
    hasBluetoothPermission: true,
    volume: 8,
    maxVolume: 15,
    soundMode: 'normal',
    bassStrength: 550,
  );

  bool get isBluetooth => transport == 'bluetooth' || transport == 'ble';
  bool get hasBattery => batteryLevel >= 0 && batteryLevel <= 100;

  String get bannerTitle {
    if (!connected) return '';
    if (brandName.isNotEmpty) return 'Connected • $brandName';
    if (rawName.isNotEmpty) return 'Connected • $rawName';
    return 'Earbuds Connected';
  }
}

class EarbudsService {
  EarbudsService._internal();
  static final EarbudsService _instance = EarbudsService._internal();
  factory EarbudsService() => _instance;

  static const MethodChannel _channel = MethodChannel('com.seeder.seeder_player/audio_devices');
  static const String _prefModeKey = 'seeder_earbuds_sound_mode_v1';
  static const String _prefBassKey = 'seeder_earbuds_bass_strength_v1';

  final ValueNotifier<EarbudsState> stateNotifier = ValueNotifier<EarbudsState>(EarbudsState.empty);
  final ValueNotifier<bool> topBannerVisibleNotifier = ValueNotifier<bool>(true);

  void setTopBannerVisible(bool visible) {
    if (topBannerVisibleNotifier.value != visible) {
      topBannerVisibleNotifier.value = visible;
    }
  }

  bool _initialized = false;
  AudioPlayerHandler? _audioHandler;
  AudioPlayerHandler? get audioHandler => _audioHandler;
  StreamSubscription<int?>? _sessionSub;
  int? _lastSessionId;
  String _savedSoundMode = 'normal';
  int _savedBassStrength = 550;

  static final List<(RegExp pattern, String brand)> _brandRules = [
    (RegExp(r'\b(boat|airdopes|rockerz|immortal|nirvana|stone)\b', caseSensitive: false), 'boAt'),
    (RegExp(r'\b(airpods|beats)\b', caseSensitive: false), 'Apple'),
    (RegExp(r'\b(oneplus|bullets)\b', caseSensitive: false), 'OnePlus'),
    (RegExp(r'\b(galaxy\s*buds|samsung)\b', caseSensitive: false), 'Samsung'),
    (RegExp(r'\b(sony|wf-|wh-)\b', caseSensitive: false), 'Sony'),
    (RegExp(r'\b(jbl)\b', caseSensitive: false), 'JBL'),
    (RegExp(r'\b(nothing|cmf\s*buds)\b', caseSensitive: false), 'Nothing'),
    (RegExp(r'\b(realme)\b', caseSensitive: false), 'Realme'),
    (RegExp(r'\b(noise|buds\s*vs|colorfit)\b', caseSensitive: false), 'Noise'),
    (RegExp(r'\b(boult|airbass)\b', caseSensitive: false), 'Boult'),
    (RegExp(r'\b(redmi|xiaomi|poco|mi\s+ear)\b', caseSensitive: false), 'Xiaomi'),
    (RegExp(r'\b(skullcandy)\b', caseSensitive: false), 'Skullcandy'),
    (RegExp(r'\b(bose|quietcomfort)\b', caseSensitive: false), 'Bose'),
    (RegExp(r'\b(sennheiser|momentum)\b', caseSensitive: false), 'Sennheiser'),
    (RegExp(r'\b(soundcore|anker|liberty)\b', caseSensitive: false), 'Soundcore'),
    (RegExp(r'\b(marshall)\b', caseSensitive: false), 'Marshall'),
    (RegExp(r'\b(oppo|enco)\b', caseSensitive: false), 'OPPO'),
    (RegExp(r'\b(vivo|iqoo|tws)\b', caseSensitive: false), 'vivo'),
    (RegExp(r'\b(jabra)\b', caseSensitive: false), 'Jabra'),
    (RegExp(r'\b(pixel\s*buds|google)\b', caseSensitive: false), 'Google'),
    (RegExp(r'\b(mivi|duopods)\b', caseSensitive: false), 'Mivi'),
    (RegExp(r'\b(ptron|bassbuds)\b', caseSensitive: false), 'pTron'),
    (RegExp(r'\b(portronics|zebronics)\b', caseSensitive: false), 'Audio Buds'),
  ];

  static String extractBrand(String rawName) {
    final trimmed = rawName.trim();
    if (trimmed.isEmpty) return '';
    for (final (pattern, brand) in _brandRules) {
      if (pattern.hasMatch(trimmed)) return brand;
    }
    // Fall back to concise first brand token when product name has multiple words
    final parts = trimmed.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '';
    if (parts.first.length >= 2 && parts.first.length <= 14) {
      return parts.first;
    }
    return trimmed.length > 16 ? '${trimmed.substring(0, 15)}…' : trimmed;
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      _savedSoundMode = prefs.getString(_prefModeKey) ?? 'normal';
      _savedBassStrength = (prefs.getInt(_prefBassKey) ?? 550).clamp(0, 1000);
    } catch (_) {}

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onAudioDeviceChanged' && call.arguments is Map) {
        _applyNativeMap(Map<dynamic, dynamic>.from(call.arguments as Map));
      }
    });

    await refresh();
  }

  void attachAudioHandler(AudioPlayerHandler handler) {
    if (_audioHandler == handler) return;
    _audioHandler = handler;
    _sessionSub?.cancel();
    _sessionSub = handler.player.androidAudioSessionIdStream.listen((sessionId) {
      if (sessionId != null && sessionId > 0 && sessionId != _lastSessionId) {
        _lastSessionId = sessionId;
        if (_savedSoundMode != 'normal') {
          setSoundProfile(_savedSoundMode, bassStrength: _savedBassStrength);
        }
      }
    });
  }

  Future<void> refresh() async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('getConnectedDeviceInfo');
      if (raw is Map) {
        _applyNativeMap(raw);
      }
    } catch (e) {
      debugPrint('EarbudsService.refresh error: $e');
    }
  }

  Future<bool> requestBluetoothPermission() async {
    try {
      final granted = await _channel.invokeMethod<bool>('requestBluetoothPermission');
      await refresh();
      return granted == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> setMediaVolume(int volume) async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('setMediaVolume', {'volume': volume});
      if (raw is Map) {
        _applyNativeMap(raw);
      }
    } catch (_) {}
  }

  Future<void> setSoundProfile(String mode, {int? bassStrength}) async {
    _savedSoundMode = mode;
    if (bassStrength != null) {
      _savedBassStrength = bassStrength.clamp(0, 1000);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefModeKey, _savedSoundMode);
      await prefs.setInt(_prefBassKey, _savedBassStrength);
    } catch (_) {}

    final sessionId = _audioHandler?.player.androidAudioSessionId ?? _lastSessionId ?? 0;
    try {
      final raw = await _channel.invokeMethod<dynamic>('setSoundProfile', {
        'sessionId': sessionId,
        'mode': _savedSoundMode,
        'bassStrength': _savedBassStrength,
      });
      if (raw is Map) {
        _applyNativeMap(raw);
      }
    } catch (_) {}
  }

  Future<void> openBluetoothSettings() async {
    try {
      await _channel.invokeMethod<bool>('openBluetoothSettings');
    } catch (_) {}
  }

  void _applyNativeMap(Map<dynamic, dynamic> map) {
    final connected = map['connected'] == true;
    final rawName = (map['name'] ?? '').toString().trim();
    final transport = (map['transport'] ?? 'speaker').toString();
    final batteryLevel = (map['batteryLevel'] as num?)?.toInt() ?? -1;
    final hasBtPerm = map['hasBluetoothPermission'] != false;
    final vol = (map['volume'] as num?)?.toInt() ?? 8;
    final maxVol = ((map['maxVolume'] as num?)?.toInt() ?? 15).clamp(1, 100);
    final soundMode = (map['soundMode'] ?? _savedSoundMode).toString();
    final bass = (map['bassStrength'] as num?)?.toInt() ?? _savedBassStrength;

    final brand = connected ? extractBrand(rawName) : '';
    final wasConnected = stateNotifier.value.connected;

    stateNotifier.value = EarbudsState(
      connected: connected,
      rawName: rawName,
      brandName: brand,
      transport: transport,
      batteryLevel: batteryLevel,
      hasBluetoothPermission: hasBtPerm,
      volume: vol.clamp(0, maxVol),
      maxVolume: maxVol,
      soundMode: soundMode,
      bassStrength: bass.clamp(0, 1000),
    );

    if (!wasConnected && connected) {
      topBannerVisibleNotifier.value = true;
    }
  }
}
