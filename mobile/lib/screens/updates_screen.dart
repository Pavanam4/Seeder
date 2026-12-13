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
    _updates.checkForUpdates(silent: false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A10),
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
                      (update != null ? AppTheme.accent : const Color(0xFF1DB954))
                          .withValues(alpha: 0.22),
                      const Color(0xFF14131E),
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
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(
                            update != null
                                ? Icons.system_update_rounded
                                : Icons.verified_rounded,
                            color: update != null ? AppTheme.accent : const Color(0xFF1DB954),
                            size: 28,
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
                              Text(
                                'Installed: v${UpdateService.currentVersion} (build ${UpdateService.currentBuildNumber})${update != null && update.sizeLabel.isNotEmpty ? ' • Size: ${update.sizeLabel}' : ''}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppTheme.textSecondary,
                                ),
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
                    if (update != null)
                      ValueListenableBuilder<bool>(
                        valueListenable: _updates.isDownloadingNotifier,
                        builder: (_, downloading, __) => ValueListenableBuilder<double>(
                          valueListenable: _updates.downloadProgressNotifier,
                          builder: (_, progress, __) {
                            if (downloading) {
                              final pct = (progress * 100).round();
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
                                        ? 'Downloading inside Seeder • $pct%'
                                        : 'Connecting to download...',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              );
                            }
                            return SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: const Color(0xFF14131E),
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: const StadiumBorder(),
                                ),
                                icon: const Icon(Icons.download_rounded),
                                label: Text(
                                  'Get Update (v${update.version}${update.sizeLabel.isNotEmpty ? ' • ${update.sizeLabel}' : ''})',
                                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
                                ),
                                onPressed: () => _updates.downloadAndInstallUpdate(update),
                              ),
                            );
                          },
                        ),
                      ),
                    if (update != null) const SizedBox(height: 10),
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
                  color: const Color(0xFF14131E),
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
