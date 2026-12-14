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
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (ctx) => SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 20),
          decoration: BoxDecoration(
            color: const Color(0xFF14131E),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              const SizedBox(height: 18),
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.logout_rounded,
                  color: Color(0xFFF87171),
                  size: 24,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: () => Navigator.of(ctx).pop(true),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                  child: Text(confirmLabel),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text(
                  'Cancel',
                  style: TextStyle(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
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
      message:
          '${session.deviceName} will be signed out of your Seeder account right away.',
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
          ok
              ? '${session.deviceName} signed out'
              : 'Could not terminate session. Try again.',
        ),
        backgroundColor: const Color(0xFF1E1C2A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  Future<void> _terminateAllOthers(List<DeviceSession> others) async {
    final confirmed = await _showConfirmSheet(
      title: 'Sign Out Other Devices?',
      message:
          'All ${others.length} other active sessions will be revoked immediately.',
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
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          // Soft ambient glow matching Profile screen
          Positioned(
            top: -120,
            left: -80,
            right: -80,
            height: 290,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.35, -0.2),
                    radius: 0.95,
                    colors: [
                      AppTheme.accent.withValues(alpha: 0.2),
                      AppTheme.accent.withValues(alpha: 0.04),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Minimal floating top bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                  child: Row(
                    children: [
                      _CircleBtn(
                        icon: Icons.arrow_back_rounded,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const Spacer(),
                      _CircleBtn(
                        icon: Icons.refresh_rounded,
                        onTap: _loadSessions,
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: ValueListenableBuilder<CloudUserProfile?>(
                    valueListenable: CloudSyncService().userNotifier,
                    builder: (context, user, _) {
                      if (user == null) {
                        return _GuestDevicesPrompt(
                          onSignIn: () async {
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
                        );
                      }

                      if (_loading) {
                        return const Center(
                          child: CircularProgressIndicator(
                            color: AppTheme.accentLight,
                            strokeWidth: 2.2,
                          ),
                        );
                      }

                      if (_error != null) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _error!,
                                  style: const TextStyle(
                                    color: AppTheme.textSecondary,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                ElevatedButton(
                                  onPressed: _loadSessions,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: const Color(0xFF0A0A10),
                                    elevation: 0,
                                    shape: const StadiumBorder(),
                                  ),
                                  child: const Text(
                                    'Try Again',
                                    style: TextStyle(fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      return RefreshIndicator(
                        color: AppTheme.accentLight,
                        backgroundColor: const Color(0xFF14131E),
                        onRefresh: _loadSessions,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
                          children: [
                            // Editorial screen heading
                            const Text(
                              'Devices',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.9,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              totalCount <= 1
                                  ? 'Only this device is active'
                                  : '$totalCount active sessions on your account',
                              style: const TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 13.5,
                              ),
                            ),

                            const SizedBox(height: 26),
                            const _MicroLabel('THIS DEVICE'),

                            // Clean horizontal hero row matching Profile
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 16,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF14131E),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.06),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.smartphone_rounded,
                                    color: AppTheme.accentLight,
                                    size: 24,
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          currentList.isNotEmpty
                                              ? currentList.first.deviceName
                                              : 'Android Phone',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.2,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        const Text(
                                          'Current device',
                                          style: TextStyle(
                                            color: AppTheme.textSecondary,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF1DB954)
                                          .withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.circle,
                                          size: 6,
                                          color: Color(0xFF1DB954),
                                        ),
                                        SizedBox(width: 5),
                                        Text(
                                          'Active',
                                          style: TextStyle(
                                            color: Color(0xFF1DB954),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 26),
                            const _MicroLabel('OTHER SESSIONS'),

                            if (otherList.isEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 28,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF14131E),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.06),
                                  ),
                                ),
                                child: const Column(
                                  children: [
                                    Icon(
                                      Icons.shield_outlined,
                                      color: AppTheme.textMuted,
                                      size: 26,
                                    ),
                                    SizedBox(height: 10),
                                    Text(
                                      'No other devices',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'Web and QR-linked sessions appear here automatically.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: AppTheme.textSecondary,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else
                              ClipRRect(
                                borderRadius: BorderRadius.circular(20),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF14131E),
                                    borderRadius: BorderRadius.circular(20),
                                    border: Border.all(
                                      color: Colors.white.withValues(alpha: 0.06),
                                    ),
                                  ),
                                  child: Column(
                                    children: [
                                      for (var i = 0; i < otherList.length; i++) ...[
                                        _SessionRow(
                                          session: otherList[i],
                                          icon: _platformIcon(
                                            otherList[i].platform,
                                          ),
                                          platformLabel: _platformLabel(
                                            otherList[i].platform,
                                          ),
                                          terminating: _terminatingIds
                                              .contains(otherList[i].docId),
                                          onTerminate: () =>
                                              _confirmAndTerminate(otherList[i]),
                                        ),
                                        if (i < otherList.length - 1)
                                          Padding(
                                            padding:
                                                const EdgeInsets.only(left: 58),
                                            child: Container(
                                              height: 0.6,
                                              color: Colors.white
                                                  .withValues(alpha: 0.06),
                                            ),
                                          ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),

                            if (otherList.length >= 2) ...[
                              const SizedBox(height: 18),
                              SizedBox(
                                width: double.infinity,
                                height: 48,
                                child: OutlinedButton(
                                  onPressed: _terminatingAll
                                      ? null
                                      : () => _terminateAllOthers(otherList),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFF87171),
                                    side: BorderSide(
                                      color: Colors.white.withValues(alpha: 0.09),
                                    ),
                                    backgroundColor: const Color(0xFF14131E),
                                    shape: const StadiumBorder(),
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
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                          ),
                                        ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionRow extends StatelessWidget {
  final DeviceSession session;
  final IconData icon;
  final String platformLabel;
  final bool terminating;
  final VoidCallback onTerminate;

  const _SessionRow({
    required this.session,
    required this.icon,
    required this.platformLabel,
    required this.terminating,
    required this.onTerminate,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: terminating ? null : onTerminate,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          child: Row(
            children: [
              Icon(icon, color: Colors.white70, size: 22),
              const SizedBox(width: 18),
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
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$platformLabel · ${session.relativeLastActive}',
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 12,
                      ),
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
      ),
    );
  }
}

class _MicroLabel extends StatelessWidget {
  final String text;
  const _MicroLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 9),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
          color: AppTheme.textMuted,
        ),
      ),
    );
  }
}

class _CircleBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _CircleBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.06),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, color: Colors.white, size: 20),
        ),
      ),
    );
  }
}

class _GuestDevicesPrompt extends StatelessWidget {
  final VoidCallback onSignIn;
  const _GuestDevicesPrompt({required this.onSignIn});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.devices_rounded,
              color: AppTheme.accentLight,
              size: 38,
            ),
            const SizedBox(height: 14),
            const Text(
              'Sign in to manage devices',
              style: TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'See active sessions on your account and terminate any device you don\'t trust.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: onSignIn,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF0A0A10),
                  elevation: 0,
                  shape: const StadiumBorder(),
                ),
                child: const Text(
                  'Sign in to Seeder',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
