import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'cloud_sync_service.dart';

/// Supabase data client for `seeder_users`, `seeder_sessions`,
/// `seeder_device_bindings`, and `seeder_login_challenges`.
///
/// Prefers the authenticated `/api/data` proxy (backed by verified Firebase ID
/// tokens) so strict Supabase RLS can block unauthenticated `anon` access,
/// with direct PostgREST fallback when no token is present yet.
class SupabaseService {
  static const String baseUrl = 'https://olpgzrwgelpimbkskosh.supabase.co/rest/v1';
  static const String apiKey = 'sb_publishable_DbOqnKkktGFd7WzIdRBuqw_OAQc9WqZ';
  static const String _dataProxyBase = 'https://seeder-07.vercel.app/api/data';

  static Map<String, String> get _headers => const {
        'apikey': apiKey,
        'Content-Type': 'application/json',
      };

  static const MethodChannel _channel = MethodChannel('com.seeder.seeder_player/updater');

  static Future<String?> _getIdToken() async {
    try {
      final token = await CloudSyncService().getValidIdToken();
      if (token != null && token.isNotEmpty) {
        _channel.invokeMethod('syncAuthToken', {'idToken': token}).catchError((_) {});
        return token;
      }
    } catch (_) {}
    return null;
  }

  static Future<dynamic> _proxyGet(String query) async {
    final token = await _getIdToken();
    if (token == null || token.isEmpty) {
      debugPrint('[SupabaseProxy] GET $query skipped: no ID token');
      return null;
    }
    try {
      final res = await http
          .get(
            Uri.parse('$_dataProxyBase?$query'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 7));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['success'] == true) {
          return decoded['data'];
        }
      } else {
        debugPrint('[SupabaseProxy] GET $query failed: HTTP ${res.statusCode} ${res.body}');
      }
    } catch (e) {
      debugPrint('[SupabaseProxy] GET $query error: $e');
    }
    return null;
  }

  static Future<bool?> _proxyPost(String action, Map<String, dynamic> body) async {
    final token = await _getIdToken();
    if (token == null || token.isEmpty) {
      debugPrint('[SupabaseProxy] POST $action skipped: no ID token');
      return null;
    }
    try {
      final res = await http
          .post(
            Uri.parse('$_dataProxyBase?action=$action'),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return true;
      }
      debugPrint('[SupabaseProxy] POST $action failed: HTTP ${res.statusCode} ${res.body}');
      if (res.statusCode == 401 || res.statusCode == 403) {
        return false;
      }
    } catch (e) {
      debugPrint('[SupabaseProxy] POST $action error: $e');
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // seeder_users
  // ---------------------------------------------------------------------------

  static Future<({bool reachedCloud, Map<String, dynamic>? data})> fetchUserResult(
    String userId,
  ) async {
    final token = await _getIdToken();
    if (token != null && token.isNotEmpty) {
      try {
        final res = await http
            .get(
              Uri.parse('$_dataProxyBase?action=fetchUser&userId=${Uri.encodeComponent(userId)}'),
              headers: {'Authorization': 'Bearer $token'},
            )
            .timeout(const Duration(seconds: 7));
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final decoded = jsonDecode(res.body);
          if (decoded is Map<String, dynamic> && decoded['success'] == true) {
            final d = decoded['data'];
            return (
              reachedCloud: true,
              data: d is Map<String, dynamic> ? d : null,
            );
          }
        } else {
          debugPrint('[SupabaseProxy] GET fetchUser failed: HTTP ${res.statusCode} ${res.body}');
        }
      } catch (e) {
        debugPrint('[SupabaseProxy] GET fetchUser error: $e');
      }
      return (reachedCloud: false, data: null);
    }
    return (reachedCloud: false, data: null);
  }

  static Future<Map<String, dynamic>?> fetchUser(String userId) async {
    final result = await fetchUserResult(userId);
    if (result.reachedCloud) return result.data;
    try {
      final uri = Uri.parse(
        '$baseUrl/seeder_users?id=eq.${Uri.encodeComponent(userId)}&select=*&limit=1',
      );
      final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is List && decoded.isNotEmpty && decoded.first is Map<String, dynamic>) {
        return decoded.first as Map<String, dynamic>;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> upsertUser(String userId, Map<String, dynamic> payload) async {
    final body = <String, dynamic>{
      'id': userId,
      ...payload,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final proxied = await _proxyPost('upsertUser', {'userId': userId, 'payload': body});
    if (proxied != null) return proxied;
    try {
      final uri = Uri.parse('$baseUrl/seeder_users?on_conflict=id');
      final res = await http
          .post(
            uri,
            headers: {
              ..._headers,
              'Prefer': 'resolution=merge-duplicates,return=minimal',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 8));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // seeder_sessions
  // ---------------------------------------------------------------------------

  static Future<bool> upsertSession(Map<String, dynamic> payload) async {
    final proxied = await _proxyPost('upsertSession', {'payload': payload});
    if (proxied != null) return proxied;
    try {
      final uri = Uri.parse('$baseUrl/seeder_sessions?on_conflict=id');
      final res = await http
          .post(
            uri,
            headers: {
              ..._headers,
              'Prefer': 'resolution=merge-duplicates,return=minimal',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 6));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> fetchSession(String sessionId) async {
    final proxied = await _proxyGet('action=fetchSession&sessionId=${Uri.encodeComponent(sessionId)}');
    if (proxied is Map<String, dynamic>) return proxied;
    try {
      final uri = Uri.parse(
        '$baseUrl/seeder_sessions?id=eq.${Uri.encodeComponent(sessionId)}&select=*&limit=1',
      );
      final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is List && decoded.isNotEmpty && decoded.first is Map<String, dynamic>) {
        return decoded.first as Map<String, dynamic>;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> fetchUserSessions(String userId) async {
    final proxied = await _proxyGet('action=fetchUserSessions&userId=${Uri.encodeComponent(userId)}');
    if (proxied is List) return proxied.whereType<Map<String, dynamic>>().toList();
    try {
      final uri = Uri.parse(
        '$baseUrl/seeder_sessions?user_id=eq.${Uri.encodeComponent(userId)}&select=*&order=last_active.desc',
      );
      final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is List) {
        return decoded.whereType<Map<String, dynamic>>().toList();
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> revokeSession(String sessionId) async {
    final proxied = await _proxyPost('revokeSession', {'sessionId': sessionId});
    if (proxied != null) return proxied;
    try {
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final uri = Uri.parse(
        '$baseUrl/seeder_sessions?id=eq.${Uri.encodeComponent(sessionId)}',
      );
      final res = await http
          .patch(
            uri,
            headers: {
              ..._headers,
              'Prefer': 'return=minimal',
            },
            body: jsonEncode({
              'status': 'revoked',
              'revoked_at': nowIso,
            }),
          )
          .timeout(const Duration(seconds: 6));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // seeder_device_bindings
  // ---------------------------------------------------------------------------

  static Future<bool> upsertDeviceBinding(Map<String, dynamic> payload) async {
    final body = <String, dynamic>{
      ...payload,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    final proxied = await _proxyPost('upsertDeviceBinding', {'payload': body});
    if (proxied != null) return proxied;
    try {
      final uri = Uri.parse('$baseUrl/seeder_device_bindings?on_conflict=device_id');
      final res = await http
          .post(
            uri,
            headers: {
              ..._headers,
              'Prefer': 'resolution=merge-duplicates,return=minimal',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 6));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> fetchDeviceBinding(String deviceId) async {
    final proxied = await _proxyGet('action=fetchDeviceBinding&deviceId=${Uri.encodeComponent(deviceId)}');
    if (proxied is Map<String, dynamic>) return proxied;
    try {
      final uri = Uri.parse(
        '$baseUrl/seeder_device_bindings?device_id=eq.${Uri.encodeComponent(deviceId)}&select=*&limit=1',
      );
      final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is List && decoded.isNotEmpty && decoded.first is Map<String, dynamic>) {
        return decoded.first as Map<String, dynamic>;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> deactivateDeviceBinding(String deviceId) async {
    final proxied = await _proxyPost('deactivateDeviceBinding', {'deviceId': deviceId});
    if (proxied != null) return proxied;
    try {
      final uri = Uri.parse(
        '$baseUrl/seeder_device_bindings?device_id=eq.${Uri.encodeComponent(deviceId)}',
      );
      final res = await http
          .patch(
            uri,
            headers: {
              ..._headers,
              'Prefer': 'return=minimal',
            },
            body: jsonEncode({
              'active': false,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            }),
          )
          .timeout(const Duration(seconds: 6));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // seeder_login_challenges
  // ---------------------------------------------------------------------------

  static Future<Map<String, dynamic>?> fetchLoginChallenge(String challengeId) async {
    final proxied = await _proxyGet('action=fetchLoginChallenge&challengeId=${Uri.encodeComponent(challengeId)}');
    if (proxied is Map<String, dynamic>) return proxied;
    try {
      final uri = Uri.parse(
        '$baseUrl/seeder_login_challenges?id=eq.${Uri.encodeComponent(challengeId)}&select=*&limit=1',
      );
      final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is List && decoded.isNotEmpty && decoded.first is Map<String, dynamic>) {
        return decoded.first as Map<String, dynamic>;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<List<Map<String, dynamic>>> fetchPendingLoginChallenges(String userId) async {
    final proxied = await _proxyGet('action=fetchPendingLoginChallenges&userId=${Uri.encodeComponent(userId)}');
    if (proxied is List) return proxied.whereType<Map<String, dynamic>>().toList();
    try {
      final uri = Uri.parse(
        '$baseUrl/seeder_login_challenges?user_id=eq.${Uri.encodeComponent(userId)}&status=eq.pending&select=*&order=created_at.desc&limit=10',
      );
      final res = await http.get(uri, headers: _headers).timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300) return const [];
      final decoded = jsonDecode(res.body);
      if (decoded is List) {
        return decoded.whereType<Map<String, dynamic>>().toList();
      }
      return const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> updateLoginChallengeStatus(String challengeId, String status) async {
    final proxied = await _proxyPost('updateLoginChallengeStatus', {
      'challengeId': challengeId,
      'status': status,
    });
    if (proxied != null) return proxied;
    try {
      final uri = Uri.parse(
        '$baseUrl/seeder_login_challenges?id=eq.${Uri.encodeComponent(challengeId)}',
      );
      final res = await http
          .patch(
            uri,
            headers: {
              ..._headers,
              'Prefer': 'return=minimal',
            },
            body: jsonEncode({'status': status}),
          )
          .timeout(const Duration(seconds: 6));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }
}
