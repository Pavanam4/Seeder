import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/playlist.dart';
import '../models/track.dart';
import 'christmas_gift_service.dart';
import 'device_session_service.dart';
import 'download_service.dart';
import 'logout_lock_service.dart';
import 'storage_service.dart';
import 'supabase_service.dart';

class CloudUserProfile {
  final String id;
  final String displayName;
  final String? email;
  final String? phoneNumber;
  final String provider;
  final String? photoUrl;

  const CloudUserProfile({
    required this.id,
    required this.displayName,
    this.email,
    this.phoneNumber,
    required this.provider,
    this.photoUrl,
  });

  factory CloudUserProfile.fromJson(Map<String, dynamic> json) {
    return CloudUserProfile(
      id: (json['id'] ?? '').toString(),
      displayName: (json['displayName'] ?? 'Listener').toString(),
      email: json['email']?.toString(),
      phoneNumber: json['phoneNumber']?.toString(),
      provider: (json['provider'] ?? 'google').toString(),
      photoUrl: json['photoUrl']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'displayName': displayName,
        if (email != null) 'email': email,
        if (phoneNumber != null) 'phoneNumber': phoneNumber,
        'provider': provider,
        if (photoUrl != null) 'photoUrl': photoUrl,
      };
}

class CloudSyncService {
  static const String _firebaseProjectId = 'playmusic-1bcca';
  static const String _firebaseApiKey = 'AIzaSyBiZwzcE6V5HV_GZXX5VU_Vgx4E0kIKnZc';
  static const String _userProfileKey = 'seeder_cloud_user_profile_v1';
  static const String _idTokenKey = 'seeder_cloud_id_token_v1';
  static const String _musicLanguageKey = 'seeder_cloud_music_language_v1';
  static const String _languageSelectedKey = 'seeder_language_selected_v1';
  static const String _guestSkippedKey = 'seeder_guest_skipped_v1';

  static final CloudSyncService _instance = CloudSyncService._internal();
  factory CloudSyncService() => _instance;
  CloudSyncService._internal();

  final GoogleSignIn _googleSignIn = GoogleSignIn(scopes: ['email', 'profile']);
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();
  String? _cachedIdToken;
  final ValueNotifier<CloudUserProfile?> userNotifier = ValueNotifier<CloudUserProfile?>(null);
  final ValueNotifier<bool> isSyncingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String?> lastSyncErrorNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<DateTime?> lastSyncedAtNotifier = ValueNotifier<DateTime?>(null);
  final ValueNotifier<String> musicLanguageNotifier = ValueNotifier<String>('all');
  final ValueNotifier<bool> hasSelectedLanguageNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> hasSkippedLoginNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> needsReauthNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<({MusicTrack track, int positionMs, int updatedAtMs})?> lastPlaybackNotifier =
      ValueNotifier<({MusicTrack track, int positionMs, int updatedAtMs})?>(null);

  bool _initialized = false;
  bool _authListenerAttached = false;
  Future<bool>? _inFlightPlaylistPush;
  Future<String?>? _silentGoogleRefreshInFlight;
  static const String _refreshTokenKey = 'seeder_cloud_refresh_token_v1';

  Future<void> _saveAuthTokens(String? idToken, String? refreshToken) async {
    try {
      if (idToken != null && idToken.isNotEmpty) {
        _cachedIdToken = idToken;
        needsReauthNotifier.value = false;
        await _secureStorage.write(key: _idTokenKey, value: idToken);
      }
      if (refreshToken != null && refreshToken.isNotEmpty) {
        await _secureStorage.write(key: _refreshTokenKey, value: refreshToken);
      }
    } catch (_) {}
  }

  Future<void> _clearAuthTokens() async {
    _cachedIdToken = null;
    needsReauthNotifier.value = false;
    try {
      await _secureStorage.delete(key: _idTokenKey);
      await _secureStorage.delete(key: _refreshTokenKey);
    } catch (_) {}
  }

  /// Returns a valid Firebase ID token, refreshing via secure refresh token or
  /// silent Google Sign-In if needed.
  Future<String?> getValidIdToken() async {
    try {
      final fbUser = FirebaseAuth.instance.currentUser;
      if (fbUser != null) {
        final t = await fbUser.getIdToken();
        if (t != null && t.isNotEmpty) {
          _cachedIdToken = t;
          needsReauthNotifier.value = false;
          return t;
        }
      }
    } catch (e) {
      debugPrint('[AuthToken] fbUser.getIdToken error: $e');
    }

    if (_cachedIdToken != null && _cachedIdToken!.isNotEmpty) {
      if (!_isJwtExpired(_cachedIdToken!)) {
        needsReauthNotifier.value = false;
        return _cachedIdToken;
      }
    }

    try {
      final storedId = await _secureStorage.read(key: _idTokenKey);
      if (storedId != null && storedId.isNotEmpty && !_isJwtExpired(storedId)) {
        _cachedIdToken = storedId;
        needsReauthNotifier.value = false;
        return storedId;
      }
      final refresh = await _secureStorage.read(key: _refreshTokenKey);
      if (refresh != null && refresh.isNotEmpty) {
        final res = await http
            .post(
              Uri.parse('https://securetoken.googleapis.com/v1/token?key=$_firebaseApiKey'),
              headers: const {'Content-Type': 'application/x-www-form-urlencoded'},
              body: 'grant_type=refresh_token&refresh_token=${Uri.encodeComponent(refresh)}',
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final nextId = data['id_token']?.toString();
          final nextRefresh = data['refresh_token']?.toString();
          await _saveAuthTokens(nextId, nextRefresh);
          if (nextId != null && nextId.isNotEmpty) {
            needsReauthNotifier.value = false;
            return nextId;
          }
        } else {
          debugPrint('[AuthToken] refresh_token failed: HTTP ${res.statusCode}');
        }
      }
    } catch (e) {
      debugPrint('[AuthToken] secureStorage/refresh error: $e');
    }

    // Fallback: if user is signed in via Google profile cache without an active
    // FirebaseAuth session (e.g. upgraded from older build), silently restore it.
    if (userNotifier.value?.provider == 'google') {
      final recovered = await _recoverGoogleFirebaseToken();
      if (recovered != null && recovered.isNotEmpty) {
        needsReauthNotifier.value = false;
        return recovered;
      }
    }

    if (userNotifier.value != null) {
      needsReauthNotifier.value = true;
    }
    debugPrint('[AuthToken] No valid ID token available (fbUser=null, provider=${userNotifier.value?.provider})');
    return null;
  }

