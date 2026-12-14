import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audio_service/audio_service.dart';
import 'theme/app_theme.dart';
import 'services/app_settings_service.dart';
import 'services/audio_player_handler.dart';
import 'services/cloud_sync_service.dart';
import 'services/download_service.dart';
import 'services/login_challenge_service.dart';
import 'services/logout_lock_service.dart';
import 'services/storage_service.dart';
import 'screens/language_onboarding_screen.dart';
import 'screens/login_screen.dart';
import 'screens/logout_key_screen.dart';
import 'screens/main_shell.dart';
import 'widgets/login_challenge_sheet.dart';
import 'widgets/login_connected_overlay.dart';
import 'widgets/notification_permission_gate.dart';

late AudioPlayerHandler _audioHandler;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase using mobile/android/app/google-services.json
  try {
    await Firebase.initializeApp();
  } catch (_) {}

  // Support both portrait and car/tablet landscape orientations
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ]);

  // Set system navigation and status bar style
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: AppTheme.background,
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  // Initialize Cloud Auth, Settings, Local Library & Offline Downloads before first frame
  await CloudSyncService().init();
  await LogoutLockService().syncForUser(CloudSyncService().userNotifier.value?.id);
  await Future.wait([
    AppSettingsService().init(),
    StorageService().reloadForActiveUser(),
    DownloadService().init(),
  ]);

  // Initialize Native Android Background Audio Service
  _audioHandler = await AudioService.init(
    builder: () => AudioPlayerHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.seeder.player.channel.audio',
      androidNotificationChannelName: 'Seeder Music Playback',
      androidNotificationChannelDescription: 'Active background playback for Seeder Music Player',
      androidNotificationIcon: 'drawable/ic_stat_music_note',
      androidShowNotificationBadge: true,
      androidStopForegroundOnPause: false, // Ensures notification doesn't vanish on pause
    ),
  );

  runApp(SeederMobileApp(audioHandler: _audioHandler));
}

class SeederMobileApp extends StatefulWidget {
  final AudioPlayerHandler audioHandler;

  const SeederMobileApp({super.key, required this.audioHandler});

  @override
  State<SeederMobileApp> createState() => _SeederMobileAppState();
}

class _SeederMobileAppState extends State<SeederMobileApp>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final CloudSyncService _cloudSync = CloudSyncService();
  String? _lastUserId;
  CloudUserProfile? _connectedRevealUser;
  Timer? _challengeTimer;
  bool _challengeDialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastUserId = _cloudSync.userNotifier.value?.id;
    _cloudSync.userNotifier.addListener(_onUserChanged);
    _startChallengePolling();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPendingLoginChallenge();
    }
  }

  void _startChallengePolling() {
    _challengeTimer?.cancel();
    _challengeTimer = Timer.periodic(
      const Duration(seconds: 6),
      (_) => _checkPendingLoginChallenge(),
    );
    _checkPendingLoginChallenge();
  }

  Future<void> _checkPendingLoginChallenge() async {
    if (_challengeDialogOpen) return;
    final user = _cloudSync.userNotifier.value;
    if (user == null || !mounted) return;

    final challenge = await LoginChallengeService().fetchPendingChallenge(user);
    if (challenge == null || !mounted || _challengeDialogOpen) return;
    final dialogCtx = _navigatorKey.currentContext;
    if (dialogCtx == null || !dialogCtx.mounted) return;

    _challengeDialogOpen = true;
    try {
      await showLoginChallengeSheet(dialogCtx, challenge);
    } finally {
      _challengeDialogOpen = false;
    }
  }

  void _onUserChanged() {
    final user = _cloudSync.userNotifier.value;
    LogoutLockService().syncForUser(user?.id);
    if (user != null && user.id != _lastUserId) {
      setState(() => _connectedRevealUser = user);
      _checkPendingLoginChallenge();
    }
    _lastUserId = user?.id;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _challengeTimer?.cancel();
    _cloudSync.userNotifier.removeListener(_onUserChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: 'Seeder Music',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: NotificationPermissionGate(
        child: Stack(
          children: [
            ValueListenableBuilder<CloudUserProfile?>(
              valueListenable: _cloudSync.userNotifier,
              builder: (_, user, __) => ValueListenableBuilder<bool>(
                valueListenable: _cloudSync.hasSkippedLoginNotifier,
                builder: (_, skipped, __) => ValueListenableBuilder<bool>(
                  valueListenable: LogoutLockService().hasKeyNotifier,
                  builder: (_, hasLogoutKey, __) => ValueListenableBuilder<bool>(
                    valueListenable: _cloudSync.hasSelectedLanguageNotifier,
                    builder: (_, langSelected, __) {
                      final Widget screen;
                      if (user == null && !skipped) {
                        screen = const LoginScreen(key: ValueKey('login_screen'));
                      } else if (user != null && !hasLogoutKey) {
                        screen = LogoutKeySetupScreen(
                          key: ValueKey('logout_key_${user.id}'),
                          userId: user.id,
                          onSaved: () {},
                        );
                      } else if (!langSelected) {
                        screen = LanguageOnboardingScreen(
                          key: const ValueKey('language_screen'),
                          onDone: () {},
                        );
                      } else {
                        screen = MainShell(
                          key: const ValueKey('main_shell'),
                          audioHandler: widget.audioHandler,
                        );
                      }
                      return AnimatedSwitcher(
                        duration: const Duration(milliseconds: 380),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: screen,
                      );
                    },
                  ),
                ),
              ),
            ),
            if (_connectedRevealUser != null)
              LoginConnectedOverlay(
                key: ValueKey('connected_${_connectedRevealUser!.id}'),
                user: _connectedRevealUser!,
                onComplete: () {
                  if (mounted) {
                    setState(() => _connectedRevealUser = null);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }
}
