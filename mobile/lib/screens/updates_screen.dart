import 'package:flutter/material.dart';
import '../services/update_service.dart';
import '../theme/app_theme.dart';

class UpdatesScreen extends StatefulWidget {
  const UpdatesScreen({super.key});

  @override
  State<UpdatesScreen> createState() => _UpdatesScreenState();
}

class _UpdatesScreenState extends State<UpdatesScreen> {
  final UpdateService _updates = UpdateService();

  @override
  void initState() {
    super.initState();
    final current = _updates.availableUpdateNotifier.value;
    if (current != null) {
      _updates.syncCachedUpdateState(current);
    }
    _updates.checkForUpdates(silent: false);
  }

  Widget _buildDownloadControls(AppUpdateInfo update) {
    return ValueListenableBuilder<UpdateDownloadState>(
      valueListenable: _updates.downloadStateNotifier,
      builder: (_, dlState, __) => ValueListenableBuilder<double>(
        valueListenable: _updates.downloadProgressNotifier,
        builder: (_, progress, __) => ValueListenableBuilder<int>(
          valueListenable: _updates.downloadedBytesNotifier,
          builder: (_, dlBytes, __) => ValueListenableBuilder<int>(
            valueListenable: _updates.totalBytesNotifier,
            builder: (_, totalBytes, __) {
              final dlMb = (dlBytes / (1024 * 1024)).toStringAsFixed(1);
              final effLabel = _updates.effectiveSizeLabelNotifier.value;
              final fallbackLabel = effLabel.isNotEmpty ? effLabel : update.sizeLabel;
              final totalMb = totalBytes > 0
                  ? (totalBytes / (1024 * 1024)).toStringAsFixed(1)
                  : fallbackLabel.replaceAll(' MB', '');
              final pct = (progress * 100).round();

              if (dlState == UpdateDownloadState.downloading) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: LinearProgressIndicator(
                        value: progress > 0 ? progress : null,
                        minHeight: 8,
                        backgroundColor: Colors.white12,
                        valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      progress > 0
                          ? 'Downloading • $pct% ($dlMb${totalMb.isNotEmpty ? ' / $totalMb MB' : ' MB'})'
                          : 'Connecting to download...',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: const StadiumBorder(),
                        ),
                        icon: const Icon(Icons.pause_rounded, size: 19),
                        label: const Text(
                          'Pause Download',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                        onPressed: () => _updates.pauseDownload(),
                      ),
                    ),
                  ],
                );
              }

              if (dlState == UpdateDownloadState.paused) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: LinearProgressIndicator(
                        value: progress > 0 ? progress : 0.02,
                        minHeight: 8,
                        backgroundColor: Colors.white12,
                        valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accent),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Paused at $pct% • $dlMb${totalMb.isNotEmpty ? ' / $totalMb MB' : ' MB'} saved',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.accent,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFF141316),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: const StadiumBorder(),
                            ),
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: const Text(
                              'Resume Download',
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                            ),
                            onPressed: () => _updates.downloadAndInstallUpdate(update),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Cancel saved partial download',
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.white.withValues(alpha: 0.08),
                            foregroundColor: Colors.white70,
                          ),
                          icon: const Icon(Icons.delete_outline_rounded),
                          onPressed: () => _updates.discardCachedUpdate(update),
                        ),
                      ],
                    ),
                  ],
                );
              }

              if (dlState == UpdateDownloadState.downloaded) {
                return ValueListenableBuilder<bool>(
                  valueListenable: _updates.installHadAttemptNotifier,
                  builder: (_, hadAttempt, __) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (hadAttempt) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: AppTheme.accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppTheme.accent.withValues(alpha: 0.32)),
                          ),
                          child: const Text(
                            'Update could not finish? Tap Install Update to retry without re-downloading. If Android showed a package conflict, uninstall the older build once then install again.',
                            style: TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 11.5,
                              height: 1.38,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4ADE80),
                            foregroundColor: const Color(0xFF0A0A0C),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: const StadiumBorder(),
                          ),
                          icon: const Icon(Icons.install_mobile_rounded),
                          label: Text(
                            'Install Update (v${update.version})',
                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                          ),
                          onPressed: () => _updates.installDownloadedUpdate(update),
                        ),
                      ),
                    ],
                  ),
                );
              }

              return ValueListenableBuilder<String>(
                valueListenable: _updates.effectiveSizeLabelNotifier,
                builder: (_, resolvedSize, __) {
                  final shownSize = resolvedSize.isNotEmpty ? resolvedSize : update.sizeLabel;
                  return SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF141316),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.download_rounded),
                      label: Text(
                        'Get Update (v${update.version}${shownSize.isNotEmpty ? ' • $shownSize' : ''})',
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                      ),
                      onPressed: () => _updates.downloadAndInstallUpdate(update),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0C),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text(
          'Updates',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
        ),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: ValueListenableBuilder<AppUpdateInfo?>(
        valueListenable: _updates.availableUpdateNotifier,
        builder: (context, update, _) => ValueListenableBuilder<bool>(
          valueListenable: _updates.isCheckingNotifier,
          builder: (context, checking, _) => ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
            children: [
              // Version Status Card
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      (update != null ? AppTheme.accent : const Color(0xFFFBBF24))
                          .withValues(alpha: 0.22),
                      const Color(0xFF141316),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: update != null
                              ? const Icon(
                                  Icons.system_update_rounded,
                                  color: AppTheme.accent,
                                  size: 28,
                                )
                              : Image.asset(
                                  'assets/branding/seeder_mark.png',
                                  width: 28,
                                  height: 28,
                                  fit: BoxFit.contain,
                                ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                update != null
                                    ? 'Update available • v${update.version}'
                                    : 'Seeder is up to date',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 3),
                              ValueListenableBuilder<String>(
                                valueListenable: _updates.effectiveSizeLabelNotifier,
                                builder: (_, effSize, __) {
                                  final shownSize = effSize.isNotEmpty
                                      ? effSize
                                      : (update?.sizeLabel ?? '');
                                  return Text(
                                    'Installed: v${UpdateService.currentVersion} (build ${UpdateService.currentBuildNumber})${update != null && shownSize.isNotEmpty ? ' • Update size: $shownSize' : ''}',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppTheme.textSecondary,
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (update != null && update.notes.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      const Text(
                        "WHAT'S NEW",
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                          color: AppTheme.textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        update.notes,
                        style: const TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    if (update != null) _buildDownloadControls(update),
                    if (update != null) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'Downloads pause automatically if you close the app and stay saved for installation even if an install conflict happens.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11.5,
                          height: 1.4,
                          color: AppTheme.textMuted,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: const StadiumBorder(),
                        ),
                        icon: checking
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.refresh_rounded, color: Colors.white),
                        label: Text(
                          checking ? 'Checking...' : 'Check for Updates',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                        ),
                        onPressed: checking ? null : () => _updates.checkForUpdates(silent: false),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),
              ValueListenableBuilder<bool>(
                valueListenable: _updates.autoUpdateEnabledNotifier,
                builder: (_, autoUpd, __) => Container(
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceLight,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: SwitchListTile(
                    value: autoUpd,
                    activeThumbColor: const Color(0xFFFFD400),
                    title: const Text(
                      'Auto-Update',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14.5),
                    ),
                    subtitle: const Text(
                      'Automatically download updates when a new version is released',
                      style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                    ),
                    onChanged: _updates.setAutoUpdateEnabled,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              ValueListenableBuilder<String?>(
                valueListenable: _updates.statusMessageNotifier,
                builder: (_, msg, __) {
                  if (msg == null || msg.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      msg,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                    ),
                  );
                },
              ),

              const SizedBox(height: 22),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFF141316),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.info_outline_rounded, color: AppTheme.textMuted, size: 20),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Direct updates keep all your saved downloads, playlists, and login session intact.',
                        style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
