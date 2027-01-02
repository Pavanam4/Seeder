import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum UpdateDownloadState { none, downloading, paused, downloaded }

class UpdatePatchInfo {
  final int fromBuild;
  final String fromSha256;
  final String abi;
  final String patchUrl;
  final String sizeLabel;
  final String targetSha256;

  const UpdatePatchInfo({
    required this.fromBuild,
    required this.fromSha256,
    required this.abi,
    required this.patchUrl,
    this.sizeLabel = '',
    this.targetSha256 = '',
  });

  factory UpdatePatchInfo.fromJson(Map<String, dynamic> json) {
    return UpdatePatchInfo(
      fromBuild: (json['fromBuild'] as num?)?.toInt() ?? 0,
      fromSha256: (json['fromSha256'] ?? '').toString().trim(),
      abi: (json['abi'] ?? '').toString().trim(),
      patchUrl: (json['patchUrl'] ?? '').toString().trim(),
      sizeLabel: (json['sizeMB'] ?? json['patchSizeMB'] ?? '').toString().trim(),
      targetSha256: (json['targetSha256'] ?? '').toString().trim(),
    );
  }
}

class AppUpdateInfo {
  final String version;
  final int buildNumber;
  final String apkUrl;
  final String notes;
  final String sizeLabel;
  final Map<String, String> abiUrls;
  final Map<String, String> abiSizes;
  final List<UpdatePatchInfo> patches;

