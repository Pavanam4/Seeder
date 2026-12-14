import 'dart:convert';
import 'package:http/http.dart' as http;
import 'cloud_sync_service.dart';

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

  final Set<String> _handledIds = {};

  String _userKey(CloudUserProfile user) {
    if (user.email != null && user.email!.isNotEmpty) {
      return 'google:${user.email!.trim().toLowerCase()}';
    }
    return 'uid:${user.id}';
  }

  void markHandled(String docId) => _handledIds.add(docId);

  Future<LoginChallenge?> fetchPendingChallenge(CloudUserProfile user) async {
    try {
      final userId = _userKey(user);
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

        return LoginChallenge(
          docId: docId,
          userId: userId,
          code: code,
          deviceName: deviceName,
          status: status,
          expiresAt: expiresAt,
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> respondToChallenge(String docId, {required bool approve}) async {
    try {
      _handledIds.add(docId);
      const mask = 'updateMask.fieldPaths=status&updateMask.fieldPaths=respondedAt';
      final url = Uri.parse('$_firestoreBase/$_collection/$docId?$mask');
      final res = await http
          .patch(
            url,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'fields': {
                'status': {'stringValue': approve ? 'approved' : 'denied'},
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
