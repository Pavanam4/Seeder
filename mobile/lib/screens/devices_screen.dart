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

  Future<void> _confirmAndTerminate(DeviceSession session) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF14131E),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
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
              const Text(
                'Terminate Session?',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${session.deviceName} will be signed out of your Seeder account.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEF4444),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text(
                        'Terminate',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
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
              ? 'Session terminated'
              : 'Could not terminate session. Try again.',
        ),
        backgroundColor: const Color(0xFF1E1C2A),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _terminateAllOthers(List<DeviceSession> others) async {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.65),
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF14131E),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Sign Out Other Devices?',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'All ${others.length} other active sessions will be terminated immediately.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEF4444),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: const StadiumBorder(),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: const Text(
                        'Sign Out All',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          Positioned(
            top: -120,
            left: -80,
            right: -80,
            height: 280,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.2, -0.3),
                    radius: 0.95,
                    colors: [
                      AppTheme.accent.withValues(alpha: 0.2),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                  child: Row(
                    children: [
                      _CircleBtn(
                        icon: Icons.arrow_back_rounded,
                        onTap: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 12),
                      const Text(
                        'Devices',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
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
                                const SizedBox(height: 14),
                                ElevatedButton(
                                  onPressed: _loadSessions,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: const Color(0xFF0A0A10),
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

                      final currentList =
                          _sessions.where((s) => s.isCurrentDevice).toList();
                      final otherList =
                          _sessions.where((s) => !s.isCurrentDevice).toList();

                      return RefreshIndicator(
                        color: AppTheme.accentLight,
                        backgroundColor: const Color(0xFF14131E),
                        onRefresh: _loadSessions,
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
                          children: [
                            const _MicroLabel('THIS DEVICE'),
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: const Color(0xFF14131E),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.06),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: AppTheme.accent
                                          .withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                    child: const Icon(
                                      Icons.smartphone_rounded,
                                      color: AppTheme.accentLight,
                                      size: 22,
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          currentList.isNotEmpty
                                              ? currentList.first.deviceName
                                              : 'Android Phone',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        const Row(
                                          children: [
                                            Icon(
                                              Icons.circle,
                                              size: 7,
                                              color: Color(0xFF1DB954),
                                            ),
                                            SizedBox(width: 6),
                                            Text(
                                              'Active now',
                                              style: TextStyle(
                                                color: Color(0xFF1DB954),
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 24),
                            const _MicroLabel('OTHER ACTIVE SESSIONS'),
                            if (otherList.isEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 26,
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
                                      Icons.verified_user_outlined,
                                      color: AppTheme.textMuted,
                                      size: 28,
                                    ),
                                    SizedBox(height: 10),
                                    Text(
                                      'Only this device is signed in',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    SizedBox(height: 4),
                                    Text(
                                      'Devices linked via QR or web login will show here.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: AppTheme.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            else
                              Container(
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
                                        icon: _platformIcon(otherList[i].platform),
                                        terminating: _terminatingIds
                                            .contains(otherList[i].docId),
                                        onTerminate: () =>
                                            _confirmAndTerminate(otherList[i]),
                                      ),
                                      if (i < otherList.length - 1)
                                        Padding(
                                          padding: const EdgeInsets.only(left: 68),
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
                                      color: const Color(0xFFEF4444)
                                          .withValues(alpha: 0.35),
                                    ),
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
                                          'Terminate all other sessions',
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
  final bool terminating;
  final VoidCallback onTerminate;

  const _SessionRow({
    required this.session,
    required this.icon,
    required this.terminating,
    required this.onTerminate,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: Colors.white, size: 20),
          ),
          const SizedBox(width: 13),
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
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  session.relativeLastActive,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          terminating
              ? const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFFF87171),
                    ),
                  ),
                )
              : TextButton(
                  onPressed: onTerminate,
                  style: TextButton.styleFrom(
                    backgroundColor:
                        const Color(0xFFEF4444).withValues(alpha: 0.12),
                    foregroundColor: const Color(0xFFF87171),
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Terminate',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
        ],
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
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF14131E),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.devices_rounded,
                color: AppTheme.accentLight,
                size: 36,
              ),
              const SizedBox(height: 14),
              const Text(
                'Sign in to manage devices',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'See active sessions on your account and terminate any device you don\'t trust.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 46,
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
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