  const AppUpdateInfo({
    required this.version,
    required this.buildNumber,
    required this.apkUrl,
    required this.notes,
    this.sizeLabel = '',
    this.abiUrls = const {},
    this.abiSizes = const {},
    this.patches = const [],
  });

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) {
    final abiUrls = <String, String>{};
    if (json['abiUrls'] is Map) {
      (json['abiUrls'] as Map).forEach((k, v) {
        final s = v?.toString().trim() ?? '';
        if (s.isNotEmpty) abiUrls[k.toString().trim()] = s;
      });
    }
    final abiSizes = <String, String>{};
    if (json['abiSizes'] is Map) {
      (json['abiSizes'] as Map).forEach((k, v) {
        final s = v?.toString().trim() ?? '';
        if (s.isNotEmpty) abiSizes[k.toString().trim()] = s;
      });
    }
    final patches = <UpdatePatchInfo>[];
    if (json['patches'] is List) {
      for (final p in json['patches'] as List) {
        if (p is Map) {
          final parsed = UpdatePatchInfo.fromJson(Map<String, dynamic>.from(p));
          if (parsed.patchUrl.isNotEmpty) patches.add(parsed);
        }
      }
    }
    final flatPatchUrl = (json['patchUrl'] ?? '').toString().trim();
    if (flatPatchUrl.isNotEmpty) {
      patches.add(
        UpdatePatchInfo(
          fromBuild: (json['patchFromBuild'] as num?)?.toInt() ?? 0,
          fromSha256: (json['patchFromSha256'] ?? '').toString().trim(),
          abi: (json['patchAbi'] ?? '').toString().trim(),
          patchUrl: flatPatchUrl,
          sizeLabel: (json['patchSizeMB'] ?? '').toString().trim(),
          targetSha256: (json['patchTargetSha256'] ?? '').toString().trim(),
        ),
      );
    }

    return AppUpdateInfo(
      version: (json['version'] ?? '').toString().trim(),
      buildNumber: (json['buildNumber'] as num?)?.toInt() ?? 0,
      apkUrl: (json['apkUrl'] ?? '').toString().trim(),
      notes: (json['notes'] ?? '').toString().trim(),
      sizeLabel: (json['sizeMB'] ?? json['apkSize'] ?? '').toString().trim(),
      abiUrls: abiUrls,
      abiSizes: abiSizes,
      patches: patches,
    );
  }

  factory AppUpdateInfo.fromFirestoreFields(Map<String, dynamic> fields) {
    String getStr(String k) => (fields[k]?['stringValue'] ?? '').toString().trim();
    int getInt(String k) => int.tryParse((fields[k]?['integerValue'] ?? '').toString()) ?? 0;

    final abiUrls = <String, String>{};
    final abiSizes = <String, String>{};
    final patches = <UpdatePatchInfo>[];
    try {
      final rawAbiUrls = getStr('abiUrlsJson');
      if (rawAbiUrls.isNotEmpty) {
        final decoded = jsonDecode(rawAbiUrls);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            final s = v?.toString().trim() ?? '';
            if (s.isNotEmpty) abiUrls[k.toString().trim()] = s;
          });
        }
      }
      final rawAbiSizes = getStr('abiSizesJson');
      if (rawAbiSizes.isNotEmpty) {
        final decoded = jsonDecode(rawAbiSizes);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            final s = v?.toString().trim() ?? '';
            if (s.isNotEmpty) abiSizes[k.toString().trim()] = s;
          });
        }
      }
      final rawPatches = getStr('patchesJson');
      if (rawPatches.isNotEmpty) {
        final decoded = jsonDecode(rawPatches);
        if (decoded is List) {
          for (final p in decoded) {
            if (p is Map) {
              final parsed = UpdatePatchInfo.fromJson(Map<String, dynamic>.from(p));
              if (parsed.patchUrl.isNotEmpty) patches.add(parsed);
            }
          }
        }
      }
    } catch (_) {}

    final flatPatchUrl = getStr('patchUrl');
    if (flatPatchUrl.isNotEmpty) {
      patches.add(
        UpdatePatchInfo(
          fromBuild: getInt('patchFromBuild'),
          fromSha256: getStr('patchFromSha256'),
          abi: getStr('patchAbi'),
          patchUrl: flatPatchUrl,
          sizeLabel: getStr('patchSizeMB'),
          targetSha256: getStr('patchTargetSha256'),
        ),
      );
    }

    return AppUpdateInfo(
      version: getStr('version'),
      buildNumber: getInt('buildNumber'),
      apkUrl: getStr('apkUrl'),
      notes: getStr('notes'),
      sizeLabel: getStr('sizeMB'),
      abiUrls: abiUrls,
      abiSizes: abiSizes,
      patches: patches,
    );
  }

  ({String url, bool isPatch, String sizeLabel, String fallbackUrl, String fallbackSize})
      resolveTarget({
    required String abi,
    required String installedSha256,
    required int installedBuild,
  }) {
    final fallbackUrl = abiUrls[abi]?.isNotEmpty == true ? abiUrls[abi]! : apkUrl;
    final fallbackSize = abiSizes[abi]?.isNotEmpty == true ? abiSizes[abi]! : sizeLabel;

    UpdatePatchInfo? exactMatch;
    for (final p in patches) {
      final abiOk = p.abi.isEmpty || p.abi == abi;
      if (!abiOk) continue;
      if (p.fromSha256.isNotEmpty &&
          installedSha256.isNotEmpty &&
          p.fromSha256.toLowerCase() == installedSha256.toLowerCase()) {
        exactMatch = p;
        break;
      }
      if (p.fromSha256.isEmpty && p.fromBuild > 0 && p.fromBuild == installedBuild) {
        exactMatch ??= p;
      }
    }

    if (exactMatch != null) {
      return (
        url: exactMatch.patchUrl,
        isPatch: true,
        sizeLabel: exactMatch.sizeLabel.isNotEmpty ? exactMatch.sizeLabel : fallbackSize,
        fallbackUrl: fallbackUrl,
        fallbackSize: fallbackSize,
      );
    }

    return (
      url: fallbackUrl,
      isPatch: false,
      sizeLabel: fallbackSize,
      fallbackUrl: apkUrl,
      fallbackSize: sizeLabel,
    );
  }
}

class UpdateService {
  static const String currentVersion = '1.7.11';
  static const int currentBuildNumber = 23;
  static const String _manifestUrl = 'https://seeder-07.vercel.app/version.json';
  static const String _firestoreBase =
      'https://firestore.googleapis.com/v1/projects/playmusic-1bcca/databases/(default)/documents';
  static const MethodChannel _channel = MethodChannel('com.seeder.seeder_player/updater');

  static final UpdateService _instance = UpdateService._internal();
  factory UpdateService() => _instance;
  UpdateService._internal();

  static const String _prefDlVersion = 'seeder_upd_dl_version';
  static const String _prefDlBuild = 'seeder_upd_dl_build';
  static const String _prefDlTotal = 'seeder_upd_dl_total';
  static const String _prefDlBytes = 'seeder_upd_dl_bytes';
  static const String _prefInstallAttemptedBuild = 'seeder_upd_install_attempted_build';
  static const String _prefAutoUpdateEnabled = 'seeder_auto_update_enabled';
  static const String _prefLastNotifMs = 'seeder_upd_last_notif_ms';

  final ValueNotifier<bool> autoUpdateEnabledNotifier = ValueNotifier<bool>(true);

