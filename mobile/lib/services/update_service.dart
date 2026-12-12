import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class AppUpdateInfo {
  final String version;
  final int buildNumber;
  final String apkUrl;
  final String notes;

  const AppUpdateInfo({
    required this.version,
    required this.buildNumber,
    required this.apkUrl,
    required this.notes,
  });

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) {
    return AppUpdateInfo(
      version: (json['version'] ?? '').toString().trim(),
      buildNumber: (json['buildNumber'] as num?)?.toInt() ?? 0,
      apkUrl: (json['apkUrl'] ?? '').toString().trim(),
      notes: (json['notes'] ?? '').toString().trim(),
    );
  }
}

class UpdateService {
  static const String currentVersion = '1.6.0';
  static const int currentBuildNumber = 2;
  static const String _manifestUrl = 'https://seeder-07.vercel.app/version.json';
  static const MethodChannel _channel = MethodChannel('com.seeder.seeder_player/updater');

  static final UpdateService _instance = UpdateService._internal();
  factory UpdateService() => _instance;
  UpdateService._internal();

  final ValueNotifier<AppUpdateInfo?> availableUpdateNotifier =
      ValueNotifier<AppUpdateInfo?>(null);
  final ValueNotifier<bool> isCheckingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isDownloadingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<double> downloadProgressNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<String?> statusMessageNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<DateTime?> lastCheckedAtNotifier = ValueNotifier<DateTime?>(null);

  bool _silentChecked = false;

  Future<void> checkOnStartup() async {
    if (_silentChecked) return;
    _silentChecked = true;
    await checkForUpdates(silent: true);
  }

  Future<AppUpdateInfo?> checkForUpdates({bool silent = false}) async {
    if (isCheckingNotifier.value) return availableUpdateNotifier.value;
    isCheckingNotifier.value = true;
    if (!silent) statusMessageNotifier.value = null;

    try {
      final res = await http
          .get(
            Uri.parse('$_manifestUrl?t=${DateTime.now().millisecondsSinceEpoch}'),
            headers: const {'Cache-Control': 'no-cache'},
          )
          .timeout(const Duration(seconds: 6));

      if (res.statusCode != 200) {
        if (!silent) statusMessageNotifier.value = 'Could not check updates right now.';
        return null;
      }

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final info = AppUpdateInfo.fromJson(data);
      lastCheckedAtNotifier.value = DateTime.now();

      final hasNewBuild = info.buildNumber > currentBuildNumber;
      final hasNewVersion =
          info.version.isNotEmpty && info.version != currentVersion && info.buildNumber >= currentBuildNumber;

      if ((hasNewBuild || hasNewVersion) && info.apkUrl.isNotEmpty) {
        availableUpdateNotifier.value = info;
        if (!silent) statusMessageNotifier.value = 'Update v${info.version} is ready to download.';
        return info;
      } else {
        availableUpdateNotifier.value = null;
        if (!silent) statusMessageNotifier.value = 'You are on the latest version (v$currentVersion).';
        return null;
      }
    } catch (_) {
      if (!silent) statusMessageNotifier.value = 'Check your internet connection and try again.';
      return null;
    } finally {
      isCheckingNotifier.value = false;
    }
  }

  /// Download the APK directly inside Seeder with live progress and trigger Android's native installer.
  Future<bool> downloadAndInstallUpdate(AppUpdateInfo update) async {
    if (isDownloadingNotifier.value) return false;
    isDownloadingNotifier.value = true;
    downloadProgressNotifier.value = 0.0;
    statusMessageNotifier.value = 'Downloading v${update.version}...';

    final client = http.Client();
    IOSink? sink;
    try {
      final request = http.Request('GET', Uri.parse(update.apkUrl));
      final response = await client.send(request).timeout(const Duration(seconds: 20));

      if (response.statusCode == 404) {
        statusMessageNotifier.value = 'Update file is not uploaded yet.';
        return false;
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        statusMessageNotifier.value = 'Download failed (HTTP ${response.statusCode}).';
        return false;
      }

      final cacheDir = await getTemporaryDirectory();
      final apkFile = File('${cacheDir.path}/seeder-update-v${update.version}.apk');
      if (apkFile.existsSync()) apkFile.deleteSync();

      final totalBytes = response.contentLength ?? 0;
      int received = 0;
      sink = apkFile.openWrite();

      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (totalBytes > 0) {
          downloadProgressNotifier.value = (received / totalBytes).clamp(0.0, 1.0);
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      downloadProgressNotifier.value = 1.0;
      statusMessageNotifier.value = 'Opening installer...';

      final installed = await _channel.invokeMethod<bool>('installApk', {'path': apkFile.path});
      if (installed != true) {
        statusMessageNotifier.value = 'Could not launch installer.';
        return false;
      }
      statusMessageNotifier.value = 'Ready to install v${update.version}.';
      return true;
    } catch (_) {
      statusMessageNotifier.value = 'Download failed. Check your internet and try again.';
      return false;
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      client.close();
      isDownloadingNotifier.value = false;
    }
  }
}
