import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'cloud_sync_service.dart';
import 'supabase_service.dart';

class LoginChallenge {
  final String docId;
  final String userId;
  final String code;
  final String deviceName;
  final String status;
  final DateTime expiresAt;

  const LoginChallenge({
    required this.docId,
    required this.userId,
    required this.code,
    required this.deviceName,
    required this.status,
    required this.expiresAt,
  });

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  String get formattedCode {
    if (code.length == 6) {
      return '${code.substring(0, 3)}  ${code.substring(3)}';
    }
    return code;
  }
}

class LoginChallengeService {
  static final LoginChallengeService _instance =
      LoginChallengeService._internal();
  factory LoginChallengeService() => _instance;
  LoginChallengeService._internal();

  static const String _firestoreBase =
      'https://firestore.googleapis.com/v1/projects/playmusic-1bcca/databases/(default)/documents';
  static const String _collection = 'seeder_login_challenges';
  static const MethodChannel _platformChannel =
      MethodChannel('com.seeder.seeder_player/updater');

  final Set<String> _handledIds = {};
  final Set<String> _notifiedIds = {};

  String _userKey(CloudUserProfile user) {
    if (user.email != null && user.email!.isNotEmpty) {
      return 'google:${user.email!.trim().toLowerCase()}';
    }
    return 'uid:${user.id}';
  }

  void markHandled(String docId) => _handledIds.add(docId);

  Future<void> triggerNativePushNotification(LoginChallenge challenge) async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (_handledIds.contains(challenge.docId) || _notifiedIds.contains(challenge.docId)) {
      return;
    }
    _notifiedIds.add(challenge.docId);
    try {
      await _platformChannel.invokeMethod('showSecurityCodeNotification', {
        'docId': challenge.docId,
        'code': challenge.code,
        'deviceName': challenge.deviceName,
        'fromPoll': true,
      });
    } catch (_) {}
  }

  Future<void> dismissNativePushNotification(
    String docId, {
    bool markHandledFlag = true,
  }) async {
    if (markHandledFlag) _handledIds.add(docId);
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _platformChannel.invokeMethod('dismissSecurityCodeNotification', {
        'docId': docId,
        'markHandled': markHandledFlag,
      });
    } catch (_) {}
  }

  Future<bool> isChallengeStillPending(String docId) async {
    try {
      final supa = await SupabaseService.fetchLoginChallenge(docId);
      if (supa != null) {
        return (supa['status'] as String?) == 'pending';
      }
      final url = Uri.parse('$_firestoreBase/$_collection/$docId');
      final res = await http.get(url).timeout(const Duration(seconds: 6));
      if (res.statusCode < 200 || res.statusCode >= 300) return false;
      final doc = jsonDecode(res.body) as Map<String, dynamic>;
      final fields = doc['fields'] as Map<String, dynamic>?;
      final status = (fields?['status']?['stringValue'] as String?) ?? '';
      return status == 'pending';
    } catch (_) {
      return true;
    }
  }

  Future<LoginChallenge?> fetchPendingChallenge(CloudUserProfile user) async {
    try {
      final userId = _userKey(user);

      // 1. Supabase-first lookup
      final supaRows = await SupabaseService.fetchPendingLoginChallenges(userId);
      for (final row in supaRows) {
        final docId = (row['id'] as String?) ?? '';
        if (docId.isEmpty || _handledIds.contains(docId)) continue;
        final status = (row['status'] as String?) ?? '';
        if (status != 'pending') continue;
        final expiresStr = (row['expires_at'] as String?) ?? '';
        final expiresAt = DateTime.tryParse(expiresStr)?.toLocal() ??
            DateTime.now().add(const Duration(minutes: 5));
        if (DateTime.now().isAfter(expiresAt)) continue;
        return LoginChallenge(
          docId: docId,
          userId: userId,
          code: (row['code'] as String?) ?? '',
          deviceName: (row['device_name'] as String?) ?? 'Web Browser',
          status: status,
          expiresAt: expiresAt,
        );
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
                  {'collectionId': _collection},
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
          .timeout(const Duration(seconds: 8));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }

      final rows = jsonDecode(response.body) as List<dynamic>;
      LoginChallenge? newest;
      DateTime? newestCreatedAt;
      for (final row in rows) {
        final doc =
            (row as Map<String, dynamic>)['document'] as Map<String, dynamic>?;
        if (doc == null) continue;
        final fields = doc['fields'] as Map<String, dynamic>?;
        if (fields == null) continue;

        final status = (fields['status']?['stringValue'] as String?) ?? '';
        if (status != 'pending') continue;

        final namePath = (doc['name'] as String?) ?? '';
        final docId = namePath.split('/').last;
        if (_handledIds.contains(docId)) continue;

        final code = (fields['code']?['stringValue'] as String?) ?? '';
        final deviceName =
            (fields['deviceName']?['stringValue'] as String?) ?? 'Web Browser';
        final expiresStr = (fields['expiresAt']?['stringValue'] as String?) ?? '';
        final expiresAt = DateTime.tryParse(expiresStr)?.toLocal() ??
            DateTime.now().add(const Duration(minutes: 5));

        if (DateTime.now().isAfter(expiresAt)) continue;

        final createdStr = (fields['createdAt']?['stringValue'] as String?) ?? '';
        final createdAt = DateTime.tryParse(createdStr)?.toUtc() ??
            DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

        if (newest == null ||
            newestCreatedAt == null ||
            createdAt.isAfter(newestCreatedAt)) {
          newestCreatedAt = createdAt;
          newest = LoginChallenge(
            docId: docId,
            userId: userId,
            code: code,
            deviceName: deviceName,
            status: status,
            expiresAt: expiresAt,
          );
        }
      }
      return newest;
    } catch (_) {
      return null;
    }
  }

  Future<bool> respondToChallenge(String docId, {required bool approve}) async {
    try {
      await dismissNativePushNotification(docId, markHandledFlag: true);
      final status = approve ? 'approved' : 'denied';
      final ok = await SupabaseService.updateLoginChallengeStatus(docId, status);
      if (ok) return true;

      const mask = 'updateMask.fieldPaths=status&updateMask.fieldPaths=respondedAt';
      final url = Uri.parse('$_firestoreBase/$_collection/$docId?$mask');
      final res = await http
          .patch(
            url,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'fields': {
                'status': {'stringValue': status},
                'respondedAt': {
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
}
