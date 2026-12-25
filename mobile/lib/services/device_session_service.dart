import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'cloud_sync_service.dart';
import 'supabase_service.dart';

class DeviceSession {
  final String docId;
  final String userId;
  final String deviceId;
  final String deviceName;
  final String platform; // 'android' | 'web' | 'desktop' | 'ios'
  final String status; // 'active' | 'revoked'
  final DateTime lastActive;
  final DateTime createdAt;
  final bool isCurrentDevice;

  const DeviceSession({
    required this.docId,
    required this.userId,
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.status,
    required this.lastActive,
    required this.createdAt,
    required this.isCurrentDevice,
  });

  String get relativeLastActive {
    if (isCurrentDevice) return 'Active now';
    final diff = DateTime.now().difference(lastActive);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 30) return '${diff.inDays}d ago';
    return '${lastActive.day}/${lastActive.month}/${lastActive.year}';
  }
}

class DeviceSessionService {
  static final DeviceSessionService _instance = DeviceSessionService._internal();
  factory DeviceSessionService() => _instance;
  DeviceSessionService._internal();

  static const String _firestoreBase =
      'https://firestore.googleapis.com/v1/projects/playmusic-1bcca/databases/(default)/documents';
  static const String _sessionsCollection = 'seeder_sessions';
  static const String _bindingsCollection = 'seeder_device_bindings';
  static const String _deviceIdKey = 'seeder_device_id_v1';
  static const MethodChannel _platformChannel =
      MethodChannel('com.seeder.seeder_player/updater');

  String? _cachedDeviceId;

