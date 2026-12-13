import 'package:flutter/material.dart';
import '../screens/help_feedback_screen.dart';
import '../screens/login_screen.dart';
import '../screens/settings_screen.dart';
import '../services/app_settings_service.dart';
import '../services/cloud_sync_service.dart';
import '../services/download_service.dart';
import '../theme/app_theme.dart';

Future<void> showLoginSheet(BuildContext context) async {
  final cloudSync = CloudSyncService();
  await cloudSync.init();
  await AppSettingsService().init();
  if (!context.mounted) return;

  await Navigator.of(context).push(
    PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (_, __, ___) => const _ProfileMenuPage(),
      transitionsBuilder: (_, animation, __, child) {
        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            alignment: Alignment.topLeft,
            scale: Tween<double>(begin: 0.88, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

class _ProfileMenuPage extends StatelessWidget {
  const _ProfileMenuPage();

  @override
  Widget build(BuildContext context) {
    final cloudSync = CloudSyncService();
    final settings = AppSettingsService();
    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A10),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Profile',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: ValueListenableBuilder<CloudUserProfile?>(
        valueListenable: cloudSync.userNotifier,
        builder: (context, user, _) {
          final profileCard = Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  AppTheme.accent.withValues(alpha: 0.22),
                  const Color(0xFF14131E),
                ],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    CircleAvatar(
                      radius: isLandscape ? 38 : 42,
                      backgroundColor: user != null ? AppTheme.accent : AppTheme.surfaceLight,
                      backgroundImage: (user?.photoUrl != null && user!.photoUrl!.isNotEmpty)
                          ? NetworkImage(user.photoUrl!)
                          : null,
                      child: (user == null || user.photoUrl == null || user.photoUrl!.isEmpty)
                          ? (user != null && user.displayName.isNotEmpty
                              ? Text(
                                  user.displayName[0].toUpperCase(),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 32,
                                    fontWeight: FontWeight.w800,
                                  ),
                                )
                              : const Icon(Icons.person_outline_rounded, color: Colors.white, size: 38))
                          : null,
                    ),
                    if (user != null)
                      Positioned(
                        right: 2,
                        bottom: 2,
                        child: Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1DB954),
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFF14131E), width: 2.5),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  user?.displayName ?? 'Guest Mode',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  user != null
                      ? (user.email ?? user.phoneNumber ?? 'Connected')
                      : 'Sign in to sync across devices',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                ),
              ],
            ),
          );

          final menuItems = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (user == null)
                _MenuPillTile(
                  icon: Icons.login_rounded,
                  iconColor: AppTheme.accent,
                  title: 'Sign In / Create Account',
                  subtitle: 'Keep your playlists & history synced',
                  onTap: () {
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
                ),
              _MenuPillTile(
                icon: Icons.tune_rounded,
                iconColor: Colors.white,
                title: 'Settings',
                subtitleWidget: ValueListenableBuilder<StreamingQuality>(
                  valueListenable: settings.streamingQualityNotifier,
                  builder: (_, quality, __) => Text(
                    'Quality (${settings.qualityLabel(quality)}), language & account',
                    style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                  ),
                ),
                onTap: () {
                  Navigator.of(context).push(
                    PageRouteBuilder(
                      transitionDuration: const Duration(milliseconds: 260),
                      pageBuilder: (_, __, ___) => const SettingsScreen(),
                      transitionsBuilder: (_, animation, __, child) {
                        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
                        return FadeTransition(
                          opacity: curved,
                          child: ScaleTransition(
                            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
                            child: child,
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
              ValueListenableBuilder(
                valueListenable: DownloadService().downloadedTracksNotifier,
                builder: (_, tracks, __) => _MenuPillTile(
                  icon: Icons.download_done_rounded,
                  iconColor: const Color(0xFF1DB954),
                  title: 'Offline Downloads',
                  subtitle: '${tracks.length} song${tracks.length == 1 ? '' : 's'} stored on device',
                  onTap: () {
                    Navigator.of(context).pop();
                  },
                ),
              ),
              _MenuPillTile(
                icon: Icons.help_outline_rounded,
                iconColor: const Color(0xFFa78bfa),
                title: 'Help & Feedback',
                subtitle: 'Report a bug, song issue, or send an idea',
                onTap: () {
                  Navigator.of(context).push(
                    PageRouteBuilder(
                      transitionDuration: const Duration(milliseconds: 260),
                      pageBuilder: (_, __, ___) => const HelpFeedbackScreen(),
                      transitionsBuilder: (_, animation, __, child) {
                        final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
                        return FadeTransition(
                          opacity: curved,
                          child: ScaleTransition(
                            scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
                            child: child,
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ],
          );

          if (isLandscape) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Row(
                children: [
                  Expanded(flex: 4, child: Center(child: profileCard)),
                  const SizedBox(width: 20),
                  Expanded(
                    flex: 6,
                    child: SingleChildScrollView(child: menuItems),
                  ),
                ],
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 32),
            children: [
              profileCard,
              const SizedBox(height: 18),
              menuItems,
            ],
          );
        },
      ),
    );
  }
}

class _MenuPillTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final Widget? subtitleWidget;
  final VoidCallback onTap;

  const _MenuPillTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    this.subtitle,
    this.subtitleWidget,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF14131E),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: iconColor, size: 22),
        ),
        title: Text(
          title,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15),
        ),
        subtitle: subtitleWidget ??
            (subtitle != null
                ? Text(subtitle!, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12))
                : null),
        trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
        onTap: onTap,
      ),
    );
  }
}
