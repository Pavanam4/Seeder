import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';

/// Controls temporary seasonal themes (e.g. Christmas snowfall + flying Santa)
/// and admin-managed notification flags via Firebase RTDB `seeder_config/theme`.
class SeasonalThemeService {
  static final SeasonalThemeService _instance = SeasonalThemeService._internal();
  factory SeasonalThemeService() => _instance;
  SeasonalThemeService._internal();

  static const String _rtdbThemeUrl =
      'https://playmusic-1bcca-default-rtdb.asia-southeast1.firebasedatabase.app/seeder_config/theme.json';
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
          .get(Uri.parse(_rtdbThemeUrl))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is! Map<String, dynamic>) {
          _applyChristmasState(_isDefaultHolidayWindow());
          return;
        }

        final xmasEnabled = decoded.containsKey('christmasEnabled')
            ? decoded['christmasEnabled'] == true
            : _isDefaultHolidayWindow();

        final smartEnabled = decoded.containsKey('smartNotifsEnabled')
            ? decoded['smartNotifsEnabled'] == true
            : true;

        final remoteTitle = decoded['xmasTitle'] as String?;
        final remoteBody = decoded['xmasBody'] as String?;
        final remoteDate = (decoded['xmasScheduleDate'] as String?)?.trim();
        final remoteTime = (decoded['xmasScheduleTime'] as String?)?.trim();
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