  final ValueNotifier<AppUpdateInfo?> availableUpdateNotifier =
      ValueNotifier<AppUpdateInfo?>(null);
  final ValueNotifier<bool> isCheckingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isDownloadingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<UpdateDownloadState> downloadStateNotifier =
      ValueNotifier<UpdateDownloadState>(UpdateDownloadState.none);
  final ValueNotifier<double> downloadProgressNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<int> downloadedBytesNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> totalBytesNotifier = ValueNotifier<int>(0);
  final ValueNotifier<String?> downloadedApkPathNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<bool> installHadAttemptNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String?> statusMessageNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<DateTime?> lastCheckedAtNotifier = ValueNotifier<DateTime?>(null);
  final ValueNotifier<String> effectiveSizeLabelNotifier = ValueNotifier<String>('');
  final ValueNotifier<bool> isDeltaPatchAvailableNotifier = ValueNotifier<bool>(false);

  String _cachedDeviceAbi = 'arm64-v8a';
  String _cachedInstalledSha256 = '';
  int _cachedInstalledBuild = currentBuildNumber;
  bool _deviceMetaLoaded = false;

  bool _silentChecked = false;
  bool _lifecycleAttached = false;
  bool _pauseRequested = false;
  http.Client? _activeClient;
  IOSink? _activeSink;
  _UpdateLifecycleObserver? _lifecycleObserver;

  void _ensureLifecycleObserver() {
    if (_lifecycleAttached) return;
    _lifecycleAttached = true;
    try {
      _lifecycleObserver = _UpdateLifecycleObserver(this);
      WidgetsBinding.instance.addObserver(_lifecycleObserver!);
    } catch (_) {
      _lifecycleAttached = false;
    }
  }

