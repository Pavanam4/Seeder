import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audio_service/audio_service.dart';
import 'theme/app_theme.dart';
import 'services/app_settings_service.dart';
import 'services/app_telemetry_service.dart';
import 'services/audio_player_handler.dart';
import 'services/christmas_gift_service.dart';
import 'services/cloud_sync_service.dart';
import 'services/download_service.dart';
import 'services/login_challenge_service.dart';
import 'services/logout_lock_service.dart';
import 'services/seasonal_theme_service.dart';
import 'services/smart_notification_service.dart';
import 'services/storage_service.dart';
import 'screens/language_onboarding_screen.dart';
import 'screens/login_screen.dart';
import 'screens/logout_key_screen.dart';
import 'screens/main_shell.dart';
import 'widgets/christmas_app_loading.dart';
import 'widgets/login_challenge_sheet.dart';
import 'widgets/login_connected_overlay.dart';
import 'widgets/notification_permission_gate.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Lock to upright portrait by default (no unwanted auto-rotate on app open)
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  // Set system navigation and status bar style
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: AppTheme.background,
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  // Read cached admin seasonal flag immediately before first frame (<5ms)
  await SeasonalThemeService().init();

  runApp(const SeederBootRoot());
}

class SeederBootRoot extends StatefulWidget {
  const SeederBootRoot({super.key});

  @override
  State<SeederBootRoot> createState() => _SeederBootRootState();
}

class _SeederBootRootState extends State<SeederBootRoot> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  AudioPlayerHandler? _audioHandler;

  @override
  void initState() {
    super.initState();
    _bootstrapApp();
  }

  Future<void> _bootstrapApp() async {
    final minDelay = Duration(
      milliseconds: SeasonalThemeService().christmasActiveNotifier.value ? 2400 : 2100,
    );
    final delayFuture = Future<void>.delayed(minDelay);

    try {
      await Firebase.initializeApp();
    } catch (_) {}

    await CloudSyncService().init();
    await LogoutLockService().syncForUser(CloudSyncService().userNotifier.value?.id);
    await Future.wait([
      AppSettingsService().init(),
      ChristmasGiftService().init(),
      StorageService().reloadForActiveUser(),
      DownloadService().init(),
      SeasonalThemeService()
          .refreshFromRemote()
          .timeout(const Duration(milliseconds: 1200))
          .catchError((_) {}),
    ]);

    final handler = await AudioService.init(
      builder: () => AudioPlayerHandler(),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.seeder.player.channel.audio',
        androidNotificationChannelName: 'Seeder Music Playback',
        androidNotificationChannelDescription: 'Active background playback for Seeder Music Player',
        androidNotificationIcon: 'drawable/ic_stat_music_note',
        androidShowNotificationBadge: true,
        androidStopForegroundOnPause: false,
      ),
    );

    SmartNotificationService().init();
    unawaited(AppTelemetryService().initAndReportOpen(audioHandler: handler));
    await delayFuture;

    if (mounted) {
      setState(() => _audioHandler = handler);
    }
  }

  @override
  Widget build(BuildContext context) {
    final readyHandler = _audioHandler;
    return ValueListenableBuilder<SeederThemePreset>(
      valueListenable: AppTheme.activePresetNotifier,
      builder: (_, activePreset, __) => MaterialApp(
        navigatorKey: _navigatorKey,
        title: 'Seeder Music',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.themeFor(activePreset),
        home: AnimatedSwitcher(
          duration: const Duration(milliseconds: 420),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: readyHandler == null
              ? const ChristmasAppLoadingScreen(key: ValueKey('boot_loading'))
              : SeederMobileApp(
                  key: const ValueKey('boot_ready'),
                  audioHandler: readyHandler,
                  navigatorKey: _navigatorKey,
                ),
        ),
      ),
    );
  }
}

class SeederMobileApp extends StatefulWidget {
  final AudioPlayerHandler audioHandler;
  final GlobalKey<NavigatorState> navigatorKey;

  const SeederMobileApp({
    super.key,
    required this.audioHandler,
    required this.navigatorKey,
  });

  @override
  State<SeederMobileApp> createState() => _SeederMobileAppState();
}

class _SeederMobileAppState extends State<SeederMobileApp>
    with WidgetsBindingObserver {
  final CloudSyncService _cloudSync = CloudSyncService();
  String? _lastUserId;
  CloudUserProfile? _connectedRevealUser;
  Timer? _challengeTimer;
  bool _challengeDialogOpen = false;
  bool _isAppInForeground = true;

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
      _isAppInForeground = true;
      AppTelemetryService().setAppOnline(true);
      _checkPendingLoginChallenge();
      SeasonalThemeService().refreshFromRemote();
      SmartNotificationService().consumePendingNotificationTrack();
      SmartNotificationService().syncProfile();
    } else if (state == AppLifecycleState.paused) {
      _isAppInForeground = false;
      AppTelemetryService().setAppOnline(false);
      SmartNotificationService().evaluateAndNotifyIfDue(
        isPlaying: widget.audioHandler.player.playing,
      );
    } else if (state == AppLifecycleState.inactive || state == AppLifecycleState.detached) {
      _isAppInForeground = false;
      if (state == AppLifecycleState.detached) {
        AppTelemetryService().setAppOnline(false);
      }
    }
  }

  void _startChallengePolling() {
    _challengeTimer?.cancel();
    _challengeTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) {
        if (_isAppInForeground) {
          _checkPendingLoginChallenge();
        }
      },
    );
    _checkPendingLoginChallenge();
  }

  Future<void> _checkPendingLoginChallenge() async {
    final user = _cloudSync.userNotifier.value;
    if (user == null || !mounted) return;

    final challenge = await LoginChallengeService().fetchPendingChallenge(user);
    if (challenge == null || !mounted) return;

    // Always fire a high-priority Android heads-up hard push notification for the code
    await LoginChallengeService().triggerNativePushNotification(challenge);

    if (!_isAppInForeground || _challengeDialogOpen) return;
    final dialogCtx = widget.navigatorKey.currentContext;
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
    return NotificationPermissionGate(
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
          ValueListenableBuilder<bool>(
            valueListenable: _cloudSync.needsReauthNotifier,
            builder: (ctx, needsReauth, _) {
              final user = _cloudSync.userNotifier.value;
              if (!needsReauth || user == null) return const SizedBox.shrink();
              return Positioned(
                top: 0,
                left: 16,
                right: 16,
                child: SafeArea(
                  bottom: false,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () async {
                        if (user.provider == 'google') {
                          final res = await _cloudSync.signInWithGoogle();
                          if (res.success) {
                            await _checkPendingLoginChallenge();
                            await _cloudSync.pullFromCloud();
                          } else if (ctx.mounted && res.error != null) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(content: Text(res.error!)),
                            );
                          }
                        } else {
                          await _cloudSync.signOut();
                        }
                      },
                      child: Container(
                        margin: const EdgeInsets.only(top: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1A1A1A).withValues(alpha: 0.95),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFFFFD400).withValues(alpha: 0.55),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.45),
                              blurRadius: 14,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.verified_user_outlined,
                              color: Color(0xFFFFD400),
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Reconnect account for 2FA codes & cloud sync',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFD400),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Text(
                                'Reconnect',
                                style: TextStyle(
                                  color: Colors.black,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
