import 'dart:convert';
import 'package:http/http.dart' as http;

/// Direct PostgREST client for the Seeder Supabase project (`seeder-music`).
///
/// Used as the primary database for all new reads/writes across `seeder_users`,
/// `seeder_sessions`, `seeder_device_bindings`, and `seeder_login_challenges`.
/// Firebase Firestore is retained only as a one-time legacy read fallback.
class SupabaseService {
  static const String baseUrl = 'https://olpgzrwgelpimbkskosh.supabase.co/rest/v1';
  static const String apiKey = 'sb_publishable_DbOqnKkktGFd7WzIdRBuqw_OAQc9WqZ';

  static Map<String, String> get _headers => const {
        'apikey': apiKey,
        'Content-Type': 'application/json',
      };

  // ---------------------------------------------------------------------------
  // seeder_users
  // ---------------------------------------------------------------------------

  static Future<Map<String, dynamic>?> fetchUser(String userId) async {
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
    try {
      final body = <String, dynamic>{
        'id': userId,
        ...payload,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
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
    try {
      final body = <String, dynamic>{
        ...payload,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      };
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
