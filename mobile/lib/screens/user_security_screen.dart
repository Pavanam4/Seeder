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

/// User Security Vault styled consistently with SettingsScreen.
class UserSecurityScreen extends StatefulWidget {
  const UserSecurityScreen({super.key});

  @override
  State<UserSecurityScreen> createState() => _UserSecurityScreenState();
}

class _UserSecurityScreenState extends State<UserSecurityScreen> {
  static const Color _bgDark = Color(0xFF0B0B0D);
  static const Color _sheetBg = Color(0xFF19191B);
  static const Color _sheetPopupBg = Color(0xFF1E1E22);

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
          backgroundColor: _sheetPopupBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Row(
            children: [
              Icon(Icons.check_circle_rounded, color: AppTheme.accent, size: 22),
              SizedBox(width: 10),
              Text(
                'Export Complete',
                style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          content: Text(
            'Saved to ${result.path} and copied to clipboard.\n\n'
            '${result.summary.playlistsCount} playlists • ${result.summary.likedCount} likes • '
            '${result.summary.recentCount} played • ${result.summary.artistWeightsCount} artist weights',
            style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.45),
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
      backgroundColor: _sheetPopupBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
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
                  'Migrate or Restore Music Data',
                  style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: const Icon(Icons.folder_open_rounded, color: AppTheme.accent),
                title: const Text('Choose .json File', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                subtitle: const Text('Pick exported file from Downloads', style: TextStyle(color: Colors.white54, fontSize: 12)),
                onTap: () => Navigator.of(ctx).pop('file'),
              ),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                leading: const Icon(Icons.paste_rounded, color: Colors.white70),
                title: const Text('Paste Backup Text', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                subtitle: const Text('Restore directly from clipboard JSON', style: TextStyle(color: Colors.white54, fontSize: 12)),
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
        backgroundColor: _sheetPopupBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Paste Backup JSON', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        content: TextField(
          controller: controller,
          maxLines: 6,
          style: const TextStyle(color: Colors.white, fontSize: 12),
          decoration: InputDecoration(
            hintText: '{"app": "Seeder.play", ...}',
            hintStyle: const TextStyle(color: Colors.white38),
            filled: true,
            fillColor: Colors.black26,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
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
        backgroundColor: _sheetPopupBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Import Backup', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 17)),
        content: Text(
          'Source: ${preview.sourceName}\n'
          'Language: ${preview.language}\n\n'
          '• ${preview.playlistsCount} playlists\n'
          '• ${preview.likedCount} liked songs\n'
          '• ${preview.recentCount} played tracks\n'
          '• ${preview.searchesCount} search seeds & ${preview.artistWeightsCount} artist weights',
          style: const TextStyle(color: Colors.white70, fontSize: 13, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel', style: TextStyle(color: Colors.white38)),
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
        content: Text(enable ? 'Account guard enabled.' : 'Account guard turned off.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _cloudSync.userNotifier.value;
    final summary = _liveSummary;
    final backupLine = summary != null
        ? '${summary.playlistsCount} playlists · ${summary.likedCount} likes · ${summary.recentCount} played'
        : 'Protected vault & music backup';

    return Scaffold(
      backgroundColor: _bgDark,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top dark header matching SettingsScreen structure
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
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
                      const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Unlocked',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: Colors.white54,
                            ),
                          ),
                          SizedBox(width: 6),
                          Icon(Icons.lock_open_rounded, size: 16, color: AppTheme.accent),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const CircleAvatar(
                    radius: 28,
                    backgroundColor: Color(0xFF262629),
                    child: Icon(Icons.shield_outlined, size: 26, color: Colors.white70),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    user?.displayName ?? 'Security Vault',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    backupLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: Colors.white54),
                  ),
                ],
              ),
            ),

            // Main rounded dark sheet matching SettingsScreen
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
                      bottom: MediaQuery.of(context).padding.bottom + 24,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _VaultSectionLabel('Music Backup & Migrate'),
                        _VaultActionRow(
                          icon: Icons.upload_file_outlined,
                          title: 'Export Music Data',
                          valueText: _busyExport ? 'Exporting...' : 'Save JSON',
                          onTap: _busyExport ? () {} : _exportData,
                        ),
                        const _VaultDivider(),
                        _VaultActionRow(
                          icon: Icons.move_to_inbox_outlined,
                          title: 'Import / Restore Data',
                          valueText: _busyImport ? 'Importing...' : 'File or JSON',
                          onTap: _busyImport ? () {} : _startImportFlow,
                        ),
                        const _VaultDivider(),
                        _VaultActionRow(
                          icon: Icons.copy_all_outlined,
                          title: 'Copy Backup Text',
                          onTap: _copyExportJsonOnly,
                        ),

                        const SizedBox(height: 14),
                        const _VaultSectionLabel('Security & Sessions'),
                        _VaultActionRow(
                          icon: Icons.password_rounded,
                          title: _hasLogoutKey ? 'Change Security Key' : 'Set Security Key',
                          valueText: _hasLogoutKey ? 'Active' : 'Not set',
                          valueColor: _hasLogoutKey ? AppTheme.accent : null,
                          onTap: _changeLogoutKey,
                        ),
                        const _VaultDivider(),
                        _VaultToggleRow(
                          icon: Icons.phonelink_lock_rounded,
                          title: 'Keep Account After Reset',
                          subtitle: 'Auto-restore after Clear Data',
                          value: _deviceBindingActive,
                          onChanged: user == null ? null : _toggleDeviceBinding,
                        ),
                        const _VaultDivider(),
                        ValueListenableBuilder<bool>(
                          valueListenable: _settings.smartNotificationsNotifier,
                          builder: (_, enabled, __) => _VaultToggleRow(
                            icon: Icons.notifications_none_rounded,
                            title: 'Smart Music Alerts',
                            subtitle: 'Max 1 pick/day, quiet at night',
                            value: enabled,
                            onChanged: (v) => _settings.setSmartNotifications(v),
                          ),
                        ),
                        const _VaultDivider(),
                        _VaultActionRow(
                          icon: Icons.devices_rounded,
                          title: 'Active Devices',
                          valueText: 'Manage',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const DevicesScreen()),
                          ),
                        ),
                        const _VaultDivider(),
                        _VaultActionRow(
                          icon: Icons.cleaning_services_outlined,
                          title: 'Clear Search History',
                          onTap: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            await StorageService().saveRecentSearchesList(const []);
                            MusicService().clearStreamCache();
                            await _loadVaultStatus();
                            if (!mounted) return;
                            messenger.showSnackBar(
                              const SnackBar(content: Text('Search history & cache cleared.')),
                            );
                          },
                        ),
                      ],
                    ),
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

class _VaultSectionLabel extends StatelessWidget {
  final String text;
  const _VaultSectionLabel(this.text);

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

class _VaultDivider extends StatelessWidget {
  const _VaultDivider();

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

class _VaultActionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? valueText;
  final Color? valueColor;
  final VoidCallback onTap;

  const _VaultActionRow({
    required this.icon,
    required this.title,
    this.valueText,
    this.valueColor,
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
            if (valueText != null)
              Text(
                valueText!,
                style: TextStyle(
                  fontSize: 13,
                  color: valueColor ?? Colors.white54,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _VaultToggleRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _VaultToggleRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      splashColor: Colors.white10,
      highlightColor: Colors.white.withValues(alpha: 0.04),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            Icon(icon, color: Colors.white70, size: 21),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 12.5, color: Colors.white54),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: Colors.white,
              activeTrackColor: AppTheme.accent,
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
