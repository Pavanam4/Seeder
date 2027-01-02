import 'package:flutter/material.dart';
import '../services/app_settings_service.dart';
import '../services/christmas_gift_service.dart';
import '../services/cloud_sync_service.dart';
import '../services/download_service.dart';
import '../services/earbuds_service.dart';
import '../services/music_service.dart';
import '../services/seasonal_theme_service.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';
import '../widgets/earbuds_status_banner.dart';
import 'login_screen.dart';
import 'logout_key_screen.dart';
import 'privacy_policy_screen.dart';
import 'updates_screen.dart';
import 'user_security_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const Color _bgDark = Color(0xFF0B0B0D);
  static const Color _sheetBg = Color(0xFF19191B);
  static const Color _sheetPopupBg = Color(0xFF1E1E22);
  static const Color _accentYellow = AppTheme.accent;

  final AppSettingsService _settings = AppSettingsService();
  final CloudSyncService _cloudSync = CloudSyncService();

  static const _languages = [
    ('all', 'All Languages'),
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

  String _languageDisplayName(String code) {
    for (final entry in _languages) {
      if (entry.$1 == code) return entry.$2;
    }
    return 'All Languages';
  }

  Future<void> _showQualitySheet(StreamingQuality current) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _sheetPopupBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  'Streaming Quality',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              ...StreamingQuality.values.map((q) {
                final selected = q == current;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
                  title: Text(
                    _settings.qualityLabel(q),
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                  subtitle: Text(
                    _settings.qualityDescription(q),
                    style: const TextStyle(fontSize: 12.5, color: Colors.white54),
                  ),
                  trailing: selected
                      ? const Icon(Icons.check_rounded, color: _accentYellow, size: 22)
                      : null,
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    await _settings.setStreamingQuality(q);
                    MusicService().clearStreamCache();
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showLanguageSheet(String currentLang) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _sheetPopupBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  'Music & Podcast Language',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              ..._languages.map((lang) {
                final selected = lang.$1 == currentLang;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  title: Text(
                    lang.$2,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                  trailing: selected
                      ? const Icon(Icons.check_rounded, color: _accentYellow, size: 22)
                      : null,
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    await _cloudSync.saveMusicLanguage(lang.$1);
                    await _cloudSync.markLanguageSelected();
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showThemeGiftSheet(SeederThemePreset activePreset) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _sheetPopupBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  'Holiday Theme Gift',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              ...SeederThemePreset.values.map((preset) {
                final info = AppTheme.presetColors(preset);
                final selected = preset == activePreset;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                  leading: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(colors: [info.accentLight, info.accent]),
                    ),
                  ),
                  title: Text(
                    info.name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                  trailing: selected
                      ? const Icon(Icons.check_rounded, color: _accentYellow, size: 22)
                      : null,
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    ChristmasGiftService().applyCustomTheme(preset);
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, bool isLandscape) {
    return ValueListenableBuilder<CloudUserProfile?>(
      valueListenable: _cloudSync.userNotifier,
      builder: (_, user, __) {
        final photoUrl = user?.photoUrl;
        final displayName = (user != null && user.displayName.isNotEmpty)
            ? user.displayName
            : 'Guest Listener';
        final subtitle = user == null
            ? 'Sign in to sync playlists & history'
            : ((user.email != null && user.email!.isNotEmpty)
                ? user.email!
                : user.provider.toUpperCase());

        return Padding(
          padding: EdgeInsets.fromLTRB(20, isLandscape ? 6 : 8, 16, isLandscape ? 12 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top bar: back chevron on left, Sign out / Sign in on right (matching reference layout)
              Row(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => Navigator.of(context).pop(),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                      child: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        color: Colors.white70,
                        size: 19,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (user == null)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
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
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Sign in',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: Colors.white60,
                              ),
                            ),
                            SizedBox(width: 6),
                            Icon(Icons.login_rounded, size: 18, color: Colors.white54),
                          ],
                        ),
                      ),
                    )
                  else
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () async {
                        final navigator = Navigator.of(context);
                        final allowed = await showLogoutKeyPrompt(context, user.id);
                        if (!allowed || !mounted) return;
                        await _cloudSync.signOut();
                        if (mounted) navigator.popUntil((r) => r.isFirst);
                      },
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Sign out',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: Colors.white54,
                              ),
                            ),
                            SizedBox(width: 6),
                            Icon(Icons.logout_rounded, size: 18, color: Colors.white54),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              SizedBox(height: isLandscape ? 8 : 14),
              // Left-aligned circular avatar + bold name + email
              Row(
                children: [
                  CircleAvatar(
                    radius: isLandscape ? 24 : 30,
                    backgroundColor: const Color(0xFF262629),
                    backgroundImage: (photoUrl != null && photoUrl.isNotEmpty)
                        ? NetworkImage(photoUrl)
                        : null,
                    child: (photoUrl == null || photoUrl.isEmpty)
                        ? Text(
                            displayName.isNotEmpty ? displayName[0].toUpperCase() : 'S',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          )
                        : null,
                  ),
                  if (isLandscape) ...[
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildNameRow(displayName, user),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, color: Colors.white54),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
              if (!isLandscape) ...[
                const SizedBox(height: 12),
                _buildNameRow(displayName, user),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13.5, color: Colors.white54),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildNameRow(String displayName, CloudUserProfile? user) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              letterSpacing: -0.3,
            ),
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () async {
            if (user == null) {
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
              return;
            }
            final navigator = Navigator.of(context);
            final unlocked = await showSecurityVaultPrompt(context);
            if (!unlocked || !mounted) return;
            navigator.push(
              MaterialPageRoute(builder: (_) => const UserSecurityScreen()),
            );
          },
          child: const Padding(
            padding: EdgeInsets.all(2),
            child: Icon(
              Icons.edit_note_rounded,
              size: 20,
              color: Colors.white70,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSheetContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ValueListenableBuilder<EarbudsState>(
          valueListenable: EarbudsService().stateNotifier,
          builder: (_, buds, __) {
            if (!buds.connected) return const SizedBox.shrink();
            final statusText = buds.hasBattery
                ? '${buds.batteryLevel}%'
                : (buds.isBluetooth ? 'Bluetooth' : 'Wired');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _SheetSectionLabel('Connected Audio'),
                _SheetActionRow(
                  icon: buds.isBluetooth ? Icons.earbuds_rounded : Icons.headphones_rounded,
                  title: buds.rawName.isNotEmpty ? buds.rawName : 'Earbuds',
                  valueText: statusText,
                  onTap: () => openEarbudsSettings(context),
                ),
                const SizedBox(height: 10),
              ],
            );
          },
        ),
        const _SheetSectionLabel('Playback & Storage'),
        ValueListenableBuilder<StreamingQuality>(
          valueListenable: _settings.streamingQualityNotifier,
          builder: (_, quality, __) => _SheetActionRow(
            icon: Icons.graphic_eq_rounded,
            title: 'Streaming Quality',
            valueText: _settings.qualityLabel(quality),
            onTap: () => _showQualitySheet(quality),
          ),
        ),
        const _SheetDivider(),
        ValueListenableBuilder<String>(
          valueListenable: _cloudSync.musicLanguageNotifier,
          builder: (_, lang, __) => _SheetActionRow(
            icon: Icons.translate_rounded,
            title: 'Audio Language',
            valueText: _languageDisplayName(lang),
            onTap: () => _showLanguageSheet(lang),
          ),
        ),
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
                  builder: (_, activePreset, __) {
                    final info = AppTheme.presetColors(activePreset);
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const _SheetDivider(),
                        _SheetActionRow(
                          icon: Icons.palette_outlined,
                          title: 'Holiday Theme Gift',
                          valueText: info.name,
                          dotColor: info.accent,
                          onTap: () => _showThemeGiftSheet(activePreset),
                        ),
                      ],
                    );
                  },
                );
              },
            );
          },
        ),
        const _SheetDivider(),
        ValueListenableBuilder(
          valueListenable: DownloadService().downloadedTracksNotifier,
          builder: (_, tracks, __) => _SheetActionRow(
            icon: Icons.download_for_offline_outlined,
            title: 'Offline Downloads',
            valueText: '${tracks.length} saved',
            onTap: () {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('${tracks.length} offline song(s) in Your Library.')),
              );
            },
          ),
        ),
        const _SheetDivider(),
        _SheetActionRow(
          icon: Icons.cleaning_services_outlined,
          title: 'Clear Stream Cache',
          onTap: () {
            MusicService().clearStreamCache();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Stream cache cleared.')),
            );
          },
        ),
        const _SheetDivider(),
        ValueListenableBuilder<AppUpdateInfo?>(
          valueListenable: UpdateService().availableUpdateNotifier,
          builder: (_, update, __) => ValueListenableBuilder<UpdateDownloadState>(
            valueListenable: UpdateService().downloadStateNotifier,
            builder: (_, dlState, __) {
              String valueLabel = 'v${UpdateService.currentVersion}';
              Color? dotColor;
              if (update != null) {
                dotColor = _accentYellow;
                if (dlState == UpdateDownloadState.downloaded) {
                  valueLabel = 'Install v${update.version}';
                } else if (dlState == UpdateDownloadState.downloading) {
                  valueLabel = 'Downloading...';
                } else if (dlState == UpdateDownloadState.paused) {
                  valueLabel = 'Resume v${update.version}';
                } else {
                  valueLabel = 'Update v${update.version}';
                }
              }
              return _SheetActionRow(
                icon: Icons.info_outline_rounded,
                title: 'App Updates',
                valueText: valueLabel,
                dotColor: dotColor,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const UpdatesScreen()),
                  );
                },
              );
            },
          ),
        ),
        const _SheetDivider(),
        ValueListenableBuilder<bool>(
          valueListenable: UpdateService().autoUpdateEnabledNotifier,
          builder: (_, autoUpd, __) => _SheetToggleRow(
            icon: Icons.system_update_rounded,
            title: 'Auto-Update',
            value: autoUpd,
            activeColor: _accentYellow,
            onChanged: UpdateService().setAutoUpdateEnabled,
          ),
        ),
        const SizedBox(height: 14),
        const _SheetSectionLabel('Preferences'),
        ValueListenableBuilder<bool>(
          valueListenable: _settings.smartNotificationsNotifier,
          builder: (_, enabled, __) => _SheetToggleRow(
            icon: Icons.notifications_none_rounded,
            title: 'Notifications',
            value: enabled,
            activeColor: _accentYellow,
            onChanged: _settings.setSmartNotifications,
          ),
        ),
        const _SheetDivider(),
        ValueListenableBuilder<bool>(
          valueListenable: _settings.autoPlayNotifier,
          builder: (_, enabled, __) => _SheetToggleRow(
            icon: Icons.autorenew_rounded,
            title: 'Auto-Play Similar Songs',
            value: enabled,
            activeColor: _accentYellow,
            onChanged: _settings.setAutoPlay,
          ),
        ),
        const _SheetDivider(),
        ValueListenableBuilder<bool>(
          valueListenable: _settings.wifiOnlyDownloadsNotifier,
          builder: (_, enabled, __) => _SheetToggleRow(
            icon: Icons.wifi_rounded,
            title: 'Wi-Fi Only Downloads',
            value: enabled,
            activeColor: _accentYellow,
            onChanged: _settings.setWifiOnlyDownloads,
          ),
        ),
        const _SheetDivider(),
        ValueListenableBuilder<bool>(
          valueListenable: _settings.dockOnLeftNotifier,
          builder: (_, onLeft, __) => _SheetDockSideRow(
            dockOnLeft: onLeft,
            activeColor: _accentYellow,
            onChanged: _settings.setDockOnLeft,
          ),
        ),
        const _SheetDivider(),
        _SheetActionRow(
          icon: Icons.shield_outlined,
          title: 'Security & Vault',
          onTap: () async {
            final navigator = Navigator.of(context);
            final unlocked = await showSecurityVaultPrompt(context);
            if (!unlocked || !mounted) return;
            navigator.push(
              MaterialPageRoute(builder: (_) => const UserSecurityScreen()),
            );
          },
        ),
        ValueListenableBuilder<CloudUserProfile?>(
          valueListenable: _cloudSync.userNotifier,
          builder: (_, user, __) {
            if (user == null || user.provider != 'email' || (user.email ?? '').isEmpty) {
              return const SizedBox.shrink();
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const _SheetDivider(),
                _SheetActionRow(
                  icon: Icons.lock_outline_rounded,
                  title: 'Change Password',
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const ChangePasswordScreen()),
                    );
                  },
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        const _SheetSectionLabel('Privacy & Legal'),
        _SheetActionRow(
          icon: Icons.privacy_tip_outlined,
          title: 'Privacy Policy',
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const PrivacyPolicyScreen(initialTab: 0),
              ),
            );
          },
        ),
        const _SheetDivider(),
        _SheetActionRow(
          icon: Icons.description_outlined,
          title: 'Terms of Use',
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const PrivacyPolicyScreen(initialTab: 1),
              ),
            );
          },
        ),
        const SizedBox(height: 22),
        const Center(
          child: Text(
            'Seeder Music • v${UpdateService.currentVersion}',
            style: TextStyle(fontSize: 11.5, color: Colors.white30),
          ),
        ),
        const SizedBox(height: 3),
        const Center(
          child: Text(
            'Developed by Pavan',
            style: TextStyle(fontSize: 10, color: Colors.white24),
          ),
        ),
        const SizedBox(height: 18),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    return Scaffold(
      backgroundColor: _bgDark,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(context, isLandscape),
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: _sheetBg,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                  border: Border(
                    top: BorderSide(color: Colors.white.withValues(alpha: 0.06), width: 0.8),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: EdgeInsets.only(
                      top: 8,
                      bottom: MediaQuery.of(context).padding.bottom + 12,
                    ),
                    child: _buildSheetContent(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetSectionLabel extends StatelessWidget {
  final String text;
  const _SheetSectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.8,
          color: Colors.white38,
        ),
      ),
    );
  }
}

