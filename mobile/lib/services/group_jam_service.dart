import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/track.dart';
import 'audio_player_handler.dart';
import 'cloud_sync_service.dart';

enum JamRole { none, host, guest }

class JamMember {
  final String id;
  final String name;
  final bool isHost;
  final int latencyMs;
  final bool viaLan;
  final int joinedAtMs;

  const JamMember({
    required this.id,
    required this.name,
    required this.isHost,
    this.latencyMs = 0,
    this.viaLan = false,
    this.joinedAtMs = 0,
  });

  factory JamMember.fromJson(Map<String, dynamic> json) {
    return JamMember(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Seeder Device').toString(),
      isHost: json['isHost'] == true,
      latencyMs: (json['latencyMs'] as num?)?.toInt() ?? 0,
      viaLan: json['viaLan'] == true,
      joinedAtMs: (json['joinedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'isHost': isHost,
        'latencyMs': latencyMs,
        'viaLan': viaLan,
        'joinedAtMs': joinedAtMs,
      };
}

/// Manages 5-device synchronized playback with ~0.0s perceptible delay.
/// Uses a dual transport:
/// 1) Direct LAN WebSocket + NTP min-RTT clock offset calibration (~2-15ms sync)
/// 2) Automatic Firestore `seeder_jams/<code>` fallback for cross-network playback
class GroupJamService {
  static final GroupJamService _instance = GroupJamService._internal();
  factory GroupJamService() => _instance;
  GroupJamService._internal();

  static const int maxDevices = 5;
  static const String _fsBase =
      'https://firestore.googleapis.com/v1/projects/playmusic-1bcca/databases/(default)/documents';
  static const String _offsetPrefKey = 'seeder_jam_manual_offset_ms';

  final http.Client _httpClient = http.Client();

  final ValueNotifier<JamRole> roleNotifier = ValueNotifier<JamRole>(JamRole.none);
  final ValueNotifier<bool> syncEnabledNotifier = ValueNotifier<bool>(true);
  final ValueNotifier<String?> roomCodeNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<List<JamMember>> membersNotifier = ValueNotifier<List<JamMember>>([]);
  final ValueNotifier<String?> statusNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<bool> isLanConnectedNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<int> driftMsNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> rttMsNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> manualOffsetMsNotifier = ValueNotifier<int>(0);
  final ValueNotifier<double> hostVolumeNotifier = ValueNotifier<double>(1.0);
  Timer? _volumeFsThrottle;

  AudioPlayerHandler? _audioHandler;
  late final String _deviceId = _generateDeviceId();
  bool _prefsLoaded = false;

  // Host state
  HttpServer? _wsServer;
  String? _lanIp;
  List<String> _lanIps = const [];
  int? _lanPort;
  final Map<String, ({WebSocket ws, JamMember member})> _lanClients = {};
  final Map<String, ({JamMember member, int lastSeenMs})> _cloudGuests = {};
  Timer? _hostHeartbeatTimer;
  Timer? _hostFirestoreSyncTimer;
  int _seq = 0;

  // LAN Ready-Go barrier state (Host)
  int _awaitingReadySeq = -1;
  final Set<String> _readyClientIds = {};
  Completer<void>? _readyCompleter;

  // Last emitted host playback snapshot
  MusicTrack? _hostTrack;
  String? _hostStreamUrl;
  int _hostPositionMs = 0;
  bool _hostIsPlaying = false;
  int _hostStartAtMs = 0;
  int _hostSentAtMs = 0;

  // Guest state
  WebSocket? _guestWs;
  Timer? _guestPollTimer;
  Timer? _guestNtpTimer;
  Timer? _scheduledStartTimer;
  Timer? _speedCorrectionTimer;
  int _clockOffsetMs = 0; // hostClockMs = localClockMs + _clockOffsetMs
  int _bestRttMs = 999999;
  final List<({int rtt, int offset})> _ntpSamples = [];
  int _lastAppliedSeq = -1;
  String _lastAppliedSignature = '';
  bool _suppressLocalEvents = false;
  bool _isApplyingRemoteSync = false;

  String get deviceId => _deviceId;
  int get manualOffsetMs => manualOffsetMsNotifier.value;
  bool get isActive => roleNotifier.value != JamRole.none;
  bool get isHostSyncActive =>
      roleNotifier.value == JamRole.host && syncEnabledNotifier.value;
  bool get isGuestSyncActive =>
      roleNotifier.value == JamRole.guest && syncEnabledNotifier.value;
  bool get shouldSuppressAudioBroadcast => _suppressLocalEvents;

  String get _deviceName {
    final user = (CloudSyncService().userNotifier.value?.displayName ?? '').trim();
    if (user.isNotEmpty) {
      return user.split(' ').first;
    }
    return Platform.isAndroid ? 'Android Phone' : 'Seeder Device';
  }

  static String _generateDeviceId() {
    final r = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return 'dev_${List.generate(10, (_) => chars[r.nextInt(chars.length)]).join()}';
  }

  void attachAudioHandler(AudioPlayerHandler handler) {
    _audioHandler = handler;
    _ensurePrefsLoaded();
  }

  Future<void> _ensurePrefsLoaded() async {
    if (_prefsLoaded) return;
    _prefsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_offsetPrefKey) ?? 0;
      manualOffsetMsNotifier.value = saved.clamp(-300, 300);
    } catch (_) {}
  }

  Future<void> setManualOffsetMs(int offsetMs) async {
    final clamped = offsetMs.clamp(-300, 300);
    manualOffsetMsNotifier.value = clamped;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_offsetPrefKey, clamped);
    } catch (_) {}
  }

  /// Toggles live sync connection ON/OFF without tearing down the room if desired,
  /// or when toggling ON triggers an immediate catch-up sync.
  Future<void> setSyncEnabled(bool enabled) async {
    syncEnabledNotifier.value = enabled;
    if (roleNotifier.value == JamRole.host) {
      if (enabled && _audioHandler != null) {
        final track = _audioHandler!.currentTrack;
        if (track != null) {
          final uri = _audioHandler!.mediaItem.value?.extras?['streamUri']?.toString();
          await onHostTrackReady(
            track,
            streamUri: uri,
            positionMs: _audioHandler!.player.position.inMilliseconds,
            isPlaying: _audioHandler!.player.playing,
            leadMs: _hasConnectedGuests ? 700 : 0,
          );
        }
      }
      _pushHostRoomToFirestore(force: true);
    } else if (roleNotifier.value == JamRole.guest) {
      if (!enabled) {
        _scheduledStartTimer?.cancel();
        _speedCorrectionTimer?.cancel();
        try {
          await _audioHandler?.player.setSpeed(1.0);
        } catch (_) {}
      } else {
        _lastAppliedSeq = -1;
        _lastAppliedSignature = '';
        await _requestHostResync();
      }
    }
  }

  bool get _hasConnectedGuests =>
      _lanClients.isNotEmpty || _cloudGuests.isNotEmpty;

  int get connectedDeviceCount {
    if (roleNotifier.value == JamRole.host) {
      return 1 + _totalGuestCount;
    }
    return membersNotifier.value.length;
  }

  int get _totalGuestCount {
    final ids = <String>{
      ..._lanClients.keys,
      ..._cloudGuests.keys,
    };
    return ids.length;
  }

  // ==================== HOST SESSION ====================

  Future<({bool success, String? code, String? error})> startHosting() async {
    await leaveSession();
    try {
      final rng = Random.secure();
      final code = (100000 + rng.nextInt(900000)).toString();

      // Start local LAN WebSocket server for microsecond-level sync & NTP clock calibration
      try {
        final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
        _wsServer = server;
        _lanPort = server.port;
        _lanIps = await _collectRankedLanIps();
        _lanIp = _lanIps.isNotEmpty ? _lanIps.first : null;
        server.listen(_handleHostHttpRequest, onError: (_) {});
      } catch (_) {
        _lanIp = null;
        _lanIps = const [];
        _lanPort = null;
      }

      roleNotifier.value = JamRole.host;
      syncEnabledNotifier.value = true;
      roomCodeNotifier.value = code;
      isLanConnectedNotifier.value = _lanIp != null;
      statusNotifier.value = 'Hosting room $code • Ready for up to 5 devices';
      _seq = 1;

      final current = _audioHandler?.currentTrack;
      if (current != null) {
        _hostTrack = current;
        _hostStreamUrl = _audioHandler?.mediaItem.value?.extras?['streamUri']?.toString();
        _hostPositionMs = _audioHandler?.player.position.inMilliseconds ?? 0;
        _hostIsPlaying = _audioHandler?.player.playing ?? false;
        _hostSentAtMs = DateTime.now().millisecondsSinceEpoch;
        _hostStartAtMs = _hostSentAtMs;
      }

      _refreshHostMembersNotifier();
      final published = await _pushHostRoomToFirestore(force: true);
      if (!published && _lanIp == null) {
        await leaveSession();
        return (
          success: false,
          code: null,
          error: 'Could not start session. Check Wi-Fi or internet connection.',
        );
      }

      // Ultra-tight 350ms LAN heartbeat tick + 2s cloud sync timer
      _hostHeartbeatTimer?.cancel();
      _hostHeartbeatTimer = Timer.periodic(const Duration(milliseconds: 350), (_) {
        _emitHostHeartbeat();
      });

      _hostFirestoreSyncTimer?.cancel();
      _hostFirestoreSyncTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        _pollCloudRoomMembersAsHost();
      });

      return (success: true, code: code, error: null);
    } catch (e) {
      await leaveSession();
      return (success: false, code: null, error: 'Could not host session.');
    }
  }

  /// Collects local Wi-Fi / Hotspot LAN IPv4 addresses sorted by reachability,
  /// excluding cellular (`rmnet`/`ccmni`) and VPN (`tun`/`ppp`) adapters whose
  /// `10.x.x.x` addresses previously broke same-Wi-Fi WebSocket connections.
  Future<List<String>> _collectRankedLanIps() async {
    try {
      final ifaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      final scored = <({int score, String ip})>[];
      for (final iface in ifaces) {
        final name = iface.name.toLowerCase();
        if (name.contains('rmnet') ||
            name.contains('ccmni') ||
            name.contains('clat') ||
            name.contains('pdp') ||
            name.contains('tun') ||
            name.contains('tap') ||
            name.contains('ppp') ||
            name.contains('wg') ||
            name.contains('dummy')) {
          continue;
        }
        final isWifiOrHotspot = name.contains('wlan') ||
            name.contains('ap') ||
            name.contains('swlan') ||
            name.contains('wifi');
        final isEth = name.contains('eth');
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
          int score = 100;
          if (isWifiOrHotspot) score -= 50;
          if (isEth) score -= 35;
          if (ip.startsWith('192.168.')) {
            score -= 30;
          } else if (_isRfc1918_172(ip)) {
            score -= 20;
          } else if (ip.startsWith('10.')) {
            score -= 10;
          }
          scored.add((score: score, ip: ip));
        }
      }
      scored.sort((a, b) => a.score.compareTo(b.score));
      final unique = <String>[];
      for (final item in scored) {
        if (!unique.contains(item.ip)) unique.add(item.ip);
      }
      return unique.take(4).toList();
    } catch (_) {
      return const [];
    }
  }

  static bool _isRfc1918_172(String ip) {
    if (!ip.startsWith('172.')) return false;
    final parts = ip.split('.');
    if (parts.length < 2) return false;
    final second = int.tryParse(parts[1]) ?? -1;
    return second >= 16 && second <= 31;
  }

  void _handleHostHttpRequest(HttpRequest request) async {
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      request.response.statusCode = HttpStatus.badRequest;
      await request.response.close();
      return;
    }
    try {
      final ws = await WebSocketTransformer.upgrade(request);
      String? clientId;

      ws.listen(
        (raw) {
          try {
            final msg = jsonDecode(raw.toString()) as Map<String, dynamic>;
            final type = msg['type']?.toString();
            if (type == 'hello') {
              final devId = (msg['deviceId'] ?? '').toString();
              final devName = (msg['deviceName'] ?? 'Guest').toString();
              if (devId.isEmpty) return;

              if (!_lanClients.containsKey(devId) && _totalGuestCount >= maxDevices - 1) {
                ws.add(jsonEncode({'type': 'rejected', 'reason': 'Room full (max 5 devices)'}));
                ws.close();
                return;
              }
              clientId = devId;
              _cloudGuests.remove(devId);
              _lanClients[devId] = (
                ws: ws,
                member: JamMember(
                  id: devId,
                  name: devName,
                  isHost: false,
                  viaLan: true,
                  joinedAtMs: DateTime.now().millisecondsSinceEpoch,
                ),
              );
              _refreshHostMembersNotifier();
              _sendCurrentSnapshotToWs(ws);
              _broadcastMembersLan();
              _pushHostRoomToFirestore(force: true);
            } else if (type == 'ntp_ping') {
              final t1 = DateTime.now().millisecondsSinceEpoch;
              final t0 = msg['t0'];
              final rtt = (msg['lastRtt'] as num?)?.toInt();
              if (clientId != null && rtt != null && _lanClients.containsKey(clientId)) {
                final existing = _lanClients[clientId]!;
                _lanClients[clientId!] = (
                  ws: existing.ws,
                  member: JamMember(
                    id: existing.member.id,
                    name: existing.member.name,
                    isHost: false,
                    latencyMs: rtt,
                    viaLan: true,
                    joinedAtMs: existing.member.joinedAtMs,
                  ),
                );
                _refreshHostMembersNotifier();
              }
              ws.add(jsonEncode({
                'type': 'ntp_pong',
                't0': t0,
                't1': t1,
                't2': DateTime.now().millisecondsSinceEpoch,
              }));
            } else if (type == 'ready') {
              final readySeq = (msg['seq'] as num?)?.toInt() ?? -1;
              if (clientId != null &&
                  readySeq == _awaitingReadySeq &&
                  _readyCompleter != null &&
                  !_readyCompleter!.isCompleted) {
                _readyClientIds.add(clientId!);
                if (_readyClientIds.length >= _lanClients.length) {
                  _readyCompleter!.complete();
                }
              }
            } else if (type == 'request_resync') {
              _sendCurrentSnapshotToWs(ws);
            } else if (type == 'bye') {
              if (clientId != null) {
                _lanClients.remove(clientId);
                if (_readyCompleter != null &&
                    !_readyCompleter!.isCompleted &&
                    _readyClientIds.length >= _lanClients.length) {
                  _readyCompleter!.complete();
                }
                _refreshHostMembersNotifier();
                _broadcastMembersLan();
                _pushHostRoomToFirestore(force: true);
              }
            }
          } catch (_) {}
        },
        onDone: () {
          if (clientId != null) {
            _lanClients.remove(clientId);
            if (_readyCompleter != null &&
                !_readyCompleter!.isCompleted &&
                _readyClientIds.length >= _lanClients.length) {
              _readyCompleter!.complete();
            }
            _refreshHostMembersNotifier();
            _broadcastMembersLan();
            _pushHostRoomToFirestore(force: true);
          }
        },
        onError: (_) {
          if (clientId != null) {
            _lanClients.remove(clientId);
            if (_readyCompleter != null &&
                !_readyCompleter!.isCompleted &&
                _readyClientIds.length >= _lanClients.length) {
              _readyCompleter!.complete();
            }
            _refreshHostMembersNotifier();
          }
        },
      );
    } catch (_) {}
  }

  void _sendCurrentSnapshotToWs(WebSocket ws) {
    final track = _hostTrack ?? _audioHandler?.currentTrack;
    if (track == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final isPlaying = _audioHandler?.player.playing ?? _hostIsPlaying;
    final livePos = _audioHandler?.player.position.inMilliseconds ?? _hostPositionMs;
    ws.add(jsonEncode({
      'type': 'sync',
      'seq': _seq,
      'track': track.toJson(),
      'streamUrl': _hostStreamUrl,
      'positionMs': livePos,
      'isPlaying': isPlaying,
      'startAtHostMs': now + 260,
      'sentAtHostMs': now,
      'syncEnabled': syncEnabledNotifier.value,
      'hostVolume': hostVolumeNotifier.value,
    }));
  }

  /// Controls volume across the Host and all connected Ramp Guests.
  Future<void> setHostVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    hostVolumeNotifier.value = clamped;
    try {
      await _audioHandler?.player.setVolume(clamped);
    } catch (_) {}
    if (roleNotifier.value != JamRole.host) return;
    _broadcastLan({
      'type': 'volume',
      'volume': clamped,
    });
    _volumeFsThrottle?.cancel();
    _volumeFsThrottle = Timer(const Duration(milliseconds: 160), () {
      _pushHostRoomToFirestore(force: true);
    });
  }

  void _broadcastLan(Map<String, dynamic> payload) {
    if (_lanClients.isEmpty) return;
    final encoded = jsonEncode(payload);
    final dead = <String>[];
    _lanClients.forEach((id, entry) {
      try {
        entry.ws.add(encoded);
      } catch (_) {
        dead.add(id);
      }
    });
    if (dead.isNotEmpty) {
      for (final id in dead) {
        _lanClients.remove(id);
      }
      _refreshHostMembersNotifier();
    }
  }

  void _broadcastMembersLan() {
    _broadcastLan({
      'type': 'members',
      'members': membersNotifier.value.map((m) => m.toJson()).toList(),
    });
  }

  void _refreshHostMembersNotifier() {
    final hostMember = JamMember(
      id: _deviceId,
      name: '$_deviceName (Host)',
      isHost: true,
      latencyMs: 0,
      viaLan: true,
      joinedAtMs: 0,
    );
    final list = <JamMember>[
      hostMember,
      ..._lanClients.values.map((e) => e.member),
      ..._cloudGuests.values.map((e) => e.member),
    ];
    membersNotifier.value = List.unmodifiable(list.take(maxDevices));
  }

  Future<void> kickMember(String memberId) async {
    if (roleNotifier.value != JamRole.host || memberId == _deviceId) return;
    final lan = _lanClients.remove(memberId);
    if (lan != null) {
      try {
        lan.ws.add(jsonEncode({'type': 'kicked'}));
        await lan.ws.close();
      } catch (_) {}
    }
    _cloudGuests.remove(memberId);
    _refreshHostMembersNotifier();
    _broadcastMembersLan();
    await _pushHostRoomToFirestore(force: true);
  }

  // ==================== HOST PLAYBACK EMITTERS ====================

  /// Called by AudioPlayerHandler when host loads a stream ready to play.
  /// On LAN, uses a Ready-Go barrier so all connected guests buffer & pre-warm
  /// ExoPlayer before Host broadcasts the unified `go` start timestamp.
  /// Returns remaining ms until unified playback start (0ms when solo).
  Future<int> onHostTrackReady(
    MusicTrack track, {
    String? streamUri,
    int positionMs = 0,
    bool isPlaying = true,
    int? leadMs,
  }) async {
    if (!isHostSyncActive) return 0;

    final hasGuests = _hasConnectedGuests;
    final hasLan = _lanClients.isNotEmpty;
    final now = DateTime.now().millisecondsSinceEpoch;

    _seq++;
    final seq = _seq;
    _hostTrack = track;
    _hostStreamUrl = streamUri;
    _hostPositionMs = positionMs;
    _hostIsPlaying = isPlaying;
    _hostSentAtMs = now;

    if (!hasGuests || !isPlaying) {
      _hostStartAtMs = now;
      _broadcastLan({
        'type': 'sync',
        'seq': seq,
        'track': track.toJson(),
        if (streamUri != null && streamUri.startsWith('http')) 'streamUrl': streamUri,
        'positionMs': positionMs,
        'isPlaying': isPlaying,
        'startAtHostMs': now,
        'sentAtHostMs': now,
        'syncEnabled': true,
      });
      unawaited(_pushHostRoomToFirestore(force: true));
      return 0;
    }

    if (hasLan && leadMs == null) {
      // Phase 1: Broadcast `prepare` (`awaitingGo: true`) and wait for LAN Ready ACKs
      _awaitingReadySeq = seq;
      _readyClientIds.clear();
      final completer = Completer<void>();
      _readyCompleter = completer;

      final fallbackStartAt = now + 2000;
      _hostStartAtMs = fallbackStartAt;

      _broadcastLan({
        'type': 'sync',
        'seq': seq,
        'track': track.toJson(),
        if (streamUri != null && streamUri.startsWith('http')) 'streamUrl': streamUri,
        'positionMs': positionMs,
        'isPlaying': true,
        'awaitingGo': true,
        'startAtHostMs': fallbackStartAt,
        'sentAtHostMs': now,
        'syncEnabled': true,
      });
      unawaited(_pushHostRoomToFirestore(force: true));

      await Future.any([
        completer.future,
        Future.delayed(const Duration(milliseconds: 1550)),
      ]);
      if (_awaitingReadySeq == seq) {
        _awaitingReadySeq = -1;
        _readyCompleter = null;
      }
      if (!isHostSyncActive || _seq != seq) return 0;

      // Phase 2: All guests ready -> broadcast exact unified GO timestamp (+180ms)
      final goNow = DateTime.now().millisecondsSinceEpoch;
      const goLeadMs = 180;
      final goStartAt = goNow + goLeadMs;
      _hostStartAtMs = goStartAt;
      _hostSentAtMs = goNow;

      _broadcastLan({
        'type': 'go',
        'seq': seq,
        'trackId': track.id,
        'positionMs': positionMs,
        'startAtHostMs': goStartAt,
        'sentAtHostMs': goNow,
      });
      unawaited(_pushHostRoomToFirestore(force: true));
      return goLeadMs;
    }

    // Cloud-only fallback or explicit leadMs: push immediately & subtract upload duration
    final effectiveLead = leadMs ?? 950;
    final startAt = now + effectiveLead;
    _hostStartAtMs = startAt;

    final payload = {
      'type': 'sync',
      'seq': seq,
      'track': track.toJson(),
      if (streamUri != null && streamUri.startsWith('http')) 'streamUrl': streamUri,
      'positionMs': positionMs,
      'isPlaying': isPlaying,
      'startAtHostMs': startAt,
      'sentAtHostMs': now,
      'syncEnabled': true,
    };

    _broadcastLan(payload);
    await _pushHostRoomToFirestore(force: true);
    final elapsed = DateTime.now().millisecondsSinceEpoch - now;
    return max(0, effectiveLead - elapsed);
  }

  /// Returns exact countdown ms Host should wait before unpausing locally.
  int onHostPlayPauseSeek({
    required bool isPlaying,
    required int positionMs,
    bool isSeek = false,
  }) {
    if (!isHostSyncActive) return 0;
    final track = _audioHandler?.currentTrack ?? _hostTrack;
    if (track == null) return 0;

    final now = DateTime.now().millisecondsSinceEpoch;
    final lead = isPlaying && _hasConnectedGuests
        ? (_lanClients.isNotEmpty ? 160 : 550)
        : 0;
    final startAt = now + lead;

    _seq++;
    _hostTrack = track;
    _hostPositionMs = positionMs;
    _hostIsPlaying = isPlaying;
    _hostStartAtMs = startAt;
    _hostSentAtMs = now;

    final payload = {
      'type': 'sync',
      'seq': _seq,
      'track': track.toJson(),
      if (_hostStreamUrl != null && _hostStreamUrl!.startsWith('http'))
        'streamUrl': _hostStreamUrl,
      'positionMs': positionMs,
      'isPlaying': isPlaying,
      'isSeek': isSeek,
      'startAtHostMs': startAt,
      'sentAtHostMs': now,
      'syncEnabled': true,
    };

    _broadcastLan(payload);
    unawaited(_pushHostRoomToFirestore(force: true));
    return lead;
  }

  void _emitHostHeartbeat() {
    if (!isHostSyncActive) return;
    final player = _audioHandler?.player;
    final track = _audioHandler?.currentTrack;
    if (player == null || track == null) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final pos = player.position.inMilliseconds;
    final playing = player.playing;
    _hostPositionMs = pos;
    _hostIsPlaying = playing;
    _hostSentAtMs = now;

    _broadcastLan({
      'type': 'tick',
      'seq': _seq,
      'trackId': track.id,
      'positionMs': pos,
      'isPlaying': playing,
      'sentAtHostMs': now,
    });
  }

  // ==================== GUEST SESSION ====================

  Future<({bool success, String? error})> joinRoom(String rawCodeOrPayload) async {
    await leaveSession();
    await _ensurePrefsLoaded();

    final trimmed = rawCodeOrPayload.trim();
    String code = trimmed;
    final qrIps = <String>[];
    int? qrPort;

    if (trimmed.startsWith('seeder_jam:')) {
      final parts = trimmed.split(':');
      if (parts.length >= 2) code = parts[1].trim();
      if (parts.length >= 4) {
        for (final ip in parts[2].split(',')) {
          final clean = ip.trim();
          if (clean.isNotEmpty) qrIps.add(clean);
        }
        qrPort = int.tryParse(parts[3].trim());
      }
    }

    code = code.replaceAll(RegExp(r'\s+'), '');
    if (code.length < 4) {
      return (success: false, error: 'Enter the 6-digit room code from the host.');
    }

    statusNotifier.value = 'Connecting to room $code...';

    // Fetch room info from Firestore
    final room = await _fetchFirestoreRoom(code);
    if (room == null && (qrIps.isEmpty || qrPort == null)) {
      statusNotifier.value = null;
      return (success: false, error: 'Room $code not found or expired.');
    }

    final members = (room?['members'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(JamMember.fromJson)
        .toList();
    if (members.length >= maxDevices && !members.any((m) => m.id == _deviceId)) {
      statusNotifier.value = null;
      return (success: false, error: 'Room is full (max 5 connected devices).');
    }

    final candidateIps = <String>[];
    void addCandidate(String? ip) {
      final clean = (ip ?? '').trim();
      if (clean.isNotEmpty && !candidateIps.contains(clean)) {
        candidateIps.add(clean);
      }
    }

    for (final ip in qrIps) {
      addCandidate(ip);
    }
    final roomLanIps = room?['lanIps'];
    if (roomLanIps is List) {
      for (final item in roomLanIps) {
        addCandidate(item?.toString());
      }
    }
    addCandidate(room?['lanIp']?.toString());

    final lanPort = qrPort ?? (room?['lanPort'] as num?)?.toInt();

    roleNotifier.value = JamRole.guest;
    syncEnabledNotifier.value = true;
    roomCodeNotifier.value = code;
    _lastAppliedSeq = -1;
    _lastAppliedSignature = '';
    _bestRttMs = 999999;
    _clockOffsetMs = 0;
    _ntpSamples.clear();

    // 1. Race direct LAN WebSocket across all non-cellular host IPs (~2-15ms RTT)
    bool lanOk = false;
    if (candidateIps.isNotEmpty && lanPort != null && lanPort > 0) {
      lanOk = await _connectGuestLanWebSocket(candidateIps, lanPort);
    }
    isLanConnectedNotifier.value = lanOk;

    if (lanOk) {
      statusNotifier.value = 'Connected on Ramp';
      _guestNtpTimer?.cancel();
      _guestNtpTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) {
        _sendNtpPing();
      });
    } else {
      statusNotifier.value = 'Connected on Ramp';
      await _registerGuestInFirestoreRoom(code);
      if (room != null) {
        await _handleFirestoreRoomUpdateAsGuest(room);
      }
      _guestPollTimer?.cancel();
      _guestPollTimer = Timer.periodic(const Duration(milliseconds: 450), (_) {
        _pollFirestoreAsGuest(code);
      });
    }

    return (success: true, error: null);
  }

  Future<bool> _connectGuestLanWebSocket(List<String> candidateIps, int port) async {
    try {
      WebSocket? winningWs;
      final firstCompleter = Completer<WebSocket?>();
      int pending = candidateIps.length;

      for (final ip in candidateIps) {
        WebSocket.connect('ws://$ip:$port')
            .timeout(const Duration(milliseconds: 1400))
            .then((ws) {
          if (winningWs == null && !firstCompleter.isCompleted) {
            winningWs = ws;
            firstCompleter.complete(ws);
          } else {
            ws.close().catchError((_) {});
          }
        }).catchError((_) {
          pending--;
          if (pending <= 0 && !firstCompleter.isCompleted) {
            firstCompleter.complete(null);
          }
        });
      }

      final ws = await firstCompleter.future.timeout(
        const Duration(milliseconds: 1500),
        onTimeout: () => null,
      );
      if (ws == null) return false;
      _guestWs = ws;

      ws.listen(
        (raw) {
          try {
            final msg = jsonDecode(raw.toString()) as Map<String, dynamic>;
            _handleGuestLanMessage(msg);
          } catch (_) {}
        },
        onDone: () {
          if (roleNotifier.value == JamRole.guest) {
            isLanConnectedNotifier.value = false;
            final code = roomCodeNotifier.value;
            if (code != null) {
              statusNotifier.value = 'Switched to Cloud Sync';
              _guestPollTimer?.cancel();
              _guestPollTimer = Timer.periodic(const Duration(milliseconds: 450), (_) {
                _pollFirestoreAsGuest(code);
              });
            }
          }
        },
        onError: (_) {},
      );

      ws.add(jsonEncode({
        'type': 'hello',
        'deviceId': _deviceId,
        'deviceName': _deviceName,
      }));

      // Fast 6-ping burst spaced 25ms apart to lock NTP clock offset within ~2-5ms
      for (int i = 0; i < 6; i++) {
        Future.delayed(Duration(milliseconds: 15 + i * 28), () {
          _sendNtpPing();
        });
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _sendNtpPing() {
    final ws = _guestWs;
    if (ws == null) return;
    try {
      ws.add(jsonEncode({
        'type': 'ntp_ping',
        't0': DateTime.now().millisecondsSinceEpoch,
        if (_bestRttMs < 999999) 'lastRtt': _bestRttMs,
      }));
    } catch (_) {}
  }

  Future<void> _requestHostResync() async {
    final ws = _guestWs;
    if (ws != null) {
      try {
        ws.add(jsonEncode({'type': 'request_resync'}));
        return;
      } catch (_) {}
    }
    final code = roomCodeNotifier.value;
    if (code != null) {
      await _pollFirestoreAsGuest(code);
    }
  }

  void _handleGuestLanMessage(Map<String, dynamic> msg) {
    final type = msg['type']?.toString();
    if (type == 'ntp_pong') {
      final t0 = (msg['t0'] as num?)?.toInt() ?? 0;
      final t1 = (msg['t1'] as num?)?.toInt() ?? 0;
      final t2 = (msg['t2'] as num?)?.toInt() ?? 0;
      final t3 = DateTime.now().millisecondsSinceEpoch;
      final rtt = (t3 - t0) - (t2 - t1);
      final offset = (((t1 - t0) + (t2 - t3)) / 2).round();
      if (rtt >= 0 && rtt < 1000) {
        _ntpSamples.add((rtt: rtt, offset: offset));
        if (_ntpSamples.length > 8) {
          _ntpSamples.removeAt(0);
        }
        // Pick sample with minimum RTT in recent sliding window (tracks clock drift accurately)
        var best = _ntpSamples.first;
        for (final s in _ntpSamples) {
          if (s.rtt < best.rtt) best = s;
        }
        _bestRttMs = best.rtt;
        _clockOffsetMs = best.offset;
        rttMsNotifier.value = best.rtt;
      }
      return;
    }

    if (type == 'members') {
      final list = (msg['members'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(JamMember.fromJson)
          .toList();
      membersNotifier.value = List.unmodifiable(list);
      return;
    }

    if (type == 'rejected') {
      statusNotifier.value = msg['reason']?.toString() ?? 'Connection rejected';
      leaveSession();
      return;
    }

    if (type == 'kicked' || type == 'ended') {
      statusNotifier.value = 'Host ended the session';
      leaveSession();
      return;
    }

    if (type == 'volume') {
      final vol = (msg['volume'] as num?)?.toDouble();
      if (vol != null && isGuestSyncActive) {
        final clamped = vol.clamp(0.0, 1.0);
        hostVolumeNotifier.value = clamped;
        _audioHandler?.player.setVolume(clamped).catchError((_) {});
      }
      return;
    }

    if (!isGuestSyncActive) return;

    if (type == 'sync') {
      _applyRemoteSyncPayload(msg);
    } else if (type == 'go') {
      _handleGuestGoSignal(msg);
    } else if (type == 'tick') {
      _applyRemoteTick(msg);
    }
  }

  void _handleGuestGoSignal(Map<String, dynamic> msg) {
    final handler = _audioHandler;
    if (handler == null || !isGuestSyncActive) return;
    final seq = (msg['seq'] as num?)?.toInt() ?? -1;
    final trackId = msg['trackId']?.toString();
    if (seq != _lastAppliedSeq || trackId == null || handler.currentTrack?.id != trackId) {
      return;
    }
    if (_isApplyingRemoteSync) {
      // Guest still finishing buffering; fallback timer or post-load check handles it
      return;
    }

    final posMs = (msg['positionMs'] as num?)?.toInt() ?? 0;
    final startAtHostMs = (msg['startAtHostMs'] as num?)?.toInt() ?? 0;
    if (startAtHostMs <= 0) return;

    _scheduleAlignedGuestPlay(handler, seq, posMs, startAtHostMs);
  }

  void _scheduleAlignedGuestPlay(
    AudioPlayerHandler handler,
    int seq,
    int posMs,
    int startAtHostMs,
  ) {
    _scheduledStartTimer?.cancel();
    final estHostNow = DateTime.now().millisecondsSinceEpoch + _clockOffsetMs;
    final waitMs = (startAtHostMs - estHostNow) - manualOffsetMsNotifier.value;

    if (waitMs > 12) {
      _scheduledStartTimer = Timer(Duration(milliseconds: waitMs), () {
        if (!isGuestSyncActive || _lastAppliedSeq != seq) return;
        _suppressLocalEvents = true;
        try {
          // Track was pre-warmed & already positioned at posMs; play immediately with 0 seek delay!
          handler.player.play();
          driftMsNotifier.value = 0;
        } finally {
          _suppressLocalEvents = false;
        }
      });
    } else {
      final lateMs = max(0, -waitMs) + 65; // +65ms seek pipeline pre-lead
      final targetPos = posMs + lateMs;
      _suppressLocalEvents = true;
      handler.player.seek(Duration(milliseconds: targetPos)).then((_) {
        if (!isGuestSyncActive || _lastAppliedSeq != seq) return;
        handler.player.play();
        driftMsNotifier.value = 0;
      }).whenComplete(() {
        _suppressLocalEvents = false;
      });
    }
  }

  Future<void> _applyRemoteSyncPayload(Map<String, dynamic> msg) async {
    final handler = _audioHandler;
    if (handler == null || !isGuestSyncActive) return;

    final trackRaw = msg['track'];
    if (trackRaw is! Map<String, dynamic>) return;
    final track = MusicTrack.fromJson(trackRaw);
    if (track.id.isEmpty) return;

    final seq = (msg['seq'] as num?)?.toInt() ?? 0;
    final posMs = (msg['positionMs'] as num?)?.toInt() ?? 0;
    final isPlaying = msg['isPlaying'] == true;
    final awaitingGo = msg['awaitingGo'] == true;
    final startAtHostMs = (msg['startAtHostMs'] as num?)?.toInt() ??
        (msg['sentAtHostMs'] as num?)?.toInt() ??
        (DateTime.now().millisecondsSinceEpoch + _clockOffsetMs);
    final streamUrl = msg['streamUrl']?.toString();

    final sig = '$seq|${track.id}|$isPlaying|$awaitingGo|$startAtHostMs|$posMs';
    if (sig == _lastAppliedSignature) return;
    _lastAppliedSignature = sig;
    _lastAppliedSeq = seq;

    _scheduledStartTimer?.cancel();
    _speedCorrectionTimer?.cancel();
    _isApplyingRemoteSync = true;
    _suppressLocalEvents = true;

    try {
      final isNewTrack = handler.currentTrack?.id != track.id ||
          handler.player.processingState.name == 'idle';

      if (isNewTrack) {
        await handler.playSyncedAsGuest(
          track: track,
          preResolvedStreamUrl: streamUrl,
          initialPositionMs: posMs,
        );
      } else {
        await handler.player.setSpeed(1.0);
        if (!isPlaying || awaitingGo) {
          await handler.player.pause();
        }
        await handler.player.seek(Duration(milliseconds: posMs));
      }

      if (!isGuestSyncActive || seq != _lastAppliedSeq) return;

      if (!isPlaying) {
        await handler.player.pause();
        driftMsNotifier.value = 0;
        return;
      }

      // Send READY ACK back to LAN Host and wait briefly if Host hasn't fired GO yet
      if (awaitingGo && _guestWs != null) {
        try {
          _guestWs!.add(jsonEncode({
            'type': 'ready',
            'seq': seq,
            'trackId': track.id,
          }));
        } catch (_) {}
      }

      _scheduleAlignedGuestPlay(handler, seq, posMs, startAtHostMs);
    } finally {
      _suppressLocalEvents = false;
      _isApplyingRemoteSync = false;
    }
  }

  Future<void> _applyRemoteTick(Map<String, dynamic> msg) async {
    final handler = _audioHandler;
    if (handler == null || _isApplyingRemoteSync || !isGuestSyncActive) return;

    final tickSeq = (msg['seq'] as num?)?.toInt();
    if (tickSeq != null && _lastAppliedSeq >= 0 && tickSeq != _lastAppliedSeq) return;

    final trackId = msg['trackId']?.toString();
    if (trackId == null || handler.currentTrack?.id != trackId) return;

    final hostPlaying = msg['isPlaying'] == true;
    final hostPosMs = (msg['positionMs'] as num?)?.toInt() ?? 0;
    final sentAtHostMs = (msg['sentAtHostMs'] as num?)?.toInt() ?? 0;
    if (sentAtHostMs <= 0) return;

    if (!hostPlaying) {
      _scheduledStartTimer?.cancel();
      if (handler.player.playing) {
        _suppressLocalEvents = true;
        try {
          await handler.player.setSpeed(1.0);
          await handler.player.pause();
          await handler.player.seek(Duration(milliseconds: hostPosMs));
        } finally {
          _suppressLocalEvents = false;
        }
      }
      driftMsNotifier.value = 0;
      return;
    }

    if (!handler.player.playing) {
      if (_scheduledStartTimer?.isActive != true) {
        final estHostNow = DateTime.now().millisecondsSinceEpoch + _clockOffsetMs;
        final elapsedSinceSent = max(0, estHostNow - sentAtHostMs);
        final catchUpPos = hostPosMs + elapsedSinceSent + manualOffsetMsNotifier.value + 65;
        _suppressLocalEvents = true;
        try {
          await handler.player.seek(Duration(milliseconds: catchUpPos));
          handler.player.play();
        } finally {
          _suppressLocalEvents = false;
        }
      }
      return;
    }

    final estHostNow = DateTime.now().millisecondsSinceEpoch + _clockOffsetMs;
    final elapsedSinceSent = max(0, estHostNow - sentAtHostMs);
    final expectedPosMs = hostPosMs + elapsedSinceSent + manualOffsetMsNotifier.value;
    final actualPosMs = handler.player.position.inMilliseconds;
    final drift = actualPosMs - expectedPosMs;
    driftMsNotifier.value = drift;

    if (drift.abs() <= 18) {
      _speedCorrectionTimer?.cancel();
      if (handler.player.speed != 1.0) {
        await handler.player.setSpeed(1.0);
      }
      return;
    }

    if (drift.abs() <= 180) {
      // Smooth proportional speed lock across 350ms ticks so micro-drift vanishes rapidly
      _speedCorrectionTimer?.cancel();
      final double targetSpeed;
      if (drift.abs() > 75) {
        targetSpeed = drift > 0 ? 0.90 : 1.10;
      } else {
        targetSpeed = drift > 0 ? 0.95 : 1.05;
      }
      await handler.player.setSpeed(targetSpeed);
      _speedCorrectionTimer = Timer(const Duration(milliseconds: 750), () {
        handler.player.setSpeed(1.0).catchError((_) {});
      });
    } else {
      _speedCorrectionTimer?.cancel();
      _suppressLocalEvents = true;
      try {
        await handler.player.setSpeed(1.0);
        await handler.player.seek(Duration(milliseconds: expectedPosMs + 65));
      } finally {
        _suppressLocalEvents = false;
      }
    }
  }

  // ==================== FIRESTORE FALLBACK SYNC ====================

  Future<bool> _pushHostRoomToFirestore({bool force = false}) async {
    final code = roomCodeNotifier.value;
    if (roleNotifier.value != JamRole.host || code == null) return false;

    final now = DateTime.now().millisecondsSinceEpoch;
    final track = _hostTrack ?? _audioHandler?.currentTrack;
    final livePos = _audioHandler?.player.position.inMilliseconds ?? _hostPositionMs;
    final isPlaying = _audioHandler?.player.playing ?? _hostIsPlaying;

    final fields = <String, dynamic>{
      'code': _fsVal(code),
      'hostId': _fsVal(_deviceId),
      'hostName': _fsVal(_deviceName),
      if (_lanIp != null) 'lanIp': _fsVal(_lanIp!),
      if (_lanIps.isNotEmpty) 'lanIps': _fsVal(_lanIps),
      if (_lanPort != null) 'lanPort': _fsVal(_lanPort!),
      'syncEnabled': _fsVal(syncEnabledNotifier.value),
      'hostVolume': _fsVal(hostVolumeNotifier.value),
      'seq': _fsVal(_seq),
      'maxDevices': _fsVal(maxDevices),
      'updatedAtMs': _fsVal(now),
      'members': _fsVal(membersNotifier.value.map((m) => m.toJson()).toList()),
      if (track != null)
        'playback': _fsVal({
          'seq': _seq,
          'track': track.toJson(),
          if (_hostStreamUrl != null && _hostStreamUrl!.startsWith('http'))
            'streamUrl': _hostStreamUrl,
          'positionMs': livePos,
          'isPlaying': isPlaying,
          'startAtHostMs': _hostStartAtMs > 0 ? _hostStartAtMs : now,
          'sentAtHostMs': now,
        }),
    };

    try {
      final res = await _httpClient
          .patch(
            Uri.parse('$_fsBase/seeder_jams/$code'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'fields': fields}),
          )
          .timeout(const Duration(seconds: 6));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  Future<void> _pollCloudRoomMembersAsHost() async {
    final code = roomCodeNotifier.value;
    if (roleNotifier.value != JamRole.host || code == null) return;
    final room = await _fetchFirestoreRoom(code);
    if (room == null) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final incoming = (room['members'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(JamMember.fromJson);

    bool changed = false;
    for (final m in incoming) {
      if (m.id.isEmpty || m.id == _deviceId || _lanClients.containsKey(m.id)) continue;
      if (_totalGuestCount >= maxDevices - 1) continue;
      if (!_cloudGuests.containsKey(m.id)) changed = true;
      _cloudGuests[m.id] = (member: m, lastSeenMs: now);
    }
    _cloudGuests.removeWhere((_, v) => now - v.lastSeenMs > 25000);
    if (changed) {
      _refreshHostMembersNotifier();
      _broadcastMembersLan();
    }
    if (isHostSyncActive) {
      unawaited(_pushHostRoomToFirestore());
    }
  }

  Future<Map<String, dynamic>?> _fetchFirestoreRoom(String code) async {
    try {
      final t0 = DateTime.now().millisecondsSinceEpoch;
      final res = await _httpClient
          .get(Uri.parse('$_fsBase/seeder_jams/$code'))
          .timeout(const Duration(seconds: 5));
      final t1 = DateTime.now().millisecondsSinceEpoch;
      if (res.statusCode != 200) return null;
      final doc = jsonDecode(res.body) as Map<String, dynamic>;
      final fields = doc['fields'] as Map<String, dynamic>? ?? {};
      final decoded = <String, dynamic>{};
      fields.forEach((k, v) {
        decoded[k] = _fromFsVal(v);
      });

      // Calibrate clock offset against Firestore timestamp on cloud fallback
      if (!isLanConnectedNotifier.value) {
        final updatedMs = (decoded['updatedAtMs'] as num?)?.toInt() ?? 0;
        final rtt = t1 - t0;
        if (updatedMs > 0 && (rtt <= (_bestRttMs * 1.15).round() || _bestRttMs > 1200)) {
          _bestRttMs = min(_bestRttMs, rtt);
          rttMsNotifier.value = rtt;
          final pb = decoded['playback'] as Map<String, dynamic>?;
          final sentAt = (pb?['sentAtHostMs'] as num?)?.toInt() ?? updatedMs;
          _clockOffsetMs = sentAt - (t0 + (rtt ~/ 2));
        }
      }
      return decoded;
    } catch (_) {
      return null;
    }
  }

  Future<void> _registerGuestInFirestoreRoom(String code) async {
    final room = await _fetchFirestoreRoom(code);
    if (room == null) return;
    final list = (room['members'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(JamMember.fromJson)
        .where((m) => m.id != _deviceId)
        .toList();
    if (list.length >= maxDevices) return;
    list.add(JamMember(
      id: _deviceId,
      name: _deviceName,
      isHost: false,
      latencyMs: rttMsNotifier.value,
      viaLan: isLanConnectedNotifier.value,
      joinedAtMs: DateTime.now().millisecondsSinceEpoch,
    ));
    membersNotifier.value = List.unmodifiable(list);
    try {
      await _httpClient
          .patch(
            Uri.parse('$_fsBase/seeder_jams/$code?updateMask.fieldPaths=members'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'fields': {
                'members': _fsVal(list.map((m) => m.toJson()).toList()),
              }
            }),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  Future<void> _pollFirestoreAsGuest(String code) async {
    if (roleNotifier.value != JamRole.guest || isLanConnectedNotifier.value) return;
    final room = await _fetchFirestoreRoom(code);
    if (room == null) {
      statusNotifier.value = 'Host ended the session';
      await leaveSession();
      return;
    }
    await _handleFirestoreRoomUpdateAsGuest(room);
  }

  Future<void> _handleFirestoreRoomUpdateAsGuest(Map<String, dynamic> room) async {
    final members = (room['members'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(JamMember.fromJson)
        .toList();
    if (members.isNotEmpty) {
      membersNotifier.value = List.unmodifiable(members);
      // If Host removed/kicked this guest while in Cloud mode, pause & leave cleanly
      if (roleNotifier.value == JamRole.guest &&
          !isLanConnectedNotifier.value &&
          members.length > 1 &&
          !members.any((m) => m.id == _deviceId)) {
        await leaveSession();
        return;
      }
    }
    final remoteVol = (room['hostVolume'] as num?)?.toDouble();
    if (remoteVol != null && isGuestSyncActive) {
      final clamped = remoteVol.clamp(0.0, 1.0);
      if ((hostVolumeNotifier.value - clamped).abs() > 0.01) {
        hostVolumeNotifier.value = clamped;
        _audioHandler?.player.setVolume(clamped).catchError((_) {});
      }
    }
    if (room['syncEnabled'] == false || !isGuestSyncActive) return;

    final pb = room['playback'];
    if (pb is Map<String, dynamic>) {
      final seq = (pb['seq'] as num?)?.toInt() ?? 0;
      if (seq > _lastAppliedSeq) {
        await _applyRemoteSyncPayload(pb);
      } else if (pb['track'] is Map<String, dynamic>) {
        final trackId = (pb['track'] as Map<String, dynamic>)['id']?.toString();
        await _applyRemoteTick({
          'trackId': trackId,
          'positionMs': pb['positionMs'],
          'isPlaying': pb['isPlaying'],
          'sentAtHostMs': pb['sentAtHostMs'],
        });
      }
    }
  }

  // ==================== TEARDOWN ====================

  Future<void> leaveSession() async {
    final prevRole = roleNotifier.value;
    final prevCode = roomCodeNotifier.value;

    _hostHeartbeatTimer?.cancel();
    _hostFirestoreSyncTimer?.cancel();
    _guestPollTimer?.cancel();
    _guestNtpTimer?.cancel();
    _scheduledStartTimer?.cancel();
    _speedCorrectionTimer?.cancel();
    _volumeFsThrottle?.cancel();

    // Always pause the song on ending Ramp or when an individual device disconnects
    if (prevRole != JamRole.none) {
      try {
        await _audioHandler?.player.pause();
      } catch (_) {}
      try {
        await _audioHandler?.player.setSpeed(1.0);
        await _audioHandler?.player.setVolume(1.0);
      } catch (_) {}
    }

    if (prevRole == JamRole.host) {
      _broadcastLan({'type': 'ended'});
      for (final entry in _lanClients.values) {
        try {
          await entry.ws.close();
        } catch (_) {}
      }
      _lanClients.clear();
      _cloudGuests.clear();
      try {
        await _wsServer?.close(force: true);
      } catch (_) {}
      _wsServer = null;
      if (prevCode != null) {
        _httpClient.delete(Uri.parse('$_fsBase/seeder_jams/$prevCode')).catchError((_) => http.Response('', 500));
      }
    } else if (prevRole == JamRole.guest) {
      try {
        _guestWs?.add(jsonEncode({'type': 'bye', 'deviceId': _deviceId}));
        await _guestWs?.close();
      } catch (_) {}
      _guestWs = null;
    }

    roleNotifier.value = JamRole.none;
    syncEnabledNotifier.value = true;
    hostVolumeNotifier.value = 1.0;
    roomCodeNotifier.value = null;
    membersNotifier.value = const [];
    isLanConnectedNotifier.value = false;
    driftMsNotifier.value = 0;
    rttMsNotifier.value = 0;
    statusNotifier.value = null;
    _lanIp = null;
    _lanIps = const [];
    _lanPort = null;
    _awaitingReadySeq = -1;
    _readyClientIds.clear();
    _readyCompleter = null;
    _lastAppliedSeq = -1;
    _lastAppliedSignature = '';
    _clockOffsetMs = 0;
    _bestRttMs = 999999;
    _ntpSamples.clear();
    _suppressLocalEvents = false;
    _isApplyingRemoteSync = false;
  }

  String buildInviteQrPayload() {
    final code = roomCodeNotifier.value ?? '';
    if (_lanIps.isNotEmpty && _lanPort != null) {
      return 'seeder_jam:$code:${_lanIps.take(2).join(',')}:$_lanPort';
    }
    if (_lanIp != null && _lanPort != null) {
      return 'seeder_jam:$code:$_lanIp:$_lanPort';
    }
    return 'seeder_jam:$code';
  }

  static Map<String, dynamic> _fsVal(dynamic value) {
    if (value == null) return {'nullValue': null};
    if (value is bool) return {'booleanValue': value};
    if (value is int) return {'integerValue': value.toString()};
    if (value is double) return {'doubleValue': value};
    if (value is String) return {'stringValue': value};
    if (value is List) {
      return {
        'arrayValue': {'values': value.map(_fsVal).toList()}
      };
    }
    if (value is Map) {
      final mapped = <String, dynamic>{};
      value.forEach((k, v) {
        if (v != null) mapped[k.toString()] = _fsVal(v);
      });
      return {
        'mapValue': {'fields': mapped}
      };
    }
    return {'stringValue': value.toString()};
  }

  static dynamic _fromFsVal(dynamic raw) {
    if (raw is! Map<String, dynamic>) return null;
    if (raw.containsKey('nullValue')) return null;
    if (raw.containsKey('booleanValue')) return raw['booleanValue'];
    if (raw.containsKey('integerValue')) return int.tryParse(raw['integerValue'].toString()) ?? 0;
    if (raw.containsKey('doubleValue')) return (raw['doubleValue'] as num).toDouble();
    if (raw.containsKey('stringValue')) return raw['stringValue'];
    if (raw.containsKey('arrayValue')) {
      final values = (raw['arrayValue'] as Map<String, dynamic>?)?['values'] as List<dynamic>? ?? [];
      return values.map(_fromFsVal).toList();
    }
    if (raw.containsKey('mapValue')) {
      final fields = (raw['mapValue'] as Map<String, dynamic>?)?['fields'] as Map<String, dynamic>? ?? {};
      final out = <String, dynamic>{};
      fields.forEach((k, v) {
        out[k] = _fromFsVal(v);
      });
      return out;
    }
    return null;
  }
}