  Future<String?> _recoverGoogleFirebaseToken() async {
    final existing = _silentGoogleRefreshInFlight;
    if (existing != null) return existing;

    final future = () async {
      try {
        final googleUser = await _googleSignIn.signInSilently();
        if (googleUser == null) {
          debugPrint('[AuthToken] signInSilently returned null');
          return null;
        }
        final googleAuth = await googleUser.authentication;
        if (googleAuth.idToken == null && googleAuth.accessToken == null) {
          debugPrint('[AuthToken] signInSilently had no tokens');
          return null;
        }
        final credential = GoogleAuthProvider.credential(
          accessToken: googleAuth.accessToken,
          idToken: googleAuth.idToken,
        );
        final userCred = await FirebaseAuth.instance.signInWithCredential(credential);
        final t = await userCred.user?.getIdToken();
        if (t != null && t.isNotEmpty) {
          await _saveAuthTokens(t, null);
          debugPrint('[AuthToken] Recovered Firebase ID token via silent Google sign-in');
          return t;
        }
      } catch (e) {
        debugPrint('[AuthToken] _recoverGoogleFirebaseToken error: $e');
      }
      return null;
    }();

    _silentGoogleRefreshInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_silentGoogleRefreshInFlight, future)) {
        _silentGoogleRefreshInFlight = null;
      }
    }
  }

  static bool _isJwtExpired(String jwt) {
    try {
      final parts = jwt.split('.');
      if (parts.length != 3) return true;
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized))) as Map<String, dynamic>;
      final exp = (payload['exp'] as num?)?.toInt() ?? 0;
      return DateTime.now().millisecondsSinceEpoch ~/ 1000 >= exp - 60;
    } catch (_) {
      return true;
    }
  }

  Uri _userDocUri(String userId, {List<String>? updateFields}) {
    final encodedId = Uri.encodeComponent(userId);
    final base =
        'https://firestore.googleapis.com/v1/projects/$_firebaseProjectId/databases/(default)/documents/users/$encodedId';
    if (updateFields != null && updateFields.isNotEmpty) {
      final mask = updateFields.map((f) => 'updateMask.fieldPaths=${Uri.encodeQueryComponent(f)}').join('&');
      return Uri.parse('$base?$mask');
    }
    return Uri.parse(base);
  }

  Future<Map<String, String>> _firestoreHeaders() async {
    final headers = <String, String>{'Content-Type': 'application/json'};
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken() ?? _cachedIdToken;
      if (idToken != null && idToken.isNotEmpty) {
        headers['Authorization'] = 'Bearer $idToken';
      }
    } catch (_) {
      if (_cachedIdToken != null && _cachedIdToken!.isNotEmpty) {
        headers['Authorization'] = 'Bearer $_cachedIdToken';
      }
    }
    return headers;
  }

  CloudUserProfile _formatFirebaseUser(User user) {
    final isGoogle = user.providerData.any((p) => p.providerId == 'google.com');
    final isPhone = user.providerData.any((p) => p.providerId == 'phone') ||
        (user.phoneNumber != null && user.phoneNumber!.isNotEmpty);

    // Canonical user ID matching web app formatFirebaseUser()
    final canonicalId = (user.email != null && user.email!.isNotEmpty)
        ? 'google:${user.email!.toLowerCase()}'
        : (user.phoneNumber != null && user.phoneNumber!.isNotEmpty)
            ? 'phone:${user.phoneNumber}'
            : user.uid;

    final fallbackName = (user.phoneNumber != null && user.phoneNumber!.length >= 4)
        ? 'Listener ${user.phoneNumber!.substring(user.phoneNumber!.length - 4)}'
        : (user.email?.split('@').first ?? 'Listener');

    return CloudUserProfile(
      id: canonicalId,
      displayName: (user.displayName != null && user.displayName!.trim().isNotEmpty)
          ? user.displayName!.trim()
          : fallbackName,
      email: user.email,
      phoneNumber: user.phoneNumber,
      provider: isGoogle ? 'google' : isPhone ? 'phone' : 'email',
      photoUrl: user.photoURL,
    );
  }

  Future<void> init() async {
    if (_initialized) return;

    CloudUserProfile? restoredUser;
    SharedPreferences? prefs;

    // 1. Always restore locally persisted session FIRST so Firebase hiccups never log the user out
    try {
      prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      _initialized = true;

      hasSkippedLoginNotifier.value = prefs.getBool(_guestSkippedKey) ?? false;
      hasSelectedLanguageNotifier.value = prefs.getBool(_languageSelectedKey) ?? false;
      _cachedIdToken = await _secureStorage.read(key: _idTokenKey);
      // One-time migration from plaintext SharedPreferences to encrypted FlutterSecureStorage
      final legacyIdToken = prefs.getString(_idTokenKey);
      final legacyRefreshToken = prefs.getString(_refreshTokenKey);
      if ((legacyIdToken != null && legacyIdToken.isNotEmpty) ||
          (legacyRefreshToken != null && legacyRefreshToken.isNotEmpty)) {
        await _saveAuthTokens(
          _cachedIdToken ?? legacyIdToken,
          legacyRefreshToken,
        );
        await prefs.remove(_idTokenKey);
        await prefs.remove(_refreshTokenKey);
      }

      final savedLang = prefs.getString(_musicLanguageKey);
      if (savedLang != null && savedLang.isNotEmpty) {
        musicLanguageNotifier.value = savedLang;
      }

      final rawUser = prefs.getString(_userProfileKey);
      if (rawUser != null && rawUser.isNotEmpty) {
        final decoded = jsonDecode(rawUser) as Map<String, dynamic>;
        final user = CloudUserProfile.fromJson(decoded);
        if (user.id.isNotEmpty) {
          restoredUser = user;
          userNotifier.value = user;
          hasSkippedLoginNotifier.value = true;
        }
      }
    } catch (_) {}

    // 2. Check FirebaseAuth in its own try/catch (never clears a locally persisted session)
    try {
      final fbUser = FirebaseAuth.instance.currentUser;
      if (fbUser != null) {
        final profile = _formatFirebaseUser(fbUser);
        restoredUser = profile;
        userNotifier.value = profile;
        hasSkippedLoginNotifier.value = true;
        if (prefs != null) {
          await prefs.setString(_userProfileKey, jsonEncode(profile.toJson()));
          await prefs.setBool(_guestSkippedKey, true);
        }
      }

      // Listen for FirebaseAuth session restoration after cold start without ever
      // wiping userNotifier on transient null emissions (only explicit signOut clears it).
      if (!_authListenerAttached) {
        _authListenerAttached = true;
        FirebaseAuth.instance.authStateChanges().listen((User? user) async {
          if (user != null) {
            final profile = _formatFirebaseUser(user);
            final changed = userNotifier.value?.id != profile.id;
            userNotifier.value = profile;
            hasSkippedLoginNotifier.value = true;
            try {
              final p = await SharedPreferences.getInstance();
              await p.setString(_userProfileKey, jsonEncode(profile.toJson()));
              await p.setBool(_guestSkippedKey, true);
            } catch (_) {}
            if (changed) {
              await StorageService().reloadForActiveUser();
              await DownloadService().reloadForActiveUser();
              await ChristmasGiftService().reloadForActiveUser();
              DeviceSessionService().registerCurrentSession(profile);
              pullFromCloud(profile.id);
            }
          }
        });
      }
    } catch (_) {}

    // 3. Fallback: recover Google session silently if nothing was restored yet
    if (restoredUser == null) {
      try {
        final googleUser = await _googleSignIn.signInSilently();
        if (googleUser != null) {
          final fallbackProfile = CloudUserProfile(
            id: 'google:${googleUser.email.toLowerCase()}',
            displayName: (googleUser.displayName != null && googleUser.displayName!.trim().isNotEmpty)
                ? googleUser.displayName!.trim()
                : googleUser.email.split('@').first,
            email: googleUser.email,
            provider: 'google',
            photoUrl: googleUser.photoUrl,
          );
          restoredUser = fallbackProfile;
          userNotifier.value = fallbackProfile;
          hasSkippedLoginNotifier.value = true;
          if (prefs != null) {
            await prefs.setString(_userProfileKey, jsonEncode(fallbackProfile.toJson()));
            await prefs.setBool(_guestSkippedKey, true);
          }
        }
      } catch (_) {}
    }

    // 4. Fallback: recover persistent hardware device binding ONLY when backed by
    //    an existing Firebase session or stored secure token proof (prevents hw_id spoofing).
    if (restoredUser == null) {
      try {
        final hasAuthProof = FirebaseAuth.instance.currentUser != null ||
            (_cachedIdToken != null && _cachedIdToken!.isNotEmpty) ||
            ((await _secureStorage.read(key: _refreshTokenKey))?.isNotEmpty == true);
        final binding = hasAuthProof
            ? await DeviceSessionService().restorePersistentDeviceBinding()
            : null;
        if (binding != null) {
          restoredUser = binding.profile;
          userNotifier.value = binding.profile;
          hasSkippedLoginNotifier.value = true;
          hasSelectedLanguageNotifier.value = true;
          if (prefs != null) {
            await prefs.setString(_userProfileKey, jsonEncode(binding.profile.toJson()));
            await prefs.setBool(_guestSkippedKey, true);
            await prefs.setBool(_languageSelectedKey, true);
          }
          if (binding.logoutKeyHash != null && binding.logoutKeyHash!.isNotEmpty) {
            await LogoutLockService().restoreHash(binding.profile.id, binding.logoutKeyHash!);
          }
          await StorageService().saveUserId(binding.profile.id);
          await StorageService().reloadForActiveUser();
          await DownloadService().reloadForActiveUser();
          await ChristmasGiftService().reloadForActiveUser();
          DeviceSessionService().registerCurrentSession(binding.profile);
        }
      } catch (_) {}
    }

    if (restoredUser != null) {
      DeviceSessionService().registerCurrentSession(restoredUser);
      pullFromCloud(restoredUser.id);
    }
  }

  Future<void> continueAsGuest() async {
    hasSkippedLoginNotifier.value = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_guestSkippedKey, true);
    } catch (_) {}
  }

  Future<void> markLanguageSelected() async {
    hasSelectedLanguageNotifier.value = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_languageSelectedKey, true);
    } catch (_) {}
  }

  Future<void> saveMusicLanguage(String lang) async {
    musicLanguageNotifier.value = lang;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_musicLanguageKey, lang);
    } catch (_) {}
    if (userNotifier.value != null) {
      await pushToCloud(musicLanguage: lang);
    }
  }

  static const String _noInternetMsg =
      'No internet connection. Please check your Wi-Fi or mobile data and try again.';

  Future<bool> _hasInternetConnection() async {
    try {
      final result = await InternetAddress.lookup('clients3.google.com')
          .timeout(const Duration(seconds: 3));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } on SocketException {
      return false;
    } on TimeoutException {
      return false;
    } catch (_) {
      return false;
    }
  }

  String _friendlyAuthError(Object error, {bool isGoogle = false}) {
    if (error is SocketException ||
        error is TimeoutException ||
        error is HandshakeException ||
        error is http.ClientException) {
      return _noInternetMsg;
    }

    if (error is PlatformException) {
      final code = error.code.toLowerCase();
      final msg = (error.message ?? '').toLowerCase();
      final combined = '$code $msg';
      if (combined.contains('network') ||
          combined.contains('apiexception: 7') ||
          combined.contains('timeout') ||
          combined.contains('socket') ||
          combined.contains('unable to resolve') ||
          combined.contains('failed host lookup') ||
          combined.contains('unavailable') ||
          combined.contains('offline')) {
        return _noInternetMsg;
      }
      if (combined.contains('cancel')) {
        return 'Google sign-in was cancelled.';
      }
      return isGoogle
          ? 'Google Sign-In could not be completed right now. Please try again.'
          : 'Sign in failed. Please try again.';
    }

    if (error is FirebaseAuthException) {
      final code = error.code.toLowerCase();
      final msg = (error.message ?? '').toLowerCase();
      if (code.contains('network') ||
          code.contains('timeout') ||
          code.contains('unavailable') ||
          msg.contains('network') ||
          msg.contains('timeout') ||
          msg.contains('unreachable')) {
        return _noInternetMsg;
      }
      switch (code) {
        case 'user-disabled':
          return 'This account has been disabled.';
        case 'invalid-email':
          return 'Please enter a valid email address.';
        case 'wrong-password':
        case 'invalid-credential':
        case 'user-not-found':
          return 'Incorrect email or password.';
        case 'email-already-in-use':
          return 'An account with this email already exists. Try Sign In.';
        case 'weak-password':
          return 'Password is too weak. Use at least 6 characters.';
        case 'too-many-requests':
          return 'Too many attempts. Please wait a moment and try again.';
        case 'user-cancelled':
        case 'canceled':
        case 'cancelled':
          return 'Google sign-in was cancelled.';
        default:
          return isGoogle
              ? 'Google Sign-In could not be completed right now. Please try again.'
              : 'Sign in failed. Please try again.';
      }
    }

    final raw = error.toString().toLowerCase();
    if (raw.contains('socketexception') ||
        raw.contains('failed host lookup') ||
        raw.contains('clientexception') ||
        raw.contains('timeoutexception') ||
        raw.contains('network_error') ||
        raw.contains('network-request-failed') ||
        raw.contains('network is unreachable') ||
        raw.contains('connection refused') ||
        raw.contains('connection reset') ||
        raw.contains('connection closed') ||
        raw.contains('handshakeexception') ||
        raw.contains('apiexception: 7') ||
        raw.contains('unable to resolve host') ||
        raw.contains('no address associated with hostname') ||
        raw.contains('software caused connection abort')) {
      return _noInternetMsg;
    }

    if (raw.contains('invalid_login_credentials') ||
        raw.contains('invalid_password') ||
        raw.contains('email_not_found')) {
      return 'Incorrect email or password.';
    }
    if (raw.contains('email_exists')) {
      return 'An account with this email already exists. Try Sign In.';
    }
    if (raw.contains('invalid_email')) {
      return 'Please enter a valid email address.';
    }
    if (raw.contains('weak_password')) {
      return 'Password is too weak. Use at least 6 characters.';
    }
    if (raw.contains('user_disabled')) {
      return 'This account has been disabled.';
    }
    if (raw.contains('too_many_attempts') || raw.contains('exceed_limit')) {
      return 'Too many attempts. Please wait a moment and try again.';
    }
    if (raw.contains('missing_email') || raw.contains('missing_password')) {
      return 'Please enter your email and password.';
    }
    if (raw.contains('operation_not_allowed')) {
      return 'Email sign-in is currently unavailable.';
    }
    if (raw.contains('cancel')) {
      return isGoogle ? 'Google sign-in was cancelled.' : 'Sign in was cancelled.';
    }

    return isGoogle
        ? 'Google Sign-In could not be completed right now. Please try again.'
        : 'Something went wrong. Please try again.';
  }

  /// Real Google Sign-In via google_sign_in + FirebaseAuth
  Future<({bool success, String? error})> signInWithGoogle() async {
    if (!await _hasInternetConnection()) {
      return (success: false, error: _noInternetMsg);
    }

    try {
      final googleUser = await _googleSignIn.signIn();
      if (googleUser == null) {
        return (success: false, error: 'Google sign-in was cancelled.');
      }

      final googleAuth = await googleUser.authentication;
      if (googleAuth.idToken == null && googleAuth.accessToken == null) {
        return (success: false, error: 'Google Sign-In could not be completed right now. Please try again.');
      }

      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      final userCred = await FirebaseAuth.instance.signInWithCredential(credential);
      final fbUser = userCred.user;
      if (fbUser == null) {
        return (success: false, error: 'Google Sign-In could not be completed right now. Please try again.');
      }

      try {
        await _saveAuthTokens(await fbUser.getIdToken(), null);
      } catch (_) {}

      final profile = _formatFirebaseUser(fbUser);
      return _completeSignIn(profile);
    } on PlatformException catch (e) {
      final friendly = _friendlyAuthError(e, isGoogle: true);
      if (friendly == _noInternetMsg || friendly == 'Google sign-in was cancelled.') {
        return (success: false, error: friendly);
      }

      final msg = '${e.code} ${e.message ?? ''}';
      if (msg.contains('10') || msg.contains('DEVELOPER_ERROR') || msg.contains('sign_in_failed')) {
        // Fallback to Firebase Auth Web OAuth (now works with Android App ID from google-services.json)
        try {
          final provider = GoogleAuthProvider()
            ..addScope('email')
            ..addScope('profile')
            ..setCustomParameters({'prompt': 'select_account'});
          final userCred = await FirebaseAuth.instance.signInWithProvider(provider);
          final fbUser = userCred.user;
          if (fbUser == null) {
            return (success: false, error: 'Google Sign-In could not be completed right now. Please try again.');
          }
          final profile = _formatFirebaseUser(fbUser);
          return _completeSignIn(profile);
        } catch (fbErr) {
          return (success: false, error: _friendlyAuthError(fbErr, isGoogle: true));
        }
      }
      return (success: false, error: friendly);
    } on FirebaseAuthException catch (e) {
      return (success: false, error: _friendlyAuthError(e, isGoogle: true));
    } catch (e) {
      return (success: false, error: _friendlyAuthError(e, isGoogle: true));
    }
  }

  /// Real Firebase Email + Password Sign-In / Sign-Up via Firebase Auth REST API
  /// (Works with the same playmusic-1bcca Firebase users without needing an Android App ID)
  CloudUserProfile? _pendingEmailProfile;
  String? _pendingIdToken;

  Future<({bool success, String? error, bool requiresVerification})> signInWithEmailPassword(
    String rawEmail,
    String password, {
    bool isSignUp = false,
    String? displayName,
  }) async {
    final email = rawEmail.trim().toLowerCase();
    if (!email.contains('@') || !email.contains('.')) {
      return (success: false, error: 'Please enter a valid email address.', requiresVerification: false);
    }
    if (password.length < 6) {
      return (success: false, error: 'Password must be at least 6 characters.', requiresVerification: false);
    }

    if (!await _hasInternetConnection()) {
      return (success: false, error: _noInternetMsg, requiresVerification: false);
    }

    try {
      final endpoint = isSignUp ? 'accounts:signUp' : 'accounts:signInWithPassword';
      final res = await http
          .post(
            Uri.parse('https://identitytoolkit.googleapis.com/v1/$endpoint?key=$_firebaseApiKey'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email,
              'password': password,
              'returnSecureToken': true,
            }),
          )
          .timeout(const Duration(seconds: 10));

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      if (res.statusCode != 200) {
        final errMsg = (data['error']?['message'] ?? '').toString();
        return (success: false, error: _friendlyAuthError(errMsg), requiresVerification: false);
      }

      final idToken = data['idToken']?.toString();
      final refreshToken = data['refreshToken']?.toString();
      await _saveAuthTokens(idToken, refreshToken);

      if (isSignUp && displayName != null && displayName.trim().isNotEmpty && idToken != null) {
        http.post(
          Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:update?key=$_firebaseApiKey'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'idToken': idToken, 'displayName': displayName.trim()}),
        ).catchError((_) => http.Response('', 500));
      }

      final resolvedName = (displayName != null && displayName.trim().isNotEmpty)
          ? displayName.trim()
          : (data['displayName']?.toString().trim().isNotEmpty == true)
              ? data['displayName'].toString().trim()
              : email.split('@').first;

      final profile = CloudUserProfile(
        id: 'google:$email',
        displayName: resolvedName,
        email: email,
        provider: 'email',
      );

      // Check real emailVerified state via Identity Toolkit REST API before completing sign-in
      bool emailVerified = !isSignUp;
      if (!isSignUp && idToken != null && idToken.isNotEmpty) {
        emailVerified = await _lookupEmailVerified(idToken);
      }

      if (!emailVerified && idToken != null && idToken.isNotEmpty) {
        _pendingEmailProfile = profile;
        _pendingIdToken = idToken;
        return (success: true, error: null, requiresVerification: true);
      }

      final completed = await _completeSignIn(profile);
      return (success: completed.success, error: completed.error, requiresVerification: false);
    } catch (e) {
      return (success: false, error: _friendlyAuthError(e), requiresVerification: false);
    }
  }

  Future<bool> _lookupEmailVerified(String idToken) async {
    try {
      final res = await http
          .post(
            Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=$_firebaseApiKey'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'idToken': idToken}),
          )
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return false;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final users = data['users'] as List<dynamic>?;
      if (users == null || users.isEmpty) return false;
      return (users.first as Map<String, dynamic>)['emailVerified'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> sendPendingEmailVerification() async {
    final token = _pendingIdToken ?? _cachedIdToken;
    if (token == null || token.isEmpty) return false;
    try {
      final res = await http
          .post(
            Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$_firebaseApiKey'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'requestType': 'VERIFY_EMAIL',
              'idToken': token,
              'continueUrl': 'https://seeder-07.vercel.app',
            }),
          )
          .timeout(const Duration(seconds: 10));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<bool> confirmPendingEmailVerification() async {
    final token = _pendingIdToken ?? _cachedIdToken;
    final profile = _pendingEmailProfile;
    if (token == null || token.isEmpty || profile == null) return false;
    final verified = await _lookupEmailVerified(token);
    if (!verified) return false;
    _pendingEmailProfile = null;
    _pendingIdToken = null;
    await _completeSignIn(profile);
    return true;
  }

  void clearPendingEmailVerification() {
    _pendingEmailProfile = null;
    _pendingIdToken = null;
  }

  /// Verifies an Email/Password account's password via Firebase IdentityToolkit
  /// for the protected User Security vault gate.
  Future<bool> verifyEmailPassword(String email, String password) async {
    final cleanEmail = email.trim().toLowerCase();
    if (cleanEmail.isEmpty || password.isEmpty) return false;
    try {
      final res = await http
          .post(
            Uri.parse(
              'https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$_firebaseApiKey',
            ),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': cleanEmail,
              'password': password,
              'returnSecureToken': false,
            }),
          )
          .timeout(const Duration(seconds: 8));
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static const MethodChannel _updaterChannel = MethodChannel('com.seeder.seeder_player/updater');

  /// Opens the user's installed email client (Gmail / default mail app).
  Future<bool> openEmailApp() async {
    try {
      final res = await _updaterChannel.invokeMethod<bool>('openEmailApp');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  /// Send Firebase Password Reset email via REST API
  Future<({bool success, String? error})> sendPasswordReset(String rawEmail) async {
    final email = rawEmail.trim().toLowerCase();
    if (!email.contains('@') || !email.contains('.')) {
      return (success: false, error: 'Please enter a valid email address.');
    }
    if (!await _hasInternetConnection()) {
      return (success: false, error: _noInternetMsg);
    }
    try {
      Future<http.Response> postReset({required bool includeContinueUrl}) {
        final payload = <String, dynamic>{
          'requestType': 'PASSWORD_RESET',
          'email': email,
          if (includeContinueUrl) 'continueUrl': 'https://seeder-07.vercel.app',
        };
        return http
            .post(
              Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=$_firebaseApiKey'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(payload),
            )
            .timeout(const Duration(seconds: 10));
      }

      var res = await postReset(includeContinueUrl: true);
      if (res.statusCode != 200) {
        final firstErr = ((jsonDecode(res.body) as Map<String, dynamic>)['error']?['message'] ?? '').toString();
        if (firstErr.contains('UNAUTHORIZED_DOMAIN') || firstErr.contains('INVALID_CONTINUE_URI')) {
          res = await postReset(includeContinueUrl: false);
        }
      }

      if (res.statusCode == 200) {
        return (success: true, error: null);
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final errMsg = (data['error']?['message'] ?? '').toString();
      if (errMsg.contains('EMAIL_NOT_FOUND')) {
        return (success: false, error: 'No account found with this email address.');
      }
      if (errMsg.contains('RESET_PASSWORD_EXCEED_LIMIT') || errMsg.contains('TOO_MANY_ATTEMPTS')) {
        return (success: false, error: 'Too many reset requests. Please wait a few minutes and try again.');
      }
      final friendly = _friendlyAuthError(errMsg);
      return (
        success: false,
        error: friendly == 'Something went wrong. Please try again.'
            ? 'Could not send password reset email. Please check your email and try again.'
            : friendly,
      );
    } catch (e) {
      return (success: false, error: _friendlyAuthError(e));
    }
  }

  /// Change password cleanly for signed-in email/password users via Firebase REST API
  Future<({bool success, String? error})> changeEmailPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final email = (userNotifier.value?.email ?? '').trim().toLowerCase();
    if (email.isEmpty) {
      return (success: false, error: 'No signed-in email account found.');
    }
    if (newPassword.length < 6) {
      return (success: false, error: 'New password must be at least 6 characters.');
    }
    if (!await _hasInternetConnection()) {
      return (success: false, error: _noInternetMsg);
    }

    try {
      final signInRes = await http
          .post(
            Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=$_firebaseApiKey'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'email': email,
              'password': currentPassword,
              'returnSecureToken': true,
            }),
          )
          .timeout(const Duration(seconds: 10));

      final signInData = jsonDecode(signInRes.body) as Map<String, dynamic>;
      if (signInRes.statusCode != 200) {
        final errMsg = (signInData['error']?['message'] ?? '').toString();
        if (errMsg.contains('INVALID_PASSWORD') || errMsg.contains('INVALID_LOGIN_CREDENTIALS')) {
          return (success: false, error: 'Current password is incorrect.');
        }
        return (success: false, error: _friendlyAuthError(errMsg));
      }

      final freshToken = signInData['idToken']?.toString();
      if (freshToken == null || freshToken.isEmpty) {
        return (success: false, error: 'Could not verify current session.');
      }

      final updateRes = await http
          .post(
            Uri.parse('https://identitytoolkit.googleapis.com/v1/accounts:update?key=$_firebaseApiKey'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'idToken': freshToken,
              'password': newPassword,
              'returnSecureToken': true,
            }),
          )
          .timeout(const Duration(seconds: 10));

      final updateData = jsonDecode(updateRes.body) as Map<String, dynamic>;
      if (updateRes.statusCode != 200) {
        final errMsg = (updateData['error']?['message'] ?? '').toString();
        return (success: false, error: _friendlyAuthError(errMsg));
      }

      final nextToken = updateData['idToken']?.toString();
      final nextRefresh = updateData['refreshToken']?.toString();
      await _saveAuthTokens(nextToken, nextRefresh);
      return (success: true, error: null);
    } catch (e) {
      return (success: false, error: _friendlyAuthError(e));
    }
  }

  Future<({bool success, String? error})> _completeSignIn(CloudUserProfile profile) async {
    userNotifier.value = profile;
    hasSkippedLoginNotifier.value = true;
    // Persist profile immediately before any secondary reload so it is guaranteed on disk
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_userProfileKey, jsonEncode(profile.toJson()));
      await prefs.setBool(_guestSkippedKey, true);
      await StorageService().saveUserId(profile.id);
    } catch (_) {}
    try {
      await StorageService().reloadForActiveUser();
      await DownloadService().reloadForActiveUser();
      await ChristmasGiftService().reloadForActiveUser();
    } catch (_) {}

    try {
      final hash = await LogoutLockService().getStoredHash(profile.id);
      DeviceSessionService().savePersistentDeviceBinding(profile, logoutKeyHash: hash);
      DeviceSessionService().registerCurrentSession(profile);
    } catch (_) {}

    final pulled = await pullFromCloud(profile.id);
    if (!pulled) {
      final storage = StorageService();
      final playlists = await storage.getPlaylists();
      final liked = await storage.getLikedTracks();
      final recent = await storage.getRecentTracks();
      await pushToCloud(
        profile: profile,
        playlists: playlists,
        likedTracks: liked,
        recentTracks: recent,
        musicLanguage: musicLanguageNotifier.value,
      );
    }
    return (success: true, error: null);
  }

  Future<void> signOut() async {
    final prevUser = userNotifier.value;
    final prevUid = prevUser?.id;
    if (prevUser != null) {
      await DeviceSessionService().revokeCurrentSession(prevUser);
    }
    await DeviceSessionService().clearPersistentDeviceBinding();
    userNotifier.value = null;
    hasSkippedLoginNotifier.value = false;
    hasSelectedLanguageNotifier.value = false;
    lastPlaybackNotifier.value = null;
    _cachedIdToken = null;
    await _clearAuthTokens();
    lastSyncedAtNotifier.value = null;
    lastSyncErrorNotifier.value = null;
    try {
      await _googleSignIn.signOut();
    } catch (_) {}
    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {}
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_userProfileKey);
      await prefs.remove(_idTokenKey);
      await prefs.remove(_refreshTokenKey);
      await prefs.remove('seeder_last_playback_v1');
      if (prevUid != null && prevUid.isNotEmpty) {
        final safe = prevUid.replaceAll(RegExp(r'[^a-zA-Z0-9_@.-]'), '_');
        await prefs.remove('seeder_last_playback_$safe');
      }
      await prefs.setBool(_guestSkippedKey, false);
      await prefs.setBool(_languageSelectedKey, false);
    } catch (_) {}
    await StorageService().reloadForActiveUser();
    await DownloadService().reloadForActiveUser();
    await ChristmasGiftService().reloadForActiveUser();
  }

  Future<bool> pullFromCloud([String? overrideUserId]) async {
    final userId = overrideUserId ?? userNotifier.value?.id;
    if (userId == null || userId.isEmpty) return false;

    final pendingPush = _inFlightPlaylistPush;
    if (pendingPush != null) {
      try {
        await pendingPush;
      } catch (_) {}
    }

    isSyncingNotifier.value = true;
    lastSyncErrorNotifier.value = null;

    try {
      Map<String, dynamic>? decoded;
      var migratedFromFirestore = false;

      // 1. Supabase-first read (never fall back to stale Firestore on transient errors!)
      var supaResult = await SupabaseService.fetchUserResult(userId);
      var supaRow = supaResult.data;
      if (supaResult.reachedCloud && supaRow == null) {
        final fbUid = FirebaseAuth.instance.currentUser?.uid;
        if (fbUid != null && fbUid.isNotEmpty && fbUid != userId) {
          final altResult = await SupabaseService.fetchUserResult(fbUid);
          if (altResult.reachedCloud) {
            supaRow = altResult.data;
          }
        }
      }

      if (!supaResult.reachedCloud) {
        lastSyncErrorNotifier.value = 'Cloud sync unavailable';
        isSyncingNotifier.value = false;
        return false;
      }

      if (supaRow != null) {
        decoded = <String, dynamic>{
          if (supaRow['profile'] is Map<String, dynamic>) 'profile': supaRow['profile'],
          if (supaRow['playlists'] is List) 'playlists': supaRow['playlists'],
          if (supaRow['liked_tracks'] is List) 'likedTracks': supaRow['liked_tracks'],
          if (supaRow['recent_tracks'] is List) 'recentTracks': supaRow['recent_tracks'],
          if (supaRow['music_language'] is String) 'musicLanguage': supaRow['music_language'],
          if (supaRow['playback_session'] is Map<String, dynamic>)
            'playbackSession': supaRow['playback_session'],
        };
      } else {
        // 2. One-time legacy Firestore fallback for pre-migration users
        final headers = await _firestoreHeaders();
        var res = await http
            .get(_userDocUri(userId), headers: headers)
            .timeout(const Duration(seconds: 8));

        // If cached token expired (401/403), retry without stale Authorization header
        if ((res.statusCode == 401 || res.statusCode == 403) && headers.containsKey('Authorization')) {
          res = await http
              .get(_userDocUri(userId), headers: const {'Content-Type': 'application/json'})
              .timeout(const Duration(seconds: 8));
        }

        // Fallback: check FirebaseAuth uid doc if canonical google:<email> doc wasn't found
        if (res.statusCode == 404) {
          final fbUid = FirebaseAuth.instance.currentUser?.uid;
          if (fbUid != null && fbUid.isNotEmpty && fbUid != userId) {
            final uidRes = await http
                .get(_userDocUri(fbUid), headers: headers)
                .timeout(const Duration(seconds: 8));
            if (uidRes.statusCode == 200) {
              res = uidRes;
            }
          }
        }

        if (res.statusCode == 404) {
          isSyncingNotifier.value = false;
          return false;
        }
        if (res.statusCode != 200) {
          lastSyncErrorNotifier.value = 'Cloud sync returned ${res.statusCode}';
          isSyncingNotifier.value = false;
          return false;
        }

        final doc = jsonDecode(res.body) as Map<String, dynamic>;
        final fields = doc['fields'] as Map<String, dynamic>? ?? {};
        decoded = <String, dynamic>{};
        fields.forEach((k, v) {
          decoded![k] = _fromFirestoreValue(v);
        });
        migratedFromFirestore = true;
      }

      if (migratedFromFirestore) {
        unawaited(
          SupabaseService.upsertUser(userId, <String, dynamic>{
            if (decoded['profile'] is Map<String, dynamic>) 'profile': decoded['profile'],
            if (decoded['playlists'] is List) 'playlists': decoded['playlists'],
            if (decoded['likedTracks'] is List) 'liked_tracks': decoded['likedTracks'],
            if (decoded['recentTracks'] is List) 'recent_tracks': decoded['recentTracks'],
            if (decoded['musicLanguage'] is String) 'music_language': decoded['musicLanguage'],
            if (decoded['playbackSession'] is Map<String, dynamic>)
              'playback_session': decoded['playbackSession'],
          }),
        );
      }

      final storage = StorageService();

      if (decoded['profile'] is Map<String, dynamic>) {
        final cloudProfile = CloudUserProfile.fromJson(decoded['profile'] as Map<String, dynamic>);
        if (cloudProfile.id.isNotEmpty) {
          userNotifier.value = cloudProfile;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_userProfileKey, jsonEncode(cloudProfile.toJson()));
        }
      }

      final localPlaylists = await storage.getPlaylists();
      final pendingDeletedIds = await storage.getPendingDeletedPlaylistIds();
      final knownCloudIds = await storage.getKnownCloudPlaylistIds();
      final cloudPlaylistsRaw = decoded['playlists'] as List<dynamic>? ?? [];
      final cloudPlaylists = cloudPlaylistsRaw
          .whereType<Map<String, dynamic>>()
          .map(Playlist.fromJson)
          .toList();

      // Strip playlists deleted locally while offline/in-flight so they never resurrect
      final filteredCloudPlaylists = cloudPlaylists
          .where((p) => !pendingDeletedIds.contains(p.id))
          .toList();
      final strippedDeletedFromCloud = filteredCloudPlaylists.length != cloudPlaylists.length;

      final mergedPlaylists = <Playlist>[...filteredCloudPlaylists];
      final localOnlyPlaylists = <Playlist>[];
      for (final local in localPlaylists) {
        if (pendingDeletedIds.contains(local.id)) continue;
        final existsInCloud = mergedPlaylists.any((c) => c.id == local.id);
        if (existsInCloud) continue;
        // If this playlist previously existed in Cloud, another device deleted it — do not resurrect!
        if (knownCloudIds.contains(local.id)) continue;
        // Guard against duplicate name collision on genuinely new unsynced playlists
        if (mergedPlaylists.any((c) => c.name.toLowerCase() == local.name.toLowerCase())) {
          continue;
        }
        mergedPlaylists.add(local);
        localOnlyPlaylists.add(local);
      }
      await storage.savePlaylistsLocalOnly(mergedPlaylists);
      await storage.saveKnownCloudPlaylistIds(filteredCloudPlaylists.map((p) => p.id));
      debugPrint('[PlaylistSync] pullFromCloud user=$userId cloud=${cloudPlaylists.length} pendingDel=${pendingDeletedIds.length} local=${localPlaylists.length} merged=${mergedPlaylists.length}');

      final localLikes = await storage.getLikedTracks();
      final cloudLikesRaw = decoded['likedTracks'] as List<dynamic>? ?? [];
      final cloudLikes = cloudLikesRaw
          .whereType<Map<String, dynamic>>()
          .map(MusicTrack.fromJson)
          .toList();

      final mergedLikes = <MusicTrack>[...cloudLikes];
      for (final local in localLikes) {
        if (!mergedLikes.any((c) => c.id == local.id)) {
          mergedLikes.add(local);
        }
      }
      await storage.saveLikedTracksLocalOnly(mergedLikes);

      final localRecent = await storage.getRecentTracks();
      final cloudRecentRaw = decoded['recentTracks'] as List<dynamic>? ?? [];
      final cloudRecent = cloudRecentRaw
          .whereType<Map<String, dynamic>>()
          .map(MusicTrack.fromJson)
          .toList();

      final mergedRecent = <MusicTrack>[...cloudRecent];
      for (final local in localRecent) {
        if (!mergedRecent.any((c) => c.id == local.id)) {
          mergedRecent.add(local);
        }
      }
      await storage.saveRecentTracksLocalOnly(mergedRecent.take(30).toList());

      if (decoded['musicLanguage'] is String && (decoded['musicLanguage'] as String).isNotEmpty) {
        final lang = decoded['musicLanguage'] as String;
        musicLanguageNotifier.value = lang;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_musicLanguageKey, lang);
      }

      if (decoded['christmasGift'] is Map<String, dynamic>) {
        await ChristmasGiftService().applyCloudClaim(
          decoded['christmasGift'] as Map<String, dynamic>,
        );
      }

      // Sync last played track + position using web-compatible `playbackSession` schema
      final sessionRaw = decoded['playbackSession'] ?? decoded['playbackState'];
      if (sessionRaw is Map<String, dynamic>) {
        final cloudUpdated =
            (sessionRaw['savedAt'] as num?)?.toInt() ??
            (sessionRaw['updatedAtMs'] as num?)?.toInt() ??
            0;
        final posMs = sessionRaw['positionMs'] is num
            ? (sessionRaw['positionMs'] as num).toInt()
            : (((sessionRaw['position'] as num?)?.toDouble() ?? 0) * 1000).round();
        final prefs = await SharedPreferences.getInstance();
        final localRaw = prefs.getString('seeder_last_playback_v1');
        int localUpdated = 0;
        if (localRaw != null && localRaw.isNotEmpty) {
          try {
            final localPb = jsonDecode(localRaw) as Map<String, dynamic>;
            localUpdated = (localPb['updatedAtMs'] as num?)?.toInt() ?? 0;
          } catch (_) {}
        }
        if (cloudUpdated > localUpdated && sessionRaw['track'] is Map<String, dynamic>) {
          final normalized = {
            'track': sessionRaw['track'],
            'positionMs': posMs,
            'updatedAtMs': cloudUpdated,
          };
          await prefs.setString('seeder_last_playback_v1', jsonEncode(normalized));
          lastPlaybackNotifier.value = (
            track: MusicTrack.fromJson(sessionRaw['track'] as Map<String, dynamic>),
            positionMs: posMs,
            updatedAtMs: cloudUpdated,
          );
        }
      }

      lastSyncedAtNotifier.value = DateTime.now();
      isSyncingNotifier.value = false;

      final needsCloudPush =
          strippedDeletedFromCloud ||
          localOnlyPlaylists.isNotEmpty ||
          mergedLikes.length > cloudLikes.length;

      if (needsCloudPush) {
        final pushed = await pushToCloud(
          playlists: (strippedDeletedFromCloud || localOnlyPlaylists.isNotEmpty)
              ? mergedPlaylists
              : null,
          likedTracks: mergedLikes.length > cloudLikes.length ? mergedLikes : null,
          recentTracks: mergedRecent.take(30).toList(),
        );
        if (pushed && (strippedDeletedFromCloud || localOnlyPlaylists.isNotEmpty)) {
          await storage.clearPendingDeletedPlaylistIds();
          await storage.saveKnownCloudPlaylistIds(mergedPlaylists.map((p) => p.id));
        }
      } else if (pendingDeletedIds.isNotEmpty) {
        // Cloud already removed every pending deleted ID
        await storage.clearPendingDeletedPlaylistIds();
      }

      return true;
    } catch (_) {
      lastSyncErrorNotifier.value = 'Network error during sync';
      isSyncingNotifier.value = false;
      return false;
    }
  }

  Future<void> pushPlaybackState(MusicTrack track, int positionMs) async {
    if (userNotifier.value == null) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await pushToCloud(
      playbackSession: {
        'track': track.toJson(),
        'position': positionMs / 1000.0,
        'positionMs': positionMs,
        'savedAt': nowMs,
        'deviceId': 'android_mobile',
        'deviceName': 'Seeder Android',
      },
    );
  }

  Future<bool> pushToCloud({
    CloudUserProfile? profile,
    List<Playlist>? playlists,
    List<MusicTrack>? likedTracks,
    List<MusicTrack>? recentTracks,
    String? musicLanguage,
    Map<String, dynamic>? playbackSession,
    Map<String, dynamic>? christmasGift,
  }) async {
    final userId = profile?.id ?? userNotifier.value?.id;
    if (userId == null || userId.isEmpty) return false;

    final supaPayload = <String, dynamic>{};

    if (profile != null) {
      supaPayload['profile'] = profile.toJson();
    }
    if (playlists != null) {
      supaPayload['playlists'] = playlists.map((p) => p.toJson()).toList();
    }
    if (likedTracks != null) {
      supaPayload['liked_tracks'] = likedTracks.map((t) => t.toJson()).toList();
    }
    if (recentTracks != null) {
      supaPayload['recent_tracks'] = recentTracks.take(50).map((t) => t.toJson()).toList();
    }
    if (musicLanguage != null) {
      supaPayload['music_language'] = musicLanguage;
    }
    if (playbackSession != null) {
      supaPayload['playback_session'] = playbackSession;
    }

    if (supaPayload.isEmpty) {
      if (christmasGift != null) return true;
      return false;
    }

    try {
      final future = SupabaseService.upsertUser(userId, supaPayload);
      if (playlists != null) {
        _inFlightPlaylistPush = future;
      }
      final ok = await future;
      if (playlists != null && identical(_inFlightPlaylistPush, future)) {
        _inFlightPlaylistPush = null;
      }
      if (ok) {
        lastSyncedAtNotifier.value = DateTime.now();
        lastSyncErrorNotifier.value = null;
        return true;
      }
      lastSyncErrorNotifier.value = 'Cloud sync failed';
      return false;
    } catch (_) {
      _inFlightPlaylistPush = null;
      lastSyncErrorNotifier.value = 'Network error during sync';
      return false;
    }
  }

  static dynamic _fromFirestoreValue(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    if (raw.containsKey('nullValue')) return null;
    if (raw.containsKey('booleanValue')) return raw['booleanValue'];
    if (raw.containsKey('integerValue')) return int.tryParse(raw['integerValue'].toString()) ?? 0;
    if (raw.containsKey('doubleValue')) return (raw['doubleValue'] as num).toDouble();
    if (raw.containsKey('stringValue')) return raw['stringValue'];
    if (raw.containsKey('timestampValue')) return raw['timestampValue'];
    if (raw.containsKey('arrayValue')) {
      final values = (raw['arrayValue'] as Map<String, dynamic>?)?['values'] as List<dynamic>? ?? [];
      return values.map(_fromFirestoreValue).toList();
    }
    if (raw.containsKey('mapValue')) {
      final fields = (raw['mapValue'] as Map<String, dynamic>?)?['fields'] as Map<String, dynamic>? ?? {};
      final out = <String, dynamic>{};
      fields.forEach((k, v) {
        out[k] = _fromFirestoreValue(v);
      });
      return out;
    }
    return null;
  }
}
