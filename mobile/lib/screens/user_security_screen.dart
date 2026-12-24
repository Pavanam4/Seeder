import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/app_settings_service.dart';
import '../services/cloud_sync_service.dart';
import '../services/device_session_service.dart';
import '../services/logout_lock_service.dart';
import '../services/music_data_backup_service.dart';
import '../services/music_service.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';
import 'devices_screen.dart';
import 'logout_key_screen.dart';

/// Sleek minimal User Security Vault (opened only after password / security-key gate).
class UserSecurityScreen extends StatefulWidget {
  const UserSecurityScreen({super.key});

  @override
  State<UserSecurityScreen> createState() => _UserSecurityScreenState();
}

class _UserSecurityScreenState extends State<UserSecurityScreen> {
  final CloudSyncService _cloudSync = CloudSyncService();
  final MusicDataBackupService _backup = MusicDataBackupService();
  final DeviceSessionService _deviceSession = DeviceSessionService();
  final AppSettingsService _settings = AppSettingsService();

  MusicBackupSummary? _liveSummary;
  bool _deviceBindingActive = false;
  bool _hasLogoutKey = false;
  bool _busyExport = false;
  bool _busyImport = false;

  @override
  void initState() {
    super.initState();
    _loadVaultStatus();
  }

  Future<void> _loadVaultStatus() async {
    final user = _cloudSync.userNotifier.value;
    final summary = await _backup.buildExportBundle();
    await _deviceSession.getOrCreateDeviceId();
    final bindingOn = await _deviceSession.hasPersistentDeviceBinding();
    final hasKey = user != null ? await LogoutLockService().hasLogoutKey(user.id) : false;

    if (!mounted) return;
    setState(() {
      _liveSummary = summary;
      _deviceBindingActive = bindingOn;
      _hasLogoutKey = hasKey;
    });
  }

  Future<void> _exportData() async {
    if (_busyExport) return;
    setState(() => _busyExport = true);
    try {
      final result = await _backup.exportToDownloads();
      if (!mounted) return;
      await Clipboard.setData(ClipboardData(text: result.summary.jsonString));
      if (!mounted) return;
      _loadVaultStatus();
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF141316),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Row(
            children: [
              Icon(Icons.check_circle_rounded, color: Color(0xFF4ADE80), size: 22),
              SizedBox(width: 10),
              Text(
                'Export Complete',
                style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          content: Text(
            'Saved to ${result.path} and copied to clipboard.\n\n'
            '${result.summary.playlistsCount} playlists • ${result.summary.likedCount} likes • '
            '${result.summary.recentCount} played • ${result.summary.artistWeightsCount} artist weights',
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Done', style: TextStyle(color: AppTheme.accent, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not export backup file. Try again.')),
      );
    } finally {
      if (mounted) setState(() => _busyExport = false);
    }
  }

