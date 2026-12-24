import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'cloud_sync_service.dart';
import 'device_session_service.dart';

/// Stores a per-account logout protection key (4+ chars: PIN, name, or word)
/// so nobody can sign out of the phone without the owner's key.
class LogoutLockService {
  static final LogoutLockService _instance = LogoutLockService._internal();
  factory LogoutLockService() => _instance;
  LogoutLockService._internal();

  static const String _keyPrefix = 'seeder_logout_lock_hash_v1_';

  final ValueNotifier<bool> hasKeyNotifier = ValueNotifier<bool>(false);
  String? _activeUserId;

  String _hashKey(String userId, String raw) {
    final normalized = 'seeder::$userId::${raw.trim().toLowerCase()}';
    var h1 = 0x811c9dc5;
    var h2 = 0x01000193;
    for (final unit in normalized.codeUnits) {
      h1 ^= unit;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 ^= (unit + 31);
      h2 = (h2 * 0x85ebca6b) & 0xffffffff;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}_${h2.toRadixString(16).padLeft(8, '0')}';
  }

  Future<void> syncForUser(String? userId) async {
    _activeUserId = userId;
    if (userId == null || userId.isEmpty) {
      hasKeyNotifier.value = false;
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('$_keyPrefix$userId');
    hasKeyNotifier.value = stored != null && stored.isNotEmpty;
  }

  Future<bool> hasLogoutKey(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('$_keyPrefix$userId');
    final exists = stored != null && stored.isNotEmpty;
    if (_activeUserId == userId) {
      hasKeyNotifier.value = exists;
    }
    return exists;
  }

  Future<String?> getStoredHash(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('$_keyPrefix$userId');
    return (stored != null && stored.isNotEmpty) ? stored : null;
  }

  Future<void> restoreHash(String userId, String hash) async {
    if (hash.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_keyPrefix$userId', hash);
    _activeUserId = userId;
    hasKeyNotifier.value = true;
  }

  Future<void> setLogoutKey(String userId, String rawKey) async {
    final hash = _hashKey(userId, rawKey);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_keyPrefix$userId', hash);
    _activeUserId = userId;
    hasKeyNotifier.value = true;
    final currentUser = CloudSyncService().userNotifier.value;
    if (currentUser != null && currentUser.id == userId) {
      DeviceSessionService().savePersistentDeviceBinding(
        currentUser,
        logoutKeyHash: hash,
      );
    }
  }

  Future<bool> verifyLogoutKey(String userId, String rawKey) async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('$_keyPrefix$userId');
    if (stored == null || stored.isEmpty) return true;
    return stored == _hashKey(userId, rawKey);
  }
}
