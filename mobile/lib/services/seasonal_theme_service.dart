import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';

/// Controls temporary seasonal themes (e.g. Christmas snowfall + flying Santa)
/// and admin-managed notification flags via Firestore `seeder_config/theme`.
class SeasonalThemeService {
  static final SeasonalThemeService _instance = SeasonalThemeService._internal();
  factory SeasonalThemeService() => _instance;
  SeasonalThemeService._internal();

  static const String _fsThemeUrl =
      'https://firestore.googleapis.com/v1/projects/playmusic-1bcca/databases/(default)/documents/seeder_config/theme';
  static const String _cacheXmasKey = 'seeder_xmas_enabled_cache_v1';
  static const String _cacheSmartNotifKey = 'seeder_smart_admin_cache_v1';

  final ValueNotifier<bool> christmasActiveNotifier = ValueNotifier<bool>(_isDefaultHolidayWindow());
  final ValueNotifier<bool> smartNotifsAdminEnabledNotifier = ValueNotifier<bool>(true);

  static const MethodChannel _updaterChannel =
      MethodChannel('com.seeder.seeder_player/updater');
  static const String _cacheXmasDateKey = 'seeder_xmas_schedule_date_v1';
  static const String _cacheXmasTimeKey = 'seeder_xmas_schedule_time_v1';

  String xmasTitle = '🎄 Happy Xmas from Seeder!';
  String xmasBody = 'Wishing you a joyful Christmas! Tap to play your favorite songs & festive mixes.';
  String xmasScheduleDate = '${DateTime.now().year}-12-25';
  String xmasScheduleTime = '00:00';

  Timer? _pollTimer;
  bool _initialized = false;

  static bool _isDefaultHolidayWindow() {
    final now = DateTime.now();
    // Temporary Christmas window: Dec 24 through Dec 26 (inclusive)
    return now.month == 12 && now.day >= 24 && now.day <= 26;
  }

  void _applyChristmasState(bool enabled) {
    if (christmasActiveNotifier.value != enabled) {
      christmasActiveNotifier.value = enabled;
    }
    // When admin disables Christmas, immediately revert any seasonal palette to default gold
    if (!enabled && AppTheme.activePresetNotifier.value != SeederThemePreset.solarGold) {
      AppTheme.activePresetNotifier.value = SeederThemePreset.solarGold;
    }
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.containsKey(_cacheXmasKey)) {
        final cached = prefs.getBool(_cacheXmasKey) ?? true;
        _applyChristmasState(cached);
      } else {
        _applyChristmasState(_isDefaultHolidayWindow());
      }
      smartNotifsAdminEnabledNotifier.value = prefs.getBool(_cacheSmartNotifKey) ?? true;
    } catch (_) {}

    // Fetch live remote override right away without blocking first frame
    unawaited(refreshFromRemote());

    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => refreshFromRemote(),
    );
  }

  Future<void> refreshFromRemote() async {
    try {
      final res = await http
          .get(Uri.parse(_fsThemeUrl))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final doc = jsonDecode(res.body) as Map<String, dynamic>;
        final fields = doc['fields'] as Map<String, dynamic>? ?? {};

        final hasXmas = fields['christmasEnabled'] is Map &&
            (fields['christmasEnabled'] as Map).containsKey('booleanValue');
        final xmasEnabled = hasXmas
            ? fields['christmasEnabled']['booleanValue'] == true
            : _isDefaultHolidayWindow();

        final hasSmart = fields['smartNotifsEnabled'] is Map &&
            (fields['smartNotifsEnabled'] as Map).containsKey('booleanValue');
        final smartEnabled = hasSmart
            ? fields['smartNotifsEnabled']['booleanValue'] == true
            : true;

        final remoteTitle = fields['xmasTitle']?['stringValue'] as String?;
        final remoteBody = fields['xmasBody']?['stringValue'] as String?;
        final remoteDate = (fields['xmasScheduleDate']?['stringValue'] as String?)?.trim();
        final remoteTime = (fields['xmasScheduleTime']?['stringValue'] as String?)?.trim();
        if (remoteTitle != null && remoteTitle.trim().isNotEmpty) {
          xmasTitle = remoteTitle.trim();
        }
        if (remoteBody != null && remoteBody.trim().isNotEmpty) {
          xmasBody = remoteBody.trim();
        }

        final prefs = await SharedPreferences.getInstance();
        final prevDate = prefs.getString(_cacheXmasDateKey);
        final prevTime = prefs.getString(_cacheXmasTimeKey);
        final newDate = (remoteDate != null && remoteDate.isNotEmpty) ? remoteDate : xmasScheduleDate;
        final newTime = (remoteTime != null && remoteTime.isNotEmpty) ? remoteTime : xmasScheduleTime;
        final scheduleChanged = newDate != prevDate || newTime != prevTime;
        xmasScheduleDate = newDate;
        xmasScheduleTime = newTime;

        _applyChristmasState(xmasEnabled);
        if (smartNotifsAdminEnabledNotifier.value != smartEnabled) {
          smartNotifsAdminEnabledNotifier.value = smartEnabled;
        }

        await prefs.setBool(_cacheXmasKey, xmasEnabled);
        await prefs.setBool(_cacheSmartNotifKey, smartEnabled);
        await prefs.setString(_cacheXmasDateKey, newDate);
        await prefs.setString(_cacheXmasTimeKey, newTime);
        if (scheduleChanged || xmasEnabled) {
          _updaterChannel.invokeMethod('rescheduleXmasAlarm', {
            'date': newDate,
            'time': newTime,
          }).catchError((_) {});
        }
      } else if (res.statusCode == 404) {
        // Doc removed -> only show during default holiday window
        _applyChristmasState(_isDefaultHolidayWindow());
      }
    } catch (_) {
      // Offline: keep last known / cached status
    }
  }

  void dispose() {
    _pollTimer?.cancel();
  }
}
