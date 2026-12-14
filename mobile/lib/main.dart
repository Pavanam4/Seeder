import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:audio_service/audio_service.dart';
import 'theme/app_theme.dart';
import 'services/app_settings_service.dart';
import 'services/audio_player_handler.dart';
import 'services/cloud_sync_service.dart';
import 'services/download_service.dart';
import 'services/storage_service.dart';
import 'screens/language_onboarding_screen.dart';
import 'screens/login_screen.dart';
import 'screens/main_shell.dart';
import 'widgets/login_connected_overlay.dart';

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

class _SeederMobileAppState extends State<SeederMobileApp> {
  final CloudSyncService _cloudSync = CloudSyncService();
  String? _lastUserId;
  CloudUserProfile? _connectedRevealUser;

  @override
  void initState() {
    super.initState();
    _lastUserId = _cloudSync.userNotifier.value?.id;
    _cloudSync.userNotifier.addListener(_onUserChanged);
  }

  void _onUserChanged() {
    final user = _cloudSync.userNotifier.value;
    if (user != null && user.id != _lastUserId) {
      setState(() => _connectedRevealUser = user);
    }
    _lastUserId = user?.id;
  }

  @override
  void dispose() {
    _cloudSync.userNotifier.removeListener(_onUserChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Seeder Music',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: Stack(
        children: [
          ValueListenableBuilder<CloudUserProfile?>(
            valueListenable: _cloudSync.userNotifier,
            builder: (_, user, __) => ValueListenableBuilder<bool>(
              valueListenable: _cloudSync.hasSkippedLoginNotifier,
              builder: (_, skipped, __) => ValueListenableBuilder<bool>(
                valueListenable: _cloudSync.hasSelectedLanguageNotifier,
                builder: (_, langSelected, __) {
                  final Widget screen;
                  if (user == null && !skipped) {
                    screen = const LoginScreen(key: ValueKey('login_screen'));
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
    );
  }
}