class _SheetDivider extends StatelessWidget {
  const _SheetDivider();

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 0.6,
      thickness: 0.6,
      indent: 20,
      endIndent: 20,
      color: Colors.white.withValues(alpha: 0.08),
    );
  }
}

class _SheetActionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? valueText;
  final Color? dotColor;
  final VoidCallback onTap;

  const _SheetActionRow({
    required this.icon,
    required this.title,
    this.valueText,
    this.dotColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      splashColor: Colors.white10,
      highlightColor: Colors.white.withValues(alpha: 0.04),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        child: Row(
          children: [
            Icon(icon, color: Colors.white70, size: 21),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Colors.white,
                ),
              ),
            ),
            if (dotColor != null)
              Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.only(right: 8),
                decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
              ),
            if (valueText != null)
              Text(
                valueText!,
                style: const TextStyle(
                  fontSize: 13,
                  color: Colors.white54,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SheetToggleRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool value;
  final Color activeColor;
  final ValueChanged<bool> onChanged;

  const _SheetToggleRow({
    required this.icon,
    required this.title,
    required this.value,
    required this.activeColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      splashColor: Colors.white10,
      highlightColor: Colors.white.withValues(alpha: 0.04),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            Icon(icon, color: Colors.white70, size: 21),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Colors.white,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: Colors.white,
              activeTrackColor: activeColor,
              inactiveThumbColor: Colors.white,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
              trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetDockSideRow extends StatelessWidget {
  final bool dockOnLeft;
  final Color activeColor;
  final ValueChanged<bool> onChanged;

  const _SheetDockSideRow({
    required this.dockOnLeft,
    required this.activeColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      child: Row(
        children: [
          const Icon(Icons.swap_horiz_rounded, color: Colors.white70, size: 21),
          const SizedBox(width: 14),
          const Expanded(
            child: Text(
              'Player Switcher Dock',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: Colors.white,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: const Color(0xFF101012),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _DockChoiceChip(
                  label: 'Left',
                  selected: dockOnLeft,
                  activeColor: activeColor,
                  onTap: () => onChanged(true),
                ),
                _DockChoiceChip(
                  label: 'Right',
                  selected: !dockOnLeft,
                  activeColor: activeColor,
                  onTap: () => onChanged(false),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DockChoiceChip extends StatelessWidget {
  final String label;
  final bool selected;
  final Color activeColor;
  final VoidCallback onTap;

  const _DockChoiceChip({
    required this.label,
    required this.selected,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.black : Colors.white60,
          ),
        ),
      ),
    );
  }
}
