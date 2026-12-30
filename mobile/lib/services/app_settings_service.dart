import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'smart_notification_service.dart';

enum StreamingQuality {
  low, // Data Saver (~48-64 kbps audio / lowest muxed)
  normal, // Balanced (~128 kbps audio / lowest muxed)
  high, // High Quality (highest audio bitrate / best muxed)
}

class AppSettingsService {
  static const String _qualityKey = 'seeder_streaming_quality_v1';
  static const String _autoPlayKey = 'seeder_autoplay_related_v1';
  static const String _wifiOnlyDownloadsKey = 'seeder_wifi_only_downloads_v1';
  static const String _smartNotifsKey = 'seeder_smart_notifications_v1';
  static const String _dockOnLeftKey = 'seeder_dock_on_left_v1';

  static final AppSettingsService _instance = AppSettingsService._internal();
  factory AppSettingsService() => _instance;
  AppSettingsService._internal();

  final ValueNotifier<StreamingQuality> streamingQualityNotifier =
      ValueNotifier<StreamingQuality>(StreamingQuality.normal);
  final ValueNotifier<bool> autoPlayNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> wifiOnlyDownloadsNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> smartNotificationsNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<bool> dockOnLeftNotifier = ValueNotifier<bool>(false);

  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final q = prefs.getString(_qualityKey);
      streamingQualityNotifier.value = _parseQuality(q);
      autoPlayNotifier.value = prefs.getBool(_autoPlayKey) ?? true;
      wifiOnlyDownloadsNotifier.value = prefs.getBool(_wifiOnlyDownloadsKey) ?? false;
      smartNotificationsNotifier.value = prefs.getBool(_smartNotifsKey) ?? true;
      dockOnLeftNotifier.value = prefs.getBool(_dockOnLeftKey) ?? false;
      _initialized = true;
    } catch (_) {}
  }

  StreamingQuality _parseQuality(String? value) {
    switch (value) {
      case 'low':
        return StreamingQuality.low;
      case 'high':
        return StreamingQuality.high;
      default:
        return StreamingQuality.normal;
    }
  }

  String qualityLabel(StreamingQuality q) {
    switch (q) {
      case StreamingQuality.low:
        return 'Data Saver';
      case StreamingQuality.normal:
        return 'Normal';
      case StreamingQuality.high:
        return 'High';
    }
  }

  String qualityDescription(StreamingQuality q) {
    switch (q) {
      case StreamingQuality.low:
        return 'Lowest data usage (~48–64 kbps audio)';
      case StreamingQuality.normal:
        return 'Balanced quality & data (~128 kbps)';
      case StreamingQuality.high:
        return 'Best sound quality (higher data usage)';
    }
  }

  Future<void> setStreamingQuality(StreamingQuality quality) async {
    streamingQualityNotifier.value = quality;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_qualityKey, quality.name);
    } catch (_) {}
  }

  Future<void> setAutoPlay(bool value) async {
    autoPlayNotifier.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoPlayKey, value);
    } catch (_) {}
  }

  Future<void> setWifiOnlyDownloads(bool value) async {
    wifiOnlyDownloadsNotifier.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_wifiOnlyDownloadsKey, value);
    } catch (_) {}
  }

  Future<void> setSmartNotifications(bool value) async {
    smartNotificationsNotifier.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_smartNotifsKey, value);
    } catch (_) {}
    await SmartNotificationService().syncProfile();
  }

  Future<void> setDockOnLeft(bool value) async {
    dockOnLeftNotifier.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_dockOnLeftKey, value);
    } catch (_) {}
  }
}
