import 'package:flutter/material.dart';
import '../screens/devices_screen.dart';
import '../screens/help_feedback_screen.dart';
import '../screens/login_screen.dart';
import '../screens/qr_scanner_screen.dart';
import '../screens/settings_screen.dart';
import '../services/app_settings_service.dart';
import '../services/cloud_sync_service.dart';
import '../services/device_session_service.dart';
import '../services/download_service.dart';
import '../theme/app_theme.dart';

Future<void> showLoginSheet(BuildContext context) async {
  final cloudSync = CloudSyncService();
  await cloudSync.init();
  await AppSettingsService().init();
  final activeUser = cloudSync.userNotifier.value;
  if (activeUser != null) {
    DeviceSessionService().registerCurrentSession(activeUser);
  }
  if (!context.mounted) return;

  await Navigator.of(context).push(
    PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 340),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, __, ___) => const _ProfileMenuPage(),
      transitionsBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutExpo,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(-0.22, 0.0),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class _ProfileMenuPage extends StatelessWidget {
  const _ProfileMenuPage();

  void _pushFadeScale(BuildContext context, Widget page) {
    Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, __, ___) => page,
        transitionsBuilder: (_, animation, __, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.06, 0.0),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cloudSync = CloudSyncService();
    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          // Subtle ambient glow behind the profile header
          Positioned(
            top: -120,
            left: -80,
            right: -80,
            height: 300,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.35, -0.2),
                    radius: 0.95,
                    colors: [
                      AppTheme.accent.withValues(alpha: 0.22),
                      AppTheme.accent.withValues(alpha: 0.05),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: ValueListenableBuilder<CloudUserProfile?>(
              valueListenable: cloudSync.userNotifier,
              builder: (context, user, _) {
                final topBar = Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                  child: Row(
                    children: [
                      _CircleIconButton(
                        icon: Icons.arrow_back_rounded,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const Spacer(),
                      _CircleIconButton(
                        icon: Icons.qr_code_scanner_rounded,
                        onTap: () => _pushFadeScale(context, const QrScannerScreen()),
                      ),
                    ],
                  ),
                );

                final identityHeader = _ProfileIdentityHeader(
                  user: user,
                  isLandscape: isLandscape,
                  onSignIn: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        fullscreenDialog: true,
                        builder: (routeCtx) => LoginScreen(
                          showGuestSkip: false,
                          onSuccess: () {
                            if (routeCtx.mounted) Navigator.of(routeCtx).pop();
                          },
                        ),
                      ),
                    );
                  },
                );

                final sections = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _GroupedCard(
                      children: [
                        _GroupedRow(
                          icon: Icons.tune_rounded,
                          iconColor: Colors.white,
                          title: 'Settings',
                          subtitle: 'Quality, language & account',
                          onTap: () => _pushFadeScale(context, const SettingsScreen()),
                        ),
                        const _RowDivider(),
                        _GroupedRow(
                          icon: Icons.devices_rounded,
                          iconColor: AppTheme.accentLight,
                          title: 'Devices',
                          subtitle: 'Manage active sessions',
                          onTap: () => _pushFadeScale(context, const DevicesScreen()),
                        ),
                        const _RowDivider(),
                        ValueListenableBuilder(
                          valueListenable: DownloadService().downloadedTracksNotifier,
                          builder: (_, tracks, __) => _GroupedRow(
                            icon: Icons.download_done_rounded,
                            iconColor: const Color(0xFFFBBF24),
                            title: 'Offline Downloads',
                            trailingText: '${tracks.length}',
                            onTap: () => Navigator.of(context).pop(),
                          ),
                        ),
                        const _RowDivider(),
                        _GroupedRow(
                          icon: Icons.help_outline_rounded,
                          iconColor: Colors.white70,
                          title: 'Help & Feedback',
                          subtitle: 'Report a bug or suggest a feature',
                          onTap: () => _pushFadeScale(context, const HelpFeedbackScreen()),
                        ),
                      ],
                    ),
                  ],
                );

                if (isLandscape) {
                  return Column(
                    children: [
                      topBar,
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 4, child: identityHeader),
                              const SizedBox(width: 28),
                              Expanded(
                                flex: 6,
                                child: SingleChildScrollView(
                                  child: Column(
                                    children: [
                                      sections,
                                      const SizedBox(height: 18),
                                      const Text(
                                        'Developed and designed by Pavan',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: AppTheme.textMuted,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                }

                return Column(
                  children: [
                    topBar,
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                        children: [
                          identityHeader,
                          const SizedBox(height: 28),
                          sections,
                          const SizedBox(height: 24),
                          const Text(
                            'Developed and designed by Pavan',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _CircleIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.06),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, color: Colors.white, size: 20),
        ),
      ),
    );
  }
}

class _ProfileIdentityHeader extends StatelessWidget {
  final CloudUserProfile? user;
  final bool isLandscape;
  final VoidCallback onSignIn;

  const _ProfileIdentityHeader({
    required this.user,
    required this.isLandscape,
    required this.onSignIn,
  });

  @override
  Widget build(BuildContext context) {
    final isSignedIn = user != null;
    final avatarRadius = isLandscape ? 32.0 : 34.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSignedIn
                          ? AppTheme.accentLight.withValues(alpha: 0.55)
                          : Colors.white.withValues(alpha: 0.14),
                      width: 1.5,
                    ),
                  ),
                  child: CircleAvatar(
                    radius: avatarRadius,
                    backgroundColor: isSignedIn ? AppTheme.surfaceLight : const Color(0xFF1A1926),
                    backgroundImage: (isSignedIn && user!.photoUrl != null && user!.photoUrl!.isNotEmpty)
                        ? NetworkImage(user!.photoUrl!)
                        : null,
                    child: (!isSignedIn || user!.photoUrl == null || user!.photoUrl!.isEmpty)
                        ? (isSignedIn && user!.displayName.isNotEmpty
                            ? Text(
                                user!.displayName[0].toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                ),
                              )
                            : const Icon(Icons.person_outline_rounded, color: Colors.white70, size: 30))
                        : null,
                  ),
                ),
                if (isSignedIn)
                  Positioned(
                    right: 2,
                    bottom: 2,
                    child: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFBBF24),
                        shape: BoxShape.circle,
                        border: Border.all(color: AppTheme.background, width: 2.5),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isSignedIn ? user!.displayName : 'Guest Mode',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.6,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    isSignedIn
                        ? (user!.email ?? user!.phoneNumber ?? 'Connected')
                        : 'Not signed in',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                    decoration: BoxDecoration(
                      color: isSignedIn
                          ? const Color(0xFFFBBF24).withValues(alpha: 0.14)
                          : Colors.white.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          isSignedIn ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                          size: 12,
                          color: isSignedIn ? const Color(0xFFFBBF24) : AppTheme.textSecondary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          isSignedIn ? 'Synced' : 'Local only',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.1,
                            color: isSignedIn ? const Color(0xFFFBBF24) : AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (!isSignedIn) ...[
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: onSignIn,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF0A0A0C),
                elevation: 0,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                ),
              ),
              child: const Text('Sign in to Seeder'),
            ),
          ),
        ],
      ],
    );
  }
}

class _GroupedCard extends StatelessWidget {
  final List<Widget> children;

  const _GroupedCard({required this.children});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF141316),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 54),
      child: Container(
        height: 0.6,
        color: Colors.white.withValues(alpha: 0.06),
      ),
    );
  }
}

class _GroupedRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final VoidCallback onTap;

  const _GroupedRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.trailingText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          child: Row(
            children: [
              Icon(icon, color: iconColor, size: 22),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                        letterSpacing: -0.2,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingText != null) ...[
                const SizedBox(width: 8),
                Text(
                  trailingText!,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
