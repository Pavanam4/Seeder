import 'package:flutter/material.dart';
import '../services/app_settings_service.dart';
import '../services/christmas_gift_service.dart';
import '../services/cloud_sync_service.dart';
import '../services/download_service.dart';
import '../services/music_service.dart';
import '../services/seasonal_theme_service.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';
import 'login_screen.dart';
import 'logout_key_screen.dart';
import 'updates_screen.dart';
import 'user_security_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final AppSettingsService _settings = AppSettingsService();
  final CloudSyncService _cloudSync = CloudSyncService();

  static const _languages = [
    ('all', 'All'),
    ('malayalam', 'Malayalam'),
    ('tamil', 'Tamil'),
    ('hindi', 'Hindi'),
    ('english', 'English'),
    ('punjabi', 'Punjabi'),
  ];

  @override
  void initState() {
    super.initState();
    _settings.init();
  }

  Widget _buildQualityCapsule() {
    return ValueListenableBuilder<StreamingQuality>(
      valueListenable: _settings.streamingQualityNotifier,
      builder: (_, selected, __) => Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: const Color(0xFF141316),
          borderRadius: BorderRadius.circular(30),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: StreamingQuality.values.map((q) {
            final active = selected == q;
            return Expanded(
              child: GestureDetector(
                onTap: () async {
                  await _settings.setStreamingQuality(q);
                  MusicService().clearStreamCache();
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  decoration: BoxDecoration(
                    color: active ? Colors.white : Colors.transparent,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Text(
                    _settings.qualityLabel(q),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: active ? const Color(0xFF141316) : Colors.white.withValues(alpha: 0.65),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildLanguagePills() {
    return ValueListenableBuilder<String>(
      valueListenable: _cloudSync.musicLanguageNotifier,
      builder: (_, selectedLang, __) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: _languages.map((lang) {
          final active = selectedLang == lang.$1;
          return GestureDetector(
            onTap: () async {
              await _cloudSync.saveMusicLanguage(lang.$1);
              await _cloudSync.markLanguageSelected();
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: active ? Colors.white : const Color(0xFF141316),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: active ? Colors.white : Colors.white.withValues(alpha: 0.08),
                ),
              ),
              child: Text(
                lang.$2,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: active ? const Color(0xFF141316) : Colors.white.withValues(alpha: 0.72),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    final audioColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('Streaming Quality'),
        _buildQualityCapsule(),
        const SizedBox(height: 8),
        ValueListenableBuilder<StreamingQuality>(
          valueListenable: _settings.streamingQualityNotifier,
          builder: (_, q, __) => Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Text(
              _settings.qualityDescription(q),
              style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
            ),
          ),
        ),
        const SizedBox(height: 22),
        const _SectionTitle('Music & Podcast Language'),
        _buildLanguagePills(),
        ValueListenableBuilder<bool>(
          valueListenable: SeasonalThemeService().christmasActiveNotifier,
          builder: (_, xmasActive, __) {
            if (!xmasActive) return const SizedBox.shrink();
            return ValueListenableBuilder<bool>(
              valueListenable: ChristmasGiftService().customThemeUnlockedNotifier,
              builder: (_, unlocked, __) {
                if (!unlocked) return const SizedBox.shrink();
            return ValueListenableBuilder<SeederThemePreset>(
              valueListenable: AppTheme.activePresetNotifier,
              builder: (_, activePreset, __) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      const _SectionTitle('Theme Gift'),
                      const Spacer(),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10, right: 6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.auto_awesome_rounded, size: 11, color: AppTheme.accent),
                              SizedBox(width: 4),
                              Text(
                                'Holiday Edition',
                                style: TextStyle(
                                  color: AppTheme.accent,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.95,
                    children: SeederThemePreset.values.map((preset) {
                      final info = AppTheme.presetColors(preset);
                      final active = preset == activePreset;
                      return GestureDetector(
                        onTap: () => ChristmasGiftService().applyCustomTheme(preset),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                info.accent.withValues(alpha: active ? 0.22 : 0.10),
                                info.background,
                              ],
                            ),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: active
                                  ? info.accent
                                  : Colors.white.withValues(alpha: 0.08),
                              width: active ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [info.accentLight, info.accent],
                                  ),
                                  boxShadow: active
                                      ? [
                                          BoxShadow(
                                            color: info.accent.withValues(alpha: 0.45),
                                            blurRadius: 10,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: active
                                    ? const Icon(Icons.check_rounded, size: 17, color: Colors.black)
                                    : null,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      info.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: active ? Colors.white : AppTheme.textPrimary,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      active ? 'Applied' : 'Tap to apply',
                                      style: TextStyle(
                                        color: active ? info.accentLight : AppTheme.textMuted,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            );
              },
            );
          },
        ),
        const SizedBox(height: 22),
        const _SectionTitle('Playback'),
        ValueListenableBuilder<bool>(
          valueListenable: _settings.autoPlayNotifier,
          builder: (_, enabled, __) => _SettingsSwitchCard(
            icon: Icons.autorenew_rounded,
            title: 'Auto-play Similar Songs',
            subtitle: 'Keep playing recommended tracks',
            value: enabled,
            onChanged: (v) => _settings.setAutoPlay(v),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: _settings.smartNotificationsNotifier,
          builder: (_, enabled, __) => _SettingsSwitchCard(
            icon: Icons.notifications_active_rounded,
            title: 'Smart Music Alerts',
            subtitle: 'Occasional picks from your searches & taste (no spam)',
            value: enabled,
            onChanged: (v) => _settings.setSmartNotifications(v),
          ),
        ),
      ],
    );

    final systemColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionTitle('Downloads & Storage'),
        ValueListenableBuilder<bool>(
          valueListenable: _settings.wifiOnlyDownloadsNotifier,
          builder: (_, enabled, __) => _SettingsSwitchCard(
            icon: Icons.wifi_rounded,
            title: 'Wi-Fi Only Downloads',
            subtitle: 'Save mobile data on downloads',
            value: enabled,
            onChanged: (v) => _settings.setWifiOnlyDownloads(v),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: DownloadService().downloadedTracksNotifier,
          builder: (_, tracks, __) => _SettingsActionCard(
            icon: Icons.download_done_rounded,
            title: 'Offline Downloads',
            subtitle: '${tracks.length} song${tracks.length == 1 ? '' : 's'} saved on this device',
            onTap: () {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('${tracks.length} offline song(s) in Your Library.')),
              );
            },
          ),
        ),
        _SettingsActionCard(
          icon: Icons.cleaning_services_rounded,
          title: 'Clear Stream Cache',
          subtitle: 'Refresh stream links if a song lags',
          onTap: () {
            MusicService().clearStreamCache();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Stream cache cleared.')),
            );
          },
        ),
        ValueListenableBuilder<AppUpdateInfo?>(
          valueListenable: UpdateService().availableUpdateNotifier,
          builder: (_, update, __) => ValueListenableBuilder<UpdateDownloadState>(
            valueListenable: UpdateService().downloadStateNotifier,
            builder: (_, dlState, __) {
              String sub = 'Up to date • v${UpdateService.currentVersion}';
              if (update != null) {
                if (dlState == UpdateDownloadState.downloaded) {
                  sub = 'Downloaded • Ready to install v${update.version}';
                } else if (dlState == UpdateDownloadState.paused) {
                  sub = 'Paused download • Tap to resume v${update.version}';
                } else if (dlState == UpdateDownloadState.downloading) {
                  sub = 'Downloading v${update.version}...';
                } else {
                  sub = 'Update available • v${update.version}';
                }
              }
              return _SettingsActionCard(
                icon: Icons.system_update_rounded,
                title: 'Updates',
                subtitle: sub,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const UpdatesScreen()),
                  );
                },
              );
            },
          ),
        ),
        const SizedBox(height: 18),
        const _SectionTitle('Security & Data'),
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF141316),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            leading: Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: AppTheme.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.shield_outlined, color: AppTheme.accent, size: 20),
            ),
            title: const Text(
              'User Security',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: Colors.white),
            ),
            subtitle: const Text(
              'Account lock, privacy & music backup',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
            trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
            onTap: () async {
              final unlocked = await showSecurityVaultPrompt(context);
              if (!unlocked || !context.mounted) return;
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const UserSecurityScreen()),
              );
            },
          ),
        ),
        const SizedBox(height: 18),
        const _SectionTitle('Account'),
        ValueListenableBuilder<CloudUserProfile?>(
          valueListenable: _cloudSync.userNotifier,
          builder: (_, user, __) {
            if (user == null) {
              return SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF141316),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.login_rounded),
                  label: const Text('Sign In', style: TextStyle(fontWeight: FontWeight.w800)),
                  onPressed: () {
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
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (user.provider == 'email' && (user.email ?? '').isNotEmpty)
                  _SettingsActionCard(
                    icon: Icons.lock_outline_rounded,
                    title: 'Change Password',
                    subtitle: 'Update the password for ${user.email}',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const ChangePasswordScreen()),
                      );
                    },
                  ),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.redAccent),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.logout_rounded, color: Colors.redAccent),
                    label: const Text(
                      'Sign Out',
                      style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w800),
                    ),
                    onPressed: () async {
                      final allowed = await showLogoutKeyPrompt(context, user.id);
                      if (!allowed || !context.mounted) return;
                      await _cloudSync.signOut();
                      if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                    },
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 18),
        Center(
          child: Column(
            children: [
              const Text(
                'Seeder Music • v${UpdateService.currentVersion}',
                style: TextStyle(fontSize: 11.5, color: AppTheme.textMuted),
              ),
              const SizedBox(height: 3),
              Text(
                'Developed by Pavan',
                style: TextStyle(
                  fontSize: 9.5,
                  letterSpacing: 0.4,
                  color: AppTheme.textMuted.withValues(alpha: 0.62),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0C),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Settings',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: isLandscape
          ? SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: audioColumn),
                  const SizedBox(width: 24),
                  Expanded(child: systemColumn),
                ],
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 32),
              children: [
                audioColumn,
                const SizedBox(height: 22),
                systemColumn,
              ],
            ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
          color: AppTheme.textMuted,
        ),
      ),
    );
  }
}

class _SettingsActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SettingsActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF141316),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        leading: Icon(icon, color: AppTheme.accent, size: 22),
        title: Text(
          title,
          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: Colors.white),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
        ),
        trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
        onTap: onTap,
      ),
    );
  }
}

class _SettingsSwitchCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _SettingsSwitchCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF141316),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        secondary: Icon(icon, color: AppTheme.accent, size: 22),
        title: Text(
          title,
          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: Colors.white),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
        ),
        activeThumbColor: Colors.white,
        activeTrackColor: AppTheme.accent,
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}
