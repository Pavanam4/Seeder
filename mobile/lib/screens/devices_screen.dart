import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/cloud_sync_service.dart';
import '../services/device_session_service.dart';
import '../theme/app_theme.dart';
import 'login_screen.dart';

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  static const Color _bgDark = Color(0xFF0B0B0D);
  static const Color _sheetBg = Color(0xFF19191B);
  static const Color _sheetPopupBg = Color(0xFF1E1E22);

  final DeviceSessionService _sessionService = DeviceSessionService();

  bool _loading = true;
  bool _terminatingAll = false;
  final Set<String> _terminatingIds = {};
  List<DeviceSession> _sessions = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSessions();
  }

  Future<void> _loadSessions() async {
    final user = CloudSyncService().userNotifier.value;
    if (user == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _sessions = [];
          _error = null;
        });
      }
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await _sessionService.registerCurrentSession(user);
      final list = await _sessionService.fetchActiveSessions(user);
      if (!mounted) return;
      setState(() {
        _sessions = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not load active sessions.';
      });
    }
  }

  Future<bool?> _showConfirmSheet({
    required String title,
    required String message,
    required String confirmLabel,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      backgroundColor: _sheetPopupBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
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
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                style: const TextStyle(
                  color: Colors.white54,
                  fontSize: 13.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: Text(
                    confirmLabel,
                    style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                height: 42,
                child: TextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(color: Colors.white60, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmAndTerminate(DeviceSession session) async {
    final confirmed = await _showConfirmSheet(
      title: 'Terminate Session?',
      message: '${session.deviceName} will be signed out of your Seeder account immediately.',
      confirmLabel: 'Terminate Device',
    );

    if (confirmed != true || !mounted) return;
    HapticFeedback.mediumImpact();
    setState(() => _terminatingIds.add(session.docId));

    final ok = await _sessionService.terminateSession(session.docId);
    if (!mounted) return;

    setState(() {
      _terminatingIds.remove(session.docId);
      if (ok) {
        _sessions.removeWhere((s) => s.docId == session.docId);
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok ? '${session.deviceName} signed out' : 'Could not terminate session. Try again.',
        ),
      ),
    );
  }

  Future<void> _terminateAllOthers(List<DeviceSession> others) async {
    final confirmed = await _showConfirmSheet(
      title: 'Sign Out Other Devices?',
      message: 'All ${others.length} other active sessions will be signed out immediately.',
      confirmLabel: 'Sign Out All',
    );

    if (confirmed != true || !mounted) return;
    HapticFeedback.heavyImpact();
    setState(() => _terminatingAll = true);

    for (final s in others) {
      await _sessionService.terminateSession(s.docId);
    }

    if (!mounted) return;
    setState(() {
      _terminatingAll = false;
      _sessions.removeWhere((s) => !s.isCurrentDevice);
    });
  }

  IconData _platformIcon(String platform) {
    switch (platform.toLowerCase()) {
      case 'android':
      case 'ios':
        return Icons.smartphone_rounded;
      case 'desktop':
        return Icons.desktop_windows_rounded;
      default:
        return Icons.laptop_mac_rounded;
    }
  }

  String _platformLabel(String platform) {
    switch (platform.toLowerCase()) {
      case 'android':
        return 'Android';
      case 'ios':
        return 'iOS';
      case 'desktop':
        return 'Desktop Web';
      default:
        return 'Web';
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalCount = _sessions.length;
    final currentList = _sessions.where((s) => s.isCurrentDevice).toList();
    final otherList = _sessions.where((s) => !s.isCurrentDevice).toList();

    return Scaffold(
      backgroundColor: _bgDark,
      body: SafeArea(
        bottom: false,
        child: ValueListenableBuilder<CloudUserProfile?>(
          valueListenable: CloudSyncService().userNotifier,
          builder: (context, user, _) {
            final subtitleText = user == null
                ? 'Sign in to view & manage active sessions'
                : (_loading
                    ? 'Checking active sessions...'
                    : (totalCount <= 1
                        ? 'Only this device is active'
                        : '$totalCount active sessions on your account'));

            return Column(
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
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _loadSessions,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Refresh',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.white54,
                                    ),
                                  ),
                                  SizedBox(width: 6),
                                  Icon(Icons.refresh_rounded, size: 17, color: Colors.white54),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const CircleAvatar(
                        radius: 28,
                        backgroundColor: Color(0xFF262629),
                        child: Icon(Icons.devices_rounded, size: 26, color: Colors.white70),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Devices',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitleText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5, color: Colors.white54),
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
                      child: user == null
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(28),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.devices_rounded, color: AppTheme.accent, size: 36),
                                    const SizedBox(height: 14),
                                    const Text(
                                      'Sign in to manage devices',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    const Text(
                                      'See active sessions and sign out untrusted devices remotely.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: Colors.white54, fontSize: 13),
                                    ),
                                    const SizedBox(height: 20),
                                    SizedBox(
                                      width: double.infinity,
                                      height: 46,
                                      child: ElevatedButton(
                                        onPressed: () async {
                                          await Navigator.of(context).push(
                                            MaterialPageRoute(
                                              fullscreenDialog: true,
                                              builder: (routeCtx) => LoginScreen(
                                                showGuestSkip: false,
                                                onSuccess: () {
                                                  if (routeCtx.mounted) {
                                                    Navigator.of(routeCtx).pop();
                                                  }
                                                },
                                              ),
                                            ),
                                          );
                                          _loadSessions();
                                        },
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppTheme.accent,
                                          foregroundColor: Colors.black,
                                          elevation: 0,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                        ),
                                        child: const Text(
                                          'Sign in to Seeder',
                                          style: TextStyle(fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : _loading
                              ? const Center(
                                  child: CircularProgressIndicator(
                                    color: AppTheme.accent,
                                    strokeWidth: 2.4,
                                  ),
                                )
                              : _error != null
                                  ? Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(24),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              _error!,
                                              style: const TextStyle(color: Colors.white54, fontSize: 14),
                                            ),
                                            const SizedBox(height: 14),
                                            ElevatedButton(
                                              onPressed: _loadSessions,
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: AppTheme.accent,
                                                foregroundColor: Colors.black,
                                                elevation: 0,
                                              ),
                                              child: const Text(
                                                'Try Again',
                                                style: TextStyle(fontWeight: FontWeight.w800),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  : RefreshIndicator(
                                      color: AppTheme.accent,
                                      backgroundColor: _sheetPopupBg,
                                      onRefresh: _loadSessions,
                                      child: ListView(
                                        physics: const AlwaysScrollableScrollPhysics(
                                          parent: BouncingScrollPhysics(),
                                        ),
                                        padding: EdgeInsets.only(
                                          top: 8,
                                          bottom: MediaQuery.of(context).padding.bottom + 24,
                                        ),
                                        children: [
                                          const _DeviceSectionLabel('This Device'),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 20,
                                              vertical: 14,
                                            ),
                                            child: Row(
                                              children: [
                                                const Icon(
                                                  Icons.smartphone_rounded,
                                                  color: Colors.white70,
                                                  size: 21,
                                                ),
                                                const SizedBox(width: 14),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        currentList.isNotEmpty
                                                            ? currentList.first.deviceName
                                                            : 'Android Phone',
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 15,
                                                          fontWeight: FontWeight.w600,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 2),
                                                      const Text(
                                                        'Current active session',
                                                        style: TextStyle(
                                                          color: Colors.white54,
                                                          fontSize: 12.5,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Container(
                                                      width: 7,
                                                      height: 7,
                                                      decoration: const BoxDecoration(
                                                        color: AppTheme.accent,
                                                        shape: BoxShape.circle,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    const Text(
                                                      'Active',
                                                      style: TextStyle(
                                                        color: AppTheme.accent,
                                                        fontSize: 13,
                                                        fontWeight: FontWeight.w700,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                          const _DeviceSectionLabel('Other Sessions'),
                                          if (otherList.isEmpty)
                                            const Padding(
                                              padding: EdgeInsets.symmetric(
                                                horizontal: 20,
                                                vertical: 16,
                                              ),
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    Icons.shield_outlined,
                                                    color: Colors.white38,
                                                    size: 21,
                                                  ),
                                                  SizedBox(width: 14),
                                                  Expanded(
                                                    child: Text(
                                                      'No other devices signed in.',
                                                      style: TextStyle(
                                                        color: Colors.white54,
                                                        fontSize: 14,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            )
                                          else ...[
                                            for (var i = 0; i < otherList.length; i++) ...[
                                              if (i > 0) const _DeviceDivider(),
                                              _SessionListRow(
                                                session: otherList[i],
                                                icon: _platformIcon(otherList[i].platform),
                                                platformLabel: _platformLabel(otherList[i].platform),
                                                terminating:
                                                    _terminatingIds.contains(otherList[i].docId),
                                                onTerminate: () =>
                                                    _confirmAndTerminate(otherList[i]),
                                              ),
                                            ],
                                            if (otherList.length >= 2) ...[
                                              const SizedBox(height: 20),
                                              Padding(
                                                padding: const EdgeInsets.symmetric(horizontal: 20),
                                                child: SizedBox(
                                                  height: 46,
                                                  child: OutlinedButton(
                                                    onPressed: _terminatingAll
                                                        ? null
                                                        : () => _terminateAllOthers(otherList),
                                                    style: OutlinedButton.styleFrom(
                                                      foregroundColor: const Color(0xFFF87171),
                                                      side: BorderSide(
                                                        color: Colors.white.withValues(alpha: 0.16),
                                                      ),
                                                      shape: RoundedRectangleBorder(
                                                        borderRadius: BorderRadius.circular(8),
                                                      ),
                                                    ),
                                                    child: _terminatingAll
                                                        ? const SizedBox(
                                                            width: 18,
                                                            height: 18,
                                                            child: CircularProgressIndicator(
                                                              strokeWidth: 2,
                                                              color: Color(0xFFF87171),
                                                            ),
                                                          )
                                                        : const Text(
                                                            'Sign out all other devices',
                                                            style: TextStyle(
                                                              fontWeight: FontWeight.w600,
                                                              fontSize: 14,
                                                            ),
                                                          ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ],
                                      ),
                                    ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SessionListRow extends StatelessWidget {
  final DeviceSession session;
  final IconData icon;
  final String platformLabel;
  final bool terminating;
  final VoidCallback onTerminate;

  const _SessionListRow({
    required this.session,
    required this.icon,
    required this.platformLabel,
    required this.terminating,
    required this.onTerminate,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: terminating ? null : onTerminate,
      splashColor: Colors.white10,
      highlightColor: Colors.white.withValues(alpha: 0.04),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: Colors.white70, size: 21),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    session.deviceName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$platformLabel · ${session.relativeLastActive}',
                    style: const TextStyle(color: Colors.white54, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            terminating
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFFF87171),
                    ),
                  )
                : const Text(
                    'End',
                    style: TextStyle(
                      color: Color(0xFFF87171),
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

class _DeviceSectionLabel extends StatelessWidget {
  final String text;
  const _DeviceSectionLabel(this.text);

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

class _DeviceDivider extends StatelessWidget {
  const _DeviceDivider();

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