  Future<void> _copyExportJsonOnly() async {
    final summary = await _backup.buildExportBundle();
    await Clipboard.setData(ClipboardData(text: summary.jsonString));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Music data JSON copied to clipboard.')),
    );
  }

  Future<void> _startImportFlow() async {
    if (_busyImport) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF141316),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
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
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const Text(
                'Migrate or Restore Music Data',
                style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                tileColor: Colors.white.withValues(alpha: 0.05),
                leading: const Icon(Icons.folder_open_rounded, color: AppTheme.accent),
                title: const Text('Choose .json File', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                subtitle: const Text('Pick exported file from Downloads', style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                onTap: () => Navigator.of(ctx).pop('file'),
              ),
              const SizedBox(height: 10),
              ListTile(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                tileColor: Colors.white.withValues(alpha: 0.05),
                leading: const Icon(Icons.paste_rounded, color: Color(0xFF4ADE80)),
                title: const Text('Paste Backup Text', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                subtitle: const Text('Restore directly from clipboard JSON', style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                onTap: () => Navigator.of(ctx).pop('paste'),
              ),
            ],
          ),
        ),
      ),
    );

    if (choice == null || !mounted) return;
    String? rawJson;
    if (choice == 'file') {
      rawJson = await _backup.pickBackupFile();
    } else if (choice == 'paste') {
      rawJson = await _askPasteBackupDialog();
    }
    if (rawJson == null || rawJson.trim().isEmpty || !mounted) return;

    try {
      final preview = _backup.parsePreview(rawJson);
      final mode = await _confirmImportPreviewDialog(preview);
      if (mode == null || !mounted) return;

      setState(() => _busyImport = true);
      await _backup.importBundle(rawJson, merge: mode == 'merge');
      await _loadVaultStatus();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Music data & algorithm imported and synced!')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Invalid backup file or JSON format.')),
      );
    } finally {
      if (mounted) setState(() => _busyImport = false);
    }
  }

  Future<String?> _askPasteBackupDialog() async {
    final controller = TextEditingController();
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (clip?.text != null && clip!.text!.trim().startsWith('{')) {
      controller.text = clip.text!;
    }
    if (!mounted) return null;
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141316),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('Paste Backup JSON', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
        content: TextField(
          controller: controller,
          maxLines: 6,
          style: const TextStyle(color: Colors.white, fontSize: 12),
          decoration: InputDecoration(
            hintText: '{"app": "Seeder.play", ...}',
            hintStyle: const TextStyle(color: AppTheme.textMuted),
            filled: true,
            fillColor: Colors.black26,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.accent, foregroundColor: Colors.black),
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Preview', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    controller.dispose();
    return res;
  }

  Future<String?> _confirmImportPreviewDialog(MusicBackupSummary preview) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF141316),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('Import Backup', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17)),
        content: Text(
          'Source: ${preview.sourceName}\n'
          'Language: ${preview.language}\n\n'
          '• ${preview.playlistsCount} playlists\n'
          '• ${preview.likedCount} liked songs\n'
          '• ${preview.recentCount} played tracks\n'
          '• ${preview.searchesCount} search seeds & ${preview.artistWeightsCount} artist weights',
          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('replace'),
            child: const Text('Replace', style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.w700)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.accent, foregroundColor: Colors.black),
            onPressed: () => Navigator.of(ctx).pop('merge'),
            child: const Text('Merge & Sync', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Future<void> _changeLogoutKey() async {
    final user = _cloudSync.userNotifier.value;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign in first to configure a security key.')),
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (routeCtx) => LogoutKeySetupScreen(
          userId: user.id,
          onSaved: () {
            if (routeCtx.mounted) Navigator.of(routeCtx).pop();
          },
        ),
      ),
    );
    _loadVaultStatus();
  }

  Future<void> _toggleDeviceBinding(bool enable) async {
    final user = _cloudSync.userNotifier.value;
    if (user == null) return;
    if (enable) {
      final hash = await LogoutLockService().getStoredHash(user.id);
      await _deviceSession.savePersistentDeviceBinding(user, logoutKeyHash: hash);
    } else {
      await _deviceSession.clearPersistentDeviceBinding();
    }
    await _loadVaultStatus();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          enable ? 'Account guard enabled.' : 'Account guard turned off.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _cloudSync.userNotifier.value;
    final summary = _liveSummary;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0C),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'User Security',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 6, 18, 36),
        children: [
          // Clean Identity Pill Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: const Color(0xFF141316),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppTheme.accent.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.verified_user_rounded, color: AppTheme.accent, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.displayName ?? 'Guest Mode',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        user?.email ?? (user != null ? 'Signed In' : 'Not signed in'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.lock_open_rounded, color: AppTheme.accent, size: 18),
              ],
            ),
          ),

          const SizedBox(height: 20),
          const _SectionHeader('Account & Protection'),
          const Row(
            children: [
              Expanded(
                child: _SpecCard(
                  icon: Icons.cloud_done_rounded,
                  title: 'Library Sync',
                  value: 'Connected',
                  caption: 'Saved to account',
                ),
              ),
              SizedBox(width: 10),
              Expanded(
                child: _SpecCard(
                  icon: Icons.verified_user_rounded,
                  title: 'Privacy',
                  value: 'Protected',
                  caption: 'Private sign-in',
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _SpecCard(
                  icon: Icons.key_rounded,
                  title: 'Security Key',
                  value: _hasLogoutKey ? 'Active' : 'Not Set',
                  caption: _hasLogoutKey ? 'Sign-out lock active' : 'Tap below to set',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _SpecCard(
                  icon: Icons.smartphone_rounded,
                  title: 'Device Guard',
                  value: _deviceBindingActive ? 'Active' : 'Standard',
                  caption: _deviceBindingActive ? 'Stays signed in' : 'Tap below to enable',
                ),
              ),
            ],
          ),

          const SizedBox(height: 22),
          const _SectionHeader('Music Backup & Restore'),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF141316),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (summary != null)
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _CountChip('${summary.playlistsCount} Playlists'),
                      _CountChip('${summary.likedCount} Likes'),
                      _CountChip('${summary.recentCount} History'),
                      _CountChip('${summary.artistWeightsCount + summary.searchesCount} Taste Picks'),
                    ],
                  )
                else
                  const Text(
                    'Loading music backup summary...',
                    style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                  ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.accent,
                          foregroundColor: Colors.black,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: const StadiumBorder(),
                        ),
                        icon: _busyExport
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                              )
                            : const Icon(Icons.upload_file_rounded, size: 18),
                        label: const Text('Export Data', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                        onPressed: _busyExport ? null : _exportData,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1F1D22),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: const StadiumBorder(),
                        ),
                        icon: _busyImport
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.accent),
                              )
                            : const Icon(Icons.move_to_inbox_rounded, size: 18, color: Color(0xFF4ADE80)),
                        label: const Text('Import / Migrate', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                        onPressed: _busyImport ? null : _startImportFlow,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: GestureDetector(
                    onTap: _copyExportJsonOnly,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                      child: Text(
                        'Copy backup text',
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 11.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          const _SectionHeader('Security Settings'),
          _ControlTile(
            icon: Icons.password_rounded,
            title: _hasLogoutKey ? 'Change Security Key' : 'Set Security Key',
            subtitle: 'Protects sign-out & vault access',
            onTap: _changeLogoutKey,
          ),
          _SwitchTile(
            icon: Icons.phonelink_lock_rounded,
            title: 'Keep Account After Reset',
            subtitle: 'Auto-restore account after Clear Data',
            value: _deviceBindingActive,
            onChanged: user == null ? null : _toggleDeviceBinding,
          ),
          ValueListenableBuilder<bool>(
            valueListenable: _settings.smartNotificationsNotifier,
            builder: (_, enabled, __) => _SwitchTile(
              icon: Icons.notifications_paused_rounded,
              title: 'Smart Music Alerts',
              subtitle: 'Max 1 pick/day, quiet at night',
              value: enabled,
              onChanged: (v) => _settings.setSmartNotifications(v),
            ),
          ),
          _ControlTile(
            icon: Icons.devices_rounded,
            title: 'Active Devices',
            subtitle: 'Manage phones & web sessions',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const DevicesScreen()),
            ),
          ),
          _ControlTile(
            icon: Icons.cleaning_services_rounded,
            title: 'Clear Search History',
            subtitle: 'Reset saved searches on this device',
            onTap: () async {
              await StorageService().saveRecentSearchesList(const []);
              MusicService().clearStreamCache();
              await _loadVaultStatus();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Search history & cache cleared.')),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
      child: Text(
        title.toUpperCase(),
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

class _SpecCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final String caption;

  const _SpecCard({
    required this.icon,
    required this.title,
    required this.value,
    required this.caption,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF141316),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppTheme.accent, size: 19),
          const SizedBox(height: 10),
          Text(title, style: const TextStyle(color: AppTheme.textMuted, fontSize: 11, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800)),
          const SizedBox(height: 1),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  final String text;
  const _CountChip(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: const TextStyle(color: AppTheme.textSecondary, fontSize: 11.5, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _ControlTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _ControlTile({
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
        leading: Icon(icon, color: AppTheme.accent, size: 21),
        title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
        trailing: const Icon(Icons.chevron_right_rounded, color: AppTheme.textMuted),
        onTap: onTap,
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _SwitchTile({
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
        secondary: Icon(icon, color: AppTheme.accent, size: 21),
        title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle, style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
        activeThumbColor: Colors.white,
        activeTrackColor: AppTheme.accent,
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}