  Future<String> getOrCreateDeviceId() async {
    if (_cachedDeviceId != null && _cachedDeviceId!.isNotEmpty) {
      return _cachedDeviceId!;
    }
    final prefs = await SharedPreferences.getInstance();
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final androidId =
            (await _platformChannel.invokeMethod<String>('getAndroidId'))?.trim();
        if (androidId != null && androidId.isNotEmpty) {
          final hwId = 'hw_$androidId';
          _cachedDeviceId = hwId;
          await prefs.setString(_deviceIdKey, hwId);
          return hwId;
        }
      } catch (_) {}
    }
    var id = prefs.getString(_deviceIdKey);
    if (id == null || id.isEmpty) {
      final rng = Random.secure();
      final bytes = List<int>.generate(8, (_) => rng.nextInt(256));
      final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      id = 'and_$hex';
      await prefs.setString(_deviceIdKey, id);
    }
    _cachedDeviceId = id;
    return id;
  }

  String _userKey(CloudUserProfile user) {
    if (user.email != null && user.email!.isNotEmpty) {
      return 'google:${user.email!.trim().toLowerCase()}';
    }
    return 'uid:${user.id}';
  }

  String _safeDocId(String userId, String deviceId) {
    final cleanUser = userId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final cleanDevice = deviceId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return '${cleanUser}__$cleanDevice';
  }

  String _localDeviceName() {
    if (kIsWeb) return 'Web Browser';
    if (Platform.isAndroid) {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty && host.toLowerCase() != 'localhost') {
        return host;
      }
      return 'Android Phone';
    }
    if (Platform.isIOS) return 'iPhone';
    return 'Desktop';
  }

  /// Registers or updates the current mobile device as an active session.
  Future<void> registerCurrentSession(CloudUserProfile user) async {
    try {
      final deviceId = await getOrCreateDeviceId();
      final userId = _userKey(user);
      final docId = _safeDocId(userId, deviceId);
      final now = DateTime.now().toUtc().toIso8601String();

      String fcmToken = '';
      if (!kIsWeb && Platform.isAndroid) {
        try {
          await _platformChannel.invokeMethod('syncAuthUserKey', {'userKey': userId});
        } catch (_) {}
        try {
          fcmToken = (await _platformChannel.invokeMethod<String>('getFcmToken'))?.trim() ?? '';
        } catch (_) {}
      }

      await SupabaseService.upsertSession({
        'id': docId,
        'user_id': userId,
        'device_id': deviceId,
        'device_name': _localDeviceName(),
        'platform': 'android',
        'status': 'active',
        'last_active': now,
        'created_at': now,
        if (fcmToken.isNotEmpty) 'fcm_token': fcmToken,
      });
    } catch (_) {}
  }

  /// Registers a newly approved web QR session so it appears immediately under Devices.
  Future<void> registerWebQrSession({
    required CloudUserProfile user,
    required String qrSessionId,
    required String hostLabel,
  }) async {
    try {
      final userId = _userKey(user);
      final deviceId = 'web_$qrSessionId';
      final docId = _safeDocId(userId, deviceId);
      final now = DateTime.now().toUtc().toIso8601String();

      await SupabaseService.upsertSession({
        'id': docId,
        'user_id': userId,
        'device_id': deviceId,
        'device_name': hostLabel.isNotEmpty
            ? 'Seeder Web ($hostLabel)'
            : 'Seeder Web',
        'platform': 'web',
        'status': 'active',
        'last_active': now,
        'created_at': now,
      });
    } catch (_) {}
  }

  /// Fetches all active sessions for the given user account.
  Future<List<DeviceSession>> fetchActiveSessions(CloudUserProfile user) async {
    final currentDeviceId = await getOrCreateDeviceId();
    final userId = _userKey(user);
    final sessions = <DeviceSession>[];

    // 1. Supabase-first read
    final supaRows = await SupabaseService.fetchUserSessions(userId);
    for (final row in supaRows) {
      final status = (row['status'] as String?) ?? 'active';
      if (status != 'active') continue;
      final docId = (row['id'] as String?) ?? '';
      final deviceId = (row['device_id'] as String?) ?? '';
      final deviceName = (row['device_name'] as String?) ?? 'Unknown Device';
      final platform = (row['platform'] as String?) ?? 'web';
      final lastActive =
          DateTime.tryParse((row['last_active'] as String?) ?? '')?.toLocal() ??
              DateTime.now();
      final createdAt =
          DateTime.tryParse((row['created_at'] as String?) ?? '')?.toLocal() ??
              lastActive;
      sessions.add(
        DeviceSession(
          docId: docId,
          userId: userId,
          deviceId: deviceId,
          deviceName: deviceName,
          platform: platform,
          status: status,
          lastActive: lastActive,
          createdAt: createdAt,
          isCurrentDevice: deviceId == currentDeviceId,
        ),
      );
    }

    if (sessions.isNotEmpty) {
      sessions.sort((a, b) {
        if (a.isCurrentDevice != b.isCurrentDevice) {
          return a.isCurrentDevice ? -1 : 1;
        }
        return b.lastActive.compareTo(a.lastActive);
      });
      return sessions;
    }

    // 2. Legacy Firestore fallback
    final url = Uri.parse('$_firestoreBase:runQuery');

    final response = await http
        .post(
          url,
          headers: const {'Content-Type': 'application/json'},
          body: jsonEncode({
            'structuredQuery': {
              'from': [
                {'collectionId': _sessionsCollection},
              ],
              'where': {
                'fieldFilter': {
                  'field': {'fieldPath': 'userId'},
                  'op': 'EQUAL',
                  'value': {'stringValue': userId},
                },
              },
            },
          }),
        )
        .timeout(const Duration(seconds: 10));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Failed to load sessions (${response.statusCode})');
    }

    final List<dynamic> rows = jsonDecode(response.body) as List<dynamic>;

    for (final row in rows) {
      final doc = (row as Map<String, dynamic>)['document'] as Map<String, dynamic>?;
      if (doc == null) continue;
      final fields = doc['fields'] as Map<String, dynamic>?;
      if (fields == null) continue;

      final status = (fields['status']?['stringValue'] as String?) ?? 'active';
      if (status != 'active') continue;

      final namePath = (doc['name'] as String?) ?? '';
      final docId = namePath.split('/').last;
      final deviceId = (fields['deviceId']?['stringValue'] as String?) ?? '';
      final deviceName = (fields['deviceName']?['stringValue'] as String?) ?? 'Unknown Device';
      final platform = (fields['platform']?['stringValue'] as String?) ?? 'web';
      final lastActiveStr = (fields['lastActive']?['stringValue'] as String?) ?? '';
      final createdAtStr = (fields['createdAt']?['stringValue'] as String?) ?? '';

      final lastActive = DateTime.tryParse(lastActiveStr)?.toLocal() ?? DateTime.now();
      final createdAt = DateTime.tryParse(createdAtStr)?.toLocal() ?? lastActive;

      sessions.add(
        DeviceSession(
          docId: docId,
          userId: userId,
          deviceId: deviceId,
          deviceName: deviceName,
          platform: platform,
          status: status,
          lastActive: lastActive,
          createdAt: createdAt,
          isCurrentDevice: deviceId == currentDeviceId,
        ),
      );
    }

    sessions.sort((a, b) {
      if (a.isCurrentDevice != b.isCurrentDevice) {
        return a.isCurrentDevice ? -1 : 1;
      }
      return b.lastActive.compareTo(a.lastActive);
    });
    return sessions;
  }

  /// Marks this phone's own session as revoked on logout so web won't ask for a mobile code.
  Future<void> revokeCurrentSession(CloudUserProfile user) async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        await _platformChannel.invokeMethod('syncAuthUserKey', {'userKey': ''});
      } catch (_) {}
    }
    try {
      final deviceId = await getOrCreateDeviceId();
      final userId = _userKey(user);
      final docId = _safeDocId(userId, deviceId);
      await terminateSession(docId);
    } catch (_) {}
  }

  /// Marks a remote session as revoked so the untrusted device gets signed out.
  Future<bool> terminateSession(String docId) async {
    try {
      final ok = await SupabaseService.revokeSession(docId);
      if (ok) return true;

      const mask = 'updateMask.fieldPaths=status&updateMask.fieldPaths=revokedAt';
      final url = Uri.parse('$_firestoreBase/$_sessionsCollection/$docId?$mask');
      final res = await http
          .patch(
            url,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'fields': {
                'status': {'stringValue': 'revoked'},
                'revokedAt': {
                  'stringValue': DateTime.now().toUtc().toIso8601String(),
                },
              },
            }),
          )
          .timeout(const Duration(seconds: 8));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  String _safeBindingDocId(String deviceId) =>
      deviceId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  /// Saves a device-level binding in Supabase so clearing app data on Android
  /// restores the signed-in account and logout security key automatically.
  Future<void> savePersistentDeviceBinding(
    CloudUserProfile user, {
    String? logoutKeyHash,
  }) async {
    try {
      final deviceId = await getOrCreateDeviceId();
      if (!deviceId.startsWith('hw_')) return;
      final docId = _safeBindingDocId(deviceId);
      await SupabaseService.upsertDeviceBinding({
        'device_id': docId,
        'active': true,
        'user_id': user.id,
        'display_name': user.displayName,
        'provider': user.provider,
        if (user.email != null && user.email!.isNotEmpty) 'email': user.email!,
        if (user.photoUrl != null && user.photoUrl!.isNotEmpty)
          'photo_url': user.photoUrl!,
        if (logoutKeyHash != null && logoutKeyHash.isNotEmpty)
          'logout_key_hash': logoutKeyHash,
      });
    } catch (_) {}
  }

  /// Restores the signed-in profile + logout key hash for this hardware device
  /// if local app data was cleared without an authorized in-app signOut.
  Future<({CloudUserProfile profile, String? logoutKeyHash})?>
      restorePersistentDeviceBinding() async {
    try {
      final deviceId = await getOrCreateDeviceId();
      if (!deviceId.startsWith('hw_')) return null;
      final docId = _safeBindingDocId(deviceId);

      // 1. Supabase-first read
      final supa = await SupabaseService.fetchDeviceBinding(docId);
      if (supa != null) {
        final active = supa['active'] == true;
        final userId = supa['user_id'] as String?;
        if (!active || userId == null || userId.isEmpty) return null;
        return (
          profile: CloudUserProfile(
            id: userId,
            displayName: (supa['display_name'] as String?) ?? 'Listener',
            email: supa['email'] as String?,
            provider: (supa['provider'] as String?) ?? 'google',
            photoUrl: supa['photo_url'] as String?,
          ),
          logoutKeyHash: supa['logout_key_hash'] as String?,
        );
      }

      // 2. One-time legacy Firestore fallback + auto-migrate to Supabase
      final url = Uri.parse('$_firestoreBase/$_bindingsCollection/$docId');
      final res = await http.get(url).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;

      final doc = jsonDecode(res.body) as Map<String, dynamic>;
      final fields = doc['fields'] as Map<String, dynamic>? ?? {};
      final active = fields['active']?['booleanValue'] == true;
      final userId = fields['userId']?['stringValue'] as String?;
      if (!active || userId == null || userId.isEmpty) return null;

      final displayName =
          (fields['displayName']?['stringValue'] as String?) ?? 'Listener';
      final email = fields['email']?['stringValue'] as String?;
      final provider =
          (fields['provider']?['stringValue'] as String?) ?? 'google';
      final photoUrl = fields['photoUrl']?['stringValue'] as String?;
      final logoutKeyHash = fields['logoutKeyHash']?['stringValue'] as String?;

      // Migrate legacy binding into Supabase
      SupabaseService.upsertDeviceBinding({
        'device_id': docId,
        'active': true,
        'user_id': userId,
        'display_name': displayName,
        'provider': provider,
        if (email != null && email.isNotEmpty) 'email': email,
        if (photoUrl != null && photoUrl.isNotEmpty) 'photo_url': photoUrl,
        if (logoutKeyHash != null && logoutKeyHash.isNotEmpty)
          'logout_key_hash': logoutKeyHash,
      });

      return (
        profile: CloudUserProfile(
          id: userId,
          displayName: displayName,
          email: email,
          provider: provider,
          photoUrl: photoUrl,
        ),
        logoutKeyHash: logoutKeyHash,
      );
    } catch (_) {
      return null;
    }
  }

  /// Returns true if this hardware device currently has an active anti-wipe
  /// device binding.
  Future<bool> hasPersistentDeviceBinding() async {
    final restored = await restorePersistentDeviceBinding();
    return restored != null;
  }

  /// Clears the hardware device binding when the user explicitly signs out
  /// inside the app after passing the logout security key.
  Future<void> clearPersistentDeviceBinding() async {
    try {
      final deviceId = await getOrCreateDeviceId();
      if (!deviceId.startsWith('hw_')) return;
      final docId = _safeBindingDocId(deviceId);
      await SupabaseService.deactivateDeviceBinding(docId);
    } catch (_) {}
  }
}