  void _handleLifecycleChange(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (isDownloadingNotifier.value) {
        pauseDownload(autoPausedOnClose: true);
      }
    } else if (state == AppLifecycleState.resumed) {
      final upd = availableUpdateNotifier.value;
      if (upd != null && !isDownloadingNotifier.value) {
        syncCachedUpdateState(upd);
      }
    }
  }

  Future<void> triggerBackgroundCheckNow() async {
    try {
      await _channel.invokeMethod('runBackgroundCheckNow');
    } catch (_) {}
  }

  Future<void> loadAutoUpdateSetting() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      autoUpdateEnabledNotifier.value = prefs.getBool(_prefAutoUpdateEnabled) ?? true;
    } catch (_) {}
  }

  Future<void> setAutoUpdateEnabled(bool enabled) async {
    autoUpdateEnabledNotifier.value = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefAutoUpdateEnabled, enabled);
    } catch (_) {}
    if (enabled) {
      final upd = availableUpdateNotifier.value;
      if (upd != null &&
          !isDownloadingNotifier.value &&
          downloadStateNotifier.value != UpdateDownloadState.downloaded) {
        unawaited(downloadAndInstallUpdate(upd));
      }
    }
  }

  Future<void> checkOnStartup() async {
    _ensureLifecycleObserver();
    await loadAutoUpdateSetting();
    if (_silentChecked) return;
    _silentChecked = true;
    await checkForUpdates(silent: true);
  }

  Future<void> showLocalNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    try {
      await _channel.invokeMethod('showNotification', {
        'id': id,
        'title': title,
        'body': body,
      });
    } catch (_) {}
  }

  Future<void> checkAdminNotifications() async {
    // Admin push notifications are handled by native SeederBackgroundCheckService even while
    // the app is closed, so opening the app does not fire duplicate shade notifications.
    try {
      final res = await http
          .get(Uri.parse('$_firestoreBase/seeder_notifications?pageSize=100'))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final docs = data['documents'] as List? ?? [];
      if (docs.isEmpty) return;

      String newestId = '';
      String newestTime = '';
      final now = DateTime.now();
      for (final d in docs) {
        if (d is! Map) continue;
        final id = (d['name']?.toString() ?? '').split('/').last;
        final fields = d['fields'] as Map<String, dynamic>? ?? {};
        final scheduledRaw = fields['scheduledAt']?['stringValue']?.toString() ?? '';
        if (scheduledRaw.isNotEmpty) {
          final scheduled = DateTime.tryParse(scheduledRaw);
          if (scheduled != null && scheduled.isAfter(now)) {
            continue;
          }
        }
        final created = fields['createdAt']?['stringValue']?.toString() ?? '';
        final effective = scheduledRaw.isNotEmpty ? scheduledRaw : created;
        if (effective.compareTo(newestTime) > 0) {
          newestTime = effective;
          newestId = id;
        }
      }

      if (newestId.isNotEmpty) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('seeder_last_notif_id', newestId);
      }
    } catch (_) {}
  }

  Future<AppUpdateInfo?> checkForUpdates({bool silent = false}) async {
    if (isCheckingNotifier.value) return availableUpdateNotifier.value;
    isCheckingNotifier.value = true;
    if (!silent) statusMessageNotifier.value = null;

    // Check for any admin push notifications in parallel
    checkAdminNotifications();

    try {
      AppUpdateInfo? info;
      AppUpdateInfo? fsInfo;
      AppUpdateInfo? manifestInfo;

      // 1. Live update config from Seeder Admin Panel (Firestore)
      try {
        final fsRes = await http
            .get(Uri.parse('$_firestoreBase/seeder_config/update'))
            .timeout(const Duration(seconds: 5));
        if (fsRes.statusCode == 200) {
          final fsData = jsonDecode(fsRes.body) as Map<String, dynamic>;
          final fields = fsData['fields'] as Map<String, dynamic>?;
          if (fields != null && fields.isNotEmpty) {
            fsInfo = AppUpdateInfo.fromFirestoreFields(fields);
          }
        }
      } catch (_) {}

      // 2. Hosted version.json manifest (always check and pick whichever build is newer)
      try {
        final res = await http
            .get(
              Uri.parse('$_manifestUrl?t=${DateTime.now().millisecondsSinceEpoch}'),
              headers: const {'Cache-Control': 'no-cache'},
            )
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          manifestInfo = AppUpdateInfo.fromJson(data);
        }
      } catch (_) {}

      if (fsInfo != null && manifestInfo != null) {
        info = manifestInfo.buildNumber >= fsInfo.buildNumber ? manifestInfo : fsInfo;
      } else {
        info = manifestInfo ?? fsInfo;
      }

      if (info == null || info.apkUrl.isEmpty) {
        if (!silent) statusMessageNotifier.value = 'Could not check updates right now.';
        return null;
      }

      lastCheckedAtNotifier.value = DateTime.now();

      final hasNewBuild = info.buildNumber > currentBuildNumber;
      final hasNewVersion =
          info.version.isNotEmpty && info.version != currentVersion && info.buildNumber >= currentBuildNumber;

      if ((hasNewBuild || hasNewVersion) && info.apkUrl.isNotEmpty) {
        await _ensureDeviceMeta();
        final resolved = info.resolveTarget(
          abi: _cachedDeviceAbi,
          installedSha256: _cachedInstalledSha256,
          installedBuild: _cachedInstalledBuild,
        );
        effectiveSizeLabelNotifier.value = resolved.sizeLabel;
        isDeltaPatchAvailableNotifier.value = resolved.isPatch;

        availableUpdateNotifier.value = info;
        await syncCachedUpdateState(info);
        final sizePart = resolved.sizeLabel.isNotEmpty ? ' (${resolved.sizeLabel})' : '';
        if (!silent) {
          if (downloadStateNotifier.value == UpdateDownloadState.downloaded) {
            statusMessageNotifier.value =
                'v${info.version} is already downloaded and ready to install.';
          } else if (downloadStateNotifier.value == UpdateDownloadState.paused) {
            final dlMb = (downloadedBytesNotifier.value / (1024 * 1024)).toStringAsFixed(1);
            statusMessageNotifier.value =
                'Download paused ($dlMb MB saved). Tap Resume to continue.';
          } else {
            statusMessageNotifier.value = 'Update v${info.version}$sizePart is ready to download.';
          }
        }

        // Notify if user missed updates (on new build or 24h reminder) and auto-download if enabled
        final prefs = await SharedPreferences.getInstance();
        autoUpdateEnabledNotifier.value = prefs.getBool(_prefAutoUpdateEnabled) ?? true;
        final prevNotifiedBuild = prefs.getInt('seeder_last_notified_build') ?? 0;
        final lastNotifMs = prefs.getInt(_prefLastNotifMs) ?? 0;
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final reminderDue = (nowMs - lastNotifMs) >= 24 * 60 * 60 * 1000;
        if (info.buildNumber > prevNotifiedBuild || reminderDue) {
          final missed = (info.buildNumber - currentBuildNumber).clamp(1, 99);
          await showLocalNotification(
            id: 5001,
            title: missed > 1
                ? 'You missed $missed Seeder updates • v${info.version}'
                : 'Seeder Update Available • v${info.version}',
            body: autoUpdateEnabledNotifier.value
                ? 'Auto-downloading the latest update$sizePart...'
                : 'Tap to open Seeder and install the new update$sizePart.',
          );
          await prefs.setInt('seeder_last_notified_build', info.buildNumber);
          await prefs.setInt(_prefLastNotifMs, nowMs);
        }

        if (silent &&
            autoUpdateEnabledNotifier.value &&
            !isDownloadingNotifier.value &&
            downloadStateNotifier.value != UpdateDownloadState.downloaded) {
          unawaited(downloadAndInstallUpdate(info));
        }
        return info;
      } else {
        availableUpdateNotifier.value = null;
        downloadStateNotifier.value = UpdateDownloadState.none;
        downloadedApkPathNotifier.value = null;
        downloadProgressNotifier.value = 0.0;
        await _cleanupStaleApks(keepVersion: null, keepBuild: null);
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

  Future<Directory> _getUpdatesDir() async {
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory('${supportDir.path}/updates');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  Future<void> _ensureDeviceMeta() async {
    if (_deviceMetaLoaded && _cachedInstalledSha256.isNotEmpty) return;
    try {
      final raw = await _channel.invokeMethod<dynamic>('getInstalledApkInfo');
      if (raw is Map) {
        _cachedDeviceAbi = (raw['abi'] ?? 'arm64-v8a').toString().trim();
        _cachedInstalledSha256 = (raw['sha256'] ?? '').toString().trim();
        final b = (raw['buildNumber'] as num?)?.toInt() ?? 0;
        if (b > 0) _cachedInstalledBuild = b;
        _deviceMetaLoaded = true;
      }
    } catch (_) {}
  }

  Future<({File apkFile, File partFile, File patchFile, File patchPartFile})> _getUpdateFiles(
      AppUpdateInfo update) async {
    final dir = await _getUpdatesDir();
    final safeVer = update.version.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
    final base = '${dir.path}/seeder-update-v$safeVer-b${update.buildNumber}';
    return (
      apkFile: File('$base.apk'),
      partFile: File('$base.apk.part'),
      patchFile: File('$base.sdp'),
      patchPartFile: File('$base.sdp.part'),
    );
  }

  Future<void> _cleanupStaleApks({required String? keepVersion, required int? keepBuild}) async {
    try {
      final dir = await _getUpdatesDir();
      final keepSafeVer = keepVersion?.replaceAll(RegExp(r'[^0-9A-Za-z._-]'), '_');
      final keepPrefix = (keepSafeVer != null && keepBuild != null)
          ? 'seeder-update-v$keepSafeVer-b$keepBuild'
          : null;
      for (final entity in dir.listSync()) {
        if (entity is File) {
          final name = entity.uri.pathSegments.isNotEmpty ? entity.uri.pathSegments.last : '';
          if (keepPrefix != null && name.startsWith(keepPrefix)) continue;
          try {
            entity.deleteSync();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<void> syncCachedUpdateState(AppUpdateInfo update) async {
    _ensureLifecycleObserver();
    if (isDownloadingNotifier.value) return;

    try {
      final files = await _getUpdateFiles(update);
      final prefs = await SharedPreferences.getInstance();
      final savedVer = prefs.getString(_prefDlVersion) ?? '';
      final savedBuild = prefs.getInt(_prefDlBuild) ?? 0;
      final savedTotal = (savedVer == update.version && savedBuild == update.buildNumber)
          ? (prefs.getInt(_prefDlTotal) ?? 0)
          : 0;
      final attemptedBuild = prefs.getInt(_prefInstallAttemptedBuild) ?? 0;
      installHadAttemptNotifier.value = attemptedBuild == update.buildNumber;

      // Remove older versions from previous cycles, keep current update files untouched
      await _cleanupStaleApks(keepVersion: update.version, keepBuild: update.buildNumber);

      if (files.apkFile.existsSync()) {
        final len = files.apkFile.lengthSync();
        if (len >= 1024 * 1024) {
          downloadedApkPathNotifier.value = files.apkFile.path;
          downloadedBytesNotifier.value = len;
          totalBytesNotifier.value = savedTotal > len ? savedTotal : len;
          downloadProgressNotifier.value = 1.0;
          downloadStateNotifier.value = UpdateDownloadState.downloaded;
          return;
        }
      }

      final activePartFile = files.patchPartFile.existsSync()
          ? files.patchPartFile
          : files.partFile;
      if (activePartFile.existsSync()) {
        final partLen = activePartFile.lengthSync();
        if (partLen > 0) {
          downloadedApkPathNotifier.value = null;
          downloadedBytesNotifier.value = partLen;
          totalBytesNotifier.value = savedTotal;
          downloadProgressNotifier.value =
              savedTotal > 0 ? (partLen / savedTotal).clamp(0.0, 0.999) : 0.0;
          downloadStateNotifier.value = UpdateDownloadState.paused;
          return;
        }
      }

      downloadedApkPathNotifier.value = null;
      downloadedBytesNotifier.value = 0;
      totalBytesNotifier.value = 0;
      downloadProgressNotifier.value = 0.0;
      downloadStateNotifier.value = UpdateDownloadState.none;
    } catch (_) {}
  }

  Future<void> _persistDownloadMeta(
    AppUpdateInfo update, {
    required int downloadedBytes,
    required int totalBytes,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefDlVersion, update.version);
      await prefs.setInt(_prefDlBuild, update.buildNumber);
      await prefs.setInt(_prefDlBytes, downloadedBytes);
      if (totalBytes > 0) {
        await prefs.setInt(_prefDlTotal, totalBytes);
      }
    } catch (_) {}
  }

  /// Pauses any active update download safely while preserving partial bytes on disk.
  Future<void> pauseDownload({bool autoPausedOnClose = false}) async {
    if (!isDownloadingNotifier.value) return;
    _pauseRequested = true;
    try {
      await _activeSink?.flush();
      await _activeSink?.close();
    } catch (_) {}
    _activeSink = null;
    try {
      _activeClient?.close();
    } catch (_) {}
    _activeClient = null;

    isDownloadingNotifier.value = false;
    downloadStateNotifier.value = UpdateDownloadState.paused;
    final mb = (downloadedBytesNotifier.value / (1024 * 1024)).toStringAsFixed(1);
    statusMessageNotifier.value = autoPausedOnClose
        ? 'Download paused ($mb MB saved). Tap Resume when ready.'
        : 'Download paused ($mb MB saved). Tap Resume to continue.';
  }

  /// Deletes cached APK / partial file so user can intentionally re-download cleanly.
  Future<void> discardCachedUpdate(AppUpdateInfo update) async {
    if (isDownloadingNotifier.value) {
      await pauseDownload();
    }
    try {
      final files = await _getUpdateFiles(update);
      if (files.apkFile.existsSync()) files.apkFile.deleteSync();
      if (files.partFile.existsSync()) files.partFile.deleteSync();
      if (files.patchFile.existsSync()) files.patchFile.deleteSync();
      if (files.patchPartFile.existsSync()) files.patchPartFile.deleteSync();
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefDlBytes);
      await prefs.remove(_prefDlTotal);
      await prefs.remove(_prefInstallAttemptedBuild);
    } catch (_) {}
    installHadAttemptNotifier.value = false;
    downloadedApkPathNotifier.value = null;
    downloadedBytesNotifier.value = 0;
    totalBytesNotifier.value = 0;
    downloadProgressNotifier.value = 0.0;
    downloadStateNotifier.value = UpdateDownloadState.none;
    statusMessageNotifier.value = 'Update cache cleared. Ready to download.';
  }

  /// Launches Android's package installer using the already-downloaded APK on disk.
  /// Never deletes the cached APK if installation is cancelled or fails (e.g. conflict).
  Future<bool> installDownloadedUpdate(AppUpdateInfo update) async {
    final files = await _getUpdateFiles(update);
    final path = files.apkFile.existsSync() ? files.apkFile.path : downloadedApkPathNotifier.value;
    if (path == null || !File(path).existsSync()) {
      await syncCachedUpdateState(update);
      statusMessageNotifier.value = 'Downloaded file missing. Tap download to get v${update.version}.';
      return false;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefInstallAttemptedBuild, update.buildNumber);
      installHadAttemptNotifier.value = true;
    } catch (_) {}

    statusMessageNotifier.value = 'Opening installer for v${update.version}...';
    try {
      final installed = await _channel.invokeMethod<bool>('installApk', {'path': path});
      if (installed != true) {
        statusMessageNotifier.value =
            'Installer could not start. Your v${update.version} file is saved — tap Install Update again.';
        return false;
      }
      statusMessageNotifier.value =
          'Installing v${update.version}... (File stays saved if install cannot finish)';
      return true;
    } catch (_) {
      statusMessageNotifier.value =
          'Install could not finish. Your v${update.version} file stays saved — no re-download needed.';
      return false;
    }
  }

  /// Downloads either a smart delta patch (only changed bytes) or ABI APK with
  /// HTTP Range pause/resume support, never re-downloading an already-completed APK.
  Future<bool> downloadAndInstallUpdate(
    AppUpdateInfo update, {
    bool forceRedownload = false,
    bool bypassPatch = false,
  }) async {
    _ensureLifecycleObserver();
    if (isDownloadingNotifier.value) return false;

    await _ensureDeviceMeta();
    final files = await _getUpdateFiles(update);

    // Never re-download if this update APK is already reconstructed & saved!
    if (!forceRedownload && files.apkFile.existsSync() && files.apkFile.lengthSync() >= 1024 * 1024) {
      await syncCachedUpdateState(update);
      return installDownloadedUpdate(update);
    }

    if (forceRedownload) {
      await discardCachedUpdate(update);
    }

    final resolved = update.resolveTarget(
      abi: _cachedDeviceAbi,
      installedSha256: _cachedInstalledSha256,
      installedBuild: _cachedInstalledBuild,
    );
    final usePatch = !bypassPatch && resolved.isPatch && resolved.url.isNotEmpty;
    final targetUrl = usePatch ? resolved.url : resolved.fallbackUrl;
    final parsedTarget = Uri.tryParse(targetUrl);
    if (parsedTarget == null || parsedTarget.scheme.toLowerCase() != 'https') {
      statusMessageNotifier.value = 'Blocked insecure update URL.';
      return false;
    }
    final File activePart = usePatch ? files.patchPartFile : files.partFile;
    final File activeComplete = usePatch ? files.patchFile : files.apkFile;

    _pauseRequested = false;
    isDownloadingNotifier.value = true;
    downloadStateNotifier.value = UpdateDownloadState.downloading;

    final client = http.Client();
    _activeClient = client;
    IOSink? sink;

    try {
      int existingBytes = activePart.existsSync() ? activePart.lengthSync() : 0;
      final prefs = await SharedPreferences.getInstance();
      final savedVer = prefs.getString(_prefDlVersion) ?? '';
      final savedBuild = prefs.getInt(_prefDlBuild) ?? 0;
      int savedTotal = (savedVer == update.version && savedBuild == update.buildNumber)
          ? (prefs.getInt(_prefDlTotal) ?? 0)
          : 0;

      if (existingBytes > 0 && savedTotal > 0 && existingBytes == savedTotal) {
        if (activeComplete.existsSync()) activeComplete.deleteSync();
        await activePart.rename(activeComplete.path);
        return await _finalizeDownloadedTarget(
          update: update,
          files: files,
          usePatch: usePatch,
          receivedBytes: existingBytes,
          totalBytes: savedTotal,
          client: client,
        );
      }

      statusMessageNotifier.value = existingBytes > 0
          ? 'Resuming v${update.version} download...'
          : (usePatch
              ? 'Downloading v${update.version} smart patch...'
              : 'Downloading v${update.version}...');

      final request = http.Request('GET', Uri.parse(targetUrl));
      if (existingBytes > 0) {
        request.headers['Range'] = 'bytes=$existingBytes-';
      }

      final response = await client.send(request).timeout(const Duration(seconds: 25));

      if (response.statusCode == 404) {
        if (usePatch && resolved.fallbackUrl.isNotEmpty && resolved.fallbackUrl != targetUrl) {
          client.close();
          _activeClient = null;
          isDownloadingNotifier.value = false;
          return downloadAndInstallUpdate(update, bypassPatch: true);
        }
        statusMessageNotifier.value = 'Update file is not uploaded yet.';
        downloadStateNotifier.value =
            existingBytes > 0 ? UpdateDownloadState.paused : UpdateDownloadState.none;
        return false;
      }

      if (response.statusCode == 416 && existingBytes > 0) {
        if (activeComplete.existsSync()) activeComplete.deleteSync();
        await activePart.rename(activeComplete.path);
        return await _finalizeDownloadedTarget(
          update: update,
          files: files,
          usePatch: usePatch,
          receivedBytes: existingBytes,
          totalBytes: savedTotal,
          client: client,
        );
      }

      if (response.statusCode < 200 || response.statusCode >= 300) {
        statusMessageNotifier.value = 'Download failed (HTTP ${response.statusCode}).';
        downloadStateNotifier.value =
            existingBytes > 0 ? UpdateDownloadState.paused : UpdateDownloadState.none;
        return false;
      }

      final isPartial = response.statusCode == 206;
      int totalBytes = savedTotal;
      final contentRange = response.headers['content-range'] ?? '';
      final slashIdx = contentRange.lastIndexOf('/');
      if (isPartial && slashIdx != -1) {
        totalBytes = int.tryParse(contentRange.substring(slashIdx + 1).trim()) ?? 0;
      }
      if (totalBytes <= 0) {
        final contentLen = response.contentLength ?? 0;
        totalBytes = isPartial ? (existingBytes + contentLen) : contentLen;
      }

      int received = isPartial ? existingBytes : 0;
      if (!isPartial && activePart.existsSync()) {
        activePart.deleteSync();
      }

      downloadedBytesNotifier.value = received;
      totalBytesNotifier.value = totalBytes;
      if (totalBytes > 0) {
        downloadProgressNotifier.value = (received / totalBytes).clamp(0.0, 1.0);
      }
      await _persistDownloadMeta(update, downloadedBytes: received, totalBytes: totalBytes);

      sink = activePart.openWrite(
        mode: isPartial ? FileMode.append : FileMode.writeOnly,
      );
      _activeSink = sink;

      int bytesSinceFlush = 0;
      await for (final chunk in response.stream) {
        if (_pauseRequested) break;
        sink.add(chunk);
        received += chunk.length;
        bytesSinceFlush += chunk.length;

        downloadedBytesNotifier.value = received;
        if (totalBytes > 0) {
          downloadProgressNotifier.value = (received / totalBytes).clamp(0.0, 1.0);
        }

        // Periodically flush chunks to disk so closing/killing preserves progress
        if (bytesSinceFlush >= 512 * 1024) {
          bytesSinceFlush = 0;
          await sink.flush();
          await _persistDownloadMeta(update, downloadedBytes: received, totalBytes: totalBytes);
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;
      _activeSink = null;

      await _persistDownloadMeta(update, downloadedBytes: received, totalBytes: totalBytes);

      if (_pauseRequested) {
        downloadStateNotifier.value = UpdateDownloadState.paused;
        return false;
      }

      if (activeComplete.existsSync()) activeComplete.deleteSync();
      await activePart.rename(activeComplete.path);

      return await _finalizeDownloadedTarget(
        update: update,
        files: files,
        usePatch: usePatch,
        receivedBytes: received,
        totalBytes: totalBytes,
        client: client,
      );
    } catch (_) {
      final partialLen = activePart.existsSync() ? activePart.lengthSync() : 0;
      if (_pauseRequested || partialLen > 0) {
        downloadedBytesNotifier.value = partialLen;
        downloadStateNotifier.value = UpdateDownloadState.paused;
        if (!_pauseRequested) {
          final mb = (partialLen / (1024 * 1024)).toStringAsFixed(1);
          statusMessageNotifier.value =
              'Download paused ($mb MB saved). Tap Resume when connection is ready.';
        }
      } else {
        downloadStateNotifier.value = UpdateDownloadState.none;
        statusMessageNotifier.value = 'Download failed. Check your internet and try again.';
      }
      return false;
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      _activeSink = null;
      client.close();
      _activeClient = null;
      isDownloadingNotifier.value = false;
    }
  }

  Future<bool> _finalizeDownloadedTarget({
    required AppUpdateInfo update,
    required ({File apkFile, File partFile, File patchFile, File patchPartFile}) files,
    required bool usePatch,
    required int receivedBytes,
    required int totalBytes,
    required http.Client client,
  }) async {
    if (usePatch) {
      statusMessageNotifier.value = 'Building v${update.version} update on device...';
      try {
        await _channel.invokeMethod('applyDeltaPatch', {
          'patchPath': files.patchFile.path,
          'outputApkPath': files.apkFile.path,
        });
        try {
          if (files.patchFile.existsSync()) files.patchFile.deleteSync();
        } catch (_) {}
      } catch (_) {
        try {
          if (files.patchFile.existsSync()) files.patchFile.deleteSync();
          if (files.apkFile.existsSync()) files.apkFile.deleteSync();
        } catch (_) {}
        client.close();
        _activeClient = null;
        isDownloadingNotifier.value = false;
        statusMessageNotifier.value = 'Switching to standard package download...';
        return downloadAndInstallUpdate(update, bypassPatch: true);
      }
    }

    downloadedApkPathNotifier.value = files.apkFile.path;
    final finalSize = files.apkFile.existsSync() ? files.apkFile.lengthSync() : receivedBytes;
    downloadedBytesNotifier.value = finalSize;
    totalBytesNotifier.value = finalSize;
    downloadProgressNotifier.value = 1.0;
    downloadStateNotifier.value = UpdateDownloadState.downloaded;
    isDownloadingNotifier.value = false;

    return await installDownloadedUpdate(update);
  }
}

class _UpdateLifecycleObserver with WidgetsBindingObserver {
  final UpdateService _service;
  _UpdateLifecycleObserver(this._service);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _service._handleLifecycleChange(state);
  }
}
