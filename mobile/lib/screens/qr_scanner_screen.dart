import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import '../services/cloud_sync_service.dart';
import '../services/device_session_service.dart';
import '../theme/app_theme.dart';
import 'login_screen.dart';

class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const String _defaultOrigin = 'https://seeder-07.vercel.app';
  static const String _qrRtdbBase =
      'https://playmusic-1bcca-default-rtdb.asia-southeast1.firebasedatabase.app/seeder_qr_sessions';

  late MobileScannerController _scannerController;
  late final AnimationController _scanLineController;

  bool _torchOn = false;
  bool _isSheetOpen = false;
  bool _isApproving = false;
  bool _isStarting = false;
  bool _cameraReady = false;
  String? _cameraError;
  bool _isPermissionError = false;
  String? _statusHint;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scannerController = _createController();
    _scanLineController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _safeStartCamera();
    });
  }

  MobileScannerController _createController() {
    return MobileScannerController(
      autoStart: false,
      detectionSpeed: DetectionSpeed.noDuplicates,
      facing: CameraFacing.back,
      formats: const [BarcodeFormat.qrCode],
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    if (state == AppLifecycleState.resumed && !_isSheetOpen) {
      // CameraX often drops or fails when returning from the Android permission dialog.
      if (!_cameraReady || _cameraError != null) {
        _safeStartCamera(recreateIfNeeded: true);
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _scannerController.stop().catchError((_) {});
    }
  }

  Future<void> _safeStartCamera({bool recreateIfNeeded = false}) async {
    if (_isStarting || !mounted) return;
    _isStarting = true;

    try {
      if (recreateIfNeeded) {
        final old = _scannerController;
        _scannerController = _createController();
        if (mounted) {
          setState(() {
            _cameraReady = false;
            _cameraError = null;
            _isPermissionError = false;
          });
        }
        await old.dispose().catchError((_) {});
      } else {
        await _scannerController.stop().catchError((_) {});
      }

      // Brief pause lets Android finish releasing the permission dialog / camera lock.
      await Future.delayed(const Duration(milliseconds: 220));
      if (!mounted) return;

      await _scannerController.start();
      if (!mounted) return;

      setState(() {
        _cameraReady = true;
        _cameraError = null;
        _isPermissionError = false;
      });
    } on MobileScannerException catch (e) {
      if (!mounted) return;
      final isPerm = e.errorCode == MobileScannerErrorCode.permissionDenied;
      setState(() {
        _cameraReady = false;
        _isPermissionError = isPerm;
        _cameraError = isPerm
            ? 'Allow camera access in Settings to scan QR codes.'
            : (e.errorDetails?.message?.trim().isNotEmpty == true
                ? e.errorDetails!.message!
                : 'Could not start camera (${e.errorCode.name}).');
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cameraReady = false;
        _isPermissionError = false;
        _cameraError = 'Could not start camera. Tap retry to try again.';
      });
    } finally {
      _isStarting = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scanLineController.dispose();
    _scannerController.dispose();
    super.dispose();
  }

  static const Set<String> _allowedQrHosts = {
    'seeder-07.vercel.app',
    'seeder-play.vercel.app',
    'localhost',
    '127.0.0.1',
  };

  _ParsedQrSession? _parseQrPayload(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    if (RegExp(r'^qr_[A-Za-z0-9_-]{12,80}$').hasMatch(trimmed)) {
      return _ParsedQrSession(
        sessionId: trimmed,
        origin: _defaultOrigin,
        hostLabel: 'seeder-07.vercel.app',
      );
    }

    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;

    final sessionId =
        uri.queryParameters['session'] ?? uri.queryParameters['sessionId'];
    if (sessionId == null || !RegExp(r'^qr_[A-Za-z0-9_-]{12,80}$').hasMatch(sessionId)) {
      return null;
    }

    final host = uri.host.toLowerCase();
    if (uri.hasScheme) {
      if (!_allowedQrHosts.contains(host)) return null;
      final isLocal = host == 'localhost' || host == '127.0.0.1';
      if (!isLocal && uri.scheme != 'https') return null;
    }

    final hasOrigin = uri.hasScheme && host.isNotEmpty;
    final origin =
        hasOrigin ? '${uri.scheme}://${uri.authority}' : _defaultOrigin;
    final hostLabel = hasOrigin ? uri.host : 'seeder-07.vercel.app';

    return _ParsedQrSession(
      sessionId: sessionId,
      origin: origin,
      hostLabel: hostLabel,
    );
  }

  Future<void> _handleDetect(BarcodeCapture capture) async {
    if (_isSheetOpen || _isApproving) return;
    final barcodes = capture.barcodes;
    if (barcodes.isEmpty) return;

    final raw = barcodes.first.rawValue;
    if (raw == null || raw.isEmpty) return;

    final parsed = _parseQrPayload(raw);
    if (parsed == null) {
      if (_statusHint != 'Not a Seeder login code') {
        setState(() => _statusHint = 'Not a Seeder login code');
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted && _statusHint == 'Not a Seeder login code') {
            setState(() => _statusHint = null);
          }
        });
      }
      return;
    }

    HapticFeedback.mediumImpact();
    _isSheetOpen = true;
    await _scannerController.stop().catchError((_) {});
    if (!mounted) return;

    final approved = await _showConfirmSheet(parsed);
    _isSheetOpen = false;

    if (!mounted) return;
    if (approved == true) {
      Navigator.of(context).pop(true);
    } else {
      _safeStartCamera();
    }
  }

  Future<bool?> _showConfirmSheet(_ParsedQrSession session) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (_) => _QrConfirmSheet(
        session: session,
        onApprove: (user) => _approveSession(session, user),
      ),
    );
  }

  Future<String?> _approveSession(
    _ParsedQrSession session,
    CloudUserProfile user,
  ) async {
    setState(() => _isApproving = true);
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken != null && idToken.isNotEmpty) {
        final apiUri = Uri.parse('${session.origin}/api/qr?action=approve');
        final apiRes = await http
            .post(
              apiUri,
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $idToken',
              },
              body: jsonEncode({'sessionId': session.sessionId}),
            )
            .timeout(const Duration(seconds: 10));

        if (apiRes.statusCode >= 200 && apiRes.statusCode < 300) {
          await DeviceSessionService().registerWebQrSession(
            user: user,
            qrSessionId: session.sessionId,
            hostLabel: session.hostLabel,
          );
          return null;
        }
        if (apiRes.statusCode >= 400 && apiRes.statusCode < 500) {
          final parsed = jsonDecode(apiRes.body);
          return (parsed is Map && parsed['error'] != null)
              ? parsed['error'].toString()
              : 'Could not approve session (${apiRes.statusCode})';
        }
      }

      // Legacy RTDB fallback only when /api/qr is unreachable in local dev
      final url = Uri.parse(
        '$_qrRtdbBase/${Uri.encodeComponent(session.sessionId)}.json',
      );
      final userId = (user.email != null && user.email!.isNotEmpty)
          ? 'google:${user.email}'
          : 'mobile:${user.displayName}';

      final response = await http
          .patch(
            url,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'status': 'approved',
              'userId': userId,
              'email': user.email ?? '',
              'name': user.displayName,
              'photoUrl': user.photoUrl ?? '',
              'approvedAt': DateTime.now().toUtc().toIso8601String(),
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode >= 200 && response.statusCode < 300) {
        await DeviceSessionService().registerWebQrSession(
          user: user,
          qrSessionId: session.sessionId,
          hostLabel: session.hostLabel,
        );
        return null;
      }
      return 'Could not approve session (${response.statusCode})';
    } catch (_) {
      return 'Connection failed. Check your internet.';
    } finally {
      if (mounted) setState(() => _isApproving = false);
    }
  }

  Future<void> _toggleTorch() async {
    if (!_cameraReady) return;
    HapticFeedback.selectionClick();
    try {
      await _scannerController.toggleTorch();
      if (mounted) setState(() => _torchOn = !_torchOn);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final shortest = size.shortestSide;
    final cutoutSize = (shortest * 0.72).clamp(235.0, 300.0);

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Live camera feed (rebuilt cleanly if controller is recreated)
          if (_cameraError == null)
            MobileScanner(
              key: ValueKey(_scannerController.hashCode),
              controller: _scannerController,
              onDetect: _handleDetect,
              errorBuilder: (context, error, _) {
                final isPerm =
                    error.errorCode == MobileScannerErrorCode.permissionDenied;
                return _ScannerErrorCard(
                  isPermission: isPerm,
                  message: isPerm
                      ? 'Allow camera access in Settings to scan QR codes.'
                      : (error.errorDetails?.message?.trim().isNotEmpty == true
                          ? error.errorDetails!.message!
                          : 'Could not start camera (${error.errorCode.name}).'),
                  onRetry: () => _safeStartCamera(recreateIfNeeded: true),
                );
              },
            ),

          if (_cameraError != null)
            _ScannerErrorCard(
              isPermission: _isPermissionError,
              message: _cameraError!,
              onRetry: () => _safeStartCamera(recreateIfNeeded: true),
            ),

          // Sleek dark vignette + crisp viewfinder cutout
          if (_cameraError == null)
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _scanLineController,
                builder: (context, _) => CustomPaint(
                  painter: _ScannerFramePainter(
                    cutoutSize: cutoutSize,
                    scanProgress: _scanLineController.value,
                    accentColor: AppTheme.accentLight,
                  ),
                  size: Size.infinite,
                ),
              ),
            ),

          // Clean floating overlay chrome
          SafeArea(
            child: Column(
              children: [
                // Minimal airy top bar (X + Flash only)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Row(
                    children: [
                      _CircleControlBtn(
                        icon: Icons.close_rounded,
                        onTap: () => Navigator.of(context).pop(false),
                      ),
                      const Spacer(),
                      if (_cameraError == null)
                        _CircleControlBtn(
                          icon: _torchOn
                              ? Icons.flash_on_rounded
                              : Icons.flash_off_rounded,
                          active: _torchOn,
                          onTap: _toggleTorch,
                        ),
                    ],
                  ),
                ),

                if (_cameraError == null) ...[
                  const SizedBox(height: 28),
                  const Text(
                    'Scan QR Code',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.7,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Open Seeder Web on desktop to log in',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const Spacer(),
                  // Bottom minimal status capsule
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 38),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: Container(
                        key: ValueKey(_statusHint ?? 'scanning'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF141316).withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _statusHint != null
                                ? const Color(0xFFF87171).withValues(alpha: 0.45)
                                : Colors.white.withValues(alpha: 0.09),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_statusHint != null)
                              const Icon(
                                Icons.error_outline_rounded,
                                size: 15,
                                color: Color(0xFFF87171),
                              )
                            else
                              const _PulsingDot(color: AppTheme.accentLight),
                            const SizedBox(width: 9),
                            Flexible(
                              child: Text(
                                _statusHint ?? 'Align code inside frame',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.1,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PulsingDot extends StatefulWidget {
  final Color color;
  const _PulsingDot({required this.color});

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 1.0).animate(_controller),
      child: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _ParsedQrSession {
  final String sessionId;
  final String origin;
  final String hostLabel;

  const _ParsedQrSession({
    required this.sessionId,
    required this.origin,
    required this.hostLabel,
  });
}

class _CircleControlBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  const _CircleControlBtn({
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? Colors.white : Colors.black.withValues(alpha: 0.42),
      shape: CircleBorder(
        side: BorderSide(
          color: active ? Colors.white : Colors.white.withValues(alpha: 0.14),
        ),
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 42,
          height: 42,
          child: Icon(
            icon,
            color: active ? const Color(0xFF0A0A0C) : Colors.white,
            size: 20,
          ),
        ),
      ),
    );
  }
}

class _ScannerFramePainter extends CustomPainter {
  final double cutoutSize;
  final double scanProgress;
  final Color accentColor;

  _ScannerFramePainter({
    required this.cutoutSize,
    required this.scanProgress,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2 + 12);
    final rect = Rect.fromCenter(
      center: center,
      width: cutoutSize,
      height: cutoutSize,
    );
    const r = 32.0;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(r));

    // Lighter modern dimmed overlay so the camera feels alive
    final scrim = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(rrect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      scrim,
      Paint()..color = const Color(0xFF07070C).withValues(alpha: 0.54),
    );

    // Subtle frosted outer hairline
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // Smooth scan beam with soft trailing glow clipped inside frame
    canvas.save();
    canvas.clipRRect(rrect);
    final eased = Curves.easeInOutCubic.transform(scanProgress);
    final y = rect.top + 28 + (rect.height - 56) * eased;
    final glowRect = Rect.fromLTWH(rect.left, y - 28, rect.width, 56);
    canvas.drawRect(
      glowRect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            accentColor.withValues(alpha: 0.18),
            Colors.transparent,
          ],
        ).createShader(glowRect),
    );
    final beamPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Colors.transparent,
          accentColor.withValues(alpha: 0.95),
          Colors.white,
          accentColor.withValues(alpha: 0.95),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(rect.left + 16, y - 1, rect.width - 32, 2))
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(rect.left + 22, y),
      Offset(rect.right - 22, y),
      beamPaint,
    );
    canvas.restore();

    // Crisp rounded corner arcs
    const arm = 22.0;
    final cornerPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.6
      ..strokeCap = StrokeCap.round;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(rect.left, rect.top + r + arm)
        ..lineTo(rect.left, rect.top + r)
        ..arcToPoint(Offset(rect.left + r, rect.top),
            radius: const Radius.circular(r))
        ..lineTo(rect.left + r + arm, rect.top),
      cornerPaint,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(rect.right - r - arm, rect.top)
        ..lineTo(rect.right - r, rect.top)
        ..arcToPoint(Offset(rect.right, rect.top + r),
            radius: const Radius.circular(r))
        ..lineTo(rect.right, rect.top + r + arm),
      cornerPaint,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(rect.right, rect.bottom - r - arm)
        ..lineTo(rect.right, rect.bottom - r)
        ..arcToPoint(Offset(rect.right - r, rect.bottom),
            radius: const Radius.circular(r))
        ..lineTo(rect.right - r - arm, rect.bottom),
      cornerPaint,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(rect.left + r + arm, rect.bottom)
        ..lineTo(rect.left + r, rect.bottom)
        ..arcToPoint(Offset(rect.left, rect.bottom - r),
            radius: const Radius.circular(r))
        ..lineTo(rect.left, rect.bottom - r - arm),
      cornerPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ScannerFramePainter oldDelegate) {
    return oldDelegate.scanProgress != scanProgress ||
        oldDelegate.cutoutSize != cutoutSize;
  }
}

class _QrConfirmSheet extends StatefulWidget {
  final _ParsedQrSession session;
  final Future<String?> Function(CloudUserProfile user) onApprove;

  const _QrConfirmSheet({
    required this.session,
    required this.onApprove,
  });

  @override
  State<_QrConfirmSheet> createState() => _QrConfirmSheetState();
}

class _QrConfirmSheetState extends State<_QrConfirmSheet> {
  bool _loading = false;
  bool _approved = false;
  String? _error;

  Future<void> _confirm(CloudUserProfile user) async {
    setState(() {
      _loading = true;
      _error = null;
    });

    final err = await widget.onApprove(user);
    if (!mounted) return;

    if (err == null) {
      HapticFeedback.heavyImpact();
      setState(() {
        _loading = false;
        _approved = true;
      });
      await Future.delayed(const Duration(milliseconds: 900));
      if (mounted) Navigator.of(context).pop(true);
    } else {
      setState(() {
        _loading = false;
        _error = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
        decoration: BoxDecoration(
          color: const Color(0xFF141316),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: ValueListenableBuilder<CloudUserProfile?>(
          valueListenable: CloudSyncService().userNotifier,
          builder: (context, user, _) {
            if (_approved) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 16),
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFBBF24).withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      color: Color(0xFFFBBF24),
                      size: 32,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Web session linked',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    widget.session.hostLabel,
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              );
            }

            return Column(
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
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppTheme.accent.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppTheme.accentLight.withValues(alpha: 0.28),
                    ),
                  ),
                  child: const Icon(
                    Icons.laptop_mac_rounded,
                    color: AppTheme.accentLight,
                    size: 25,
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Approve Web Login',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.session.hostLabel,
                  style: const TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 18),
                if (user != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.045),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.06),
                      ),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 19,
                          backgroundColor: AppTheme.surfaceLight,
                          backgroundImage:
                              (user.photoUrl != null && user.photoUrl!.isNotEmpty)
                                  ? NetworkImage(user.photoUrl!)
                                  : null,
                          child: (user.photoUrl == null || user.photoUrl!.isEmpty)
                              ? Text(
                                  user.displayName.isNotEmpty
                                      ? user.displayName[0].toUpperCase()
                                      : 'S',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                  ),
                                )
                              : null,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              if (user.email != null && user.email!.isNotEmpty)
                                Text(
                                  user.email!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppTheme.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.verified_rounded,
                          color: Color(0xFFFBBF24),
                          size: 18,
                        ),
                      ],
                    ),
                  )
                else
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.045),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Text(
                      'Sign in on this phone first to link your account with Seeder Web.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFF87171),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _loading
                        ? null
                        : user != null
                            ? () => _confirm(user)
                            : () {
                                Navigator.of(context).push(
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
                              },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF0A0A0C),
                      disabledBackgroundColor: Colors.white.withValues(alpha: 0.5),
                      elevation: 0,
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    child: _loading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: Color(0xFF0A0A0C),
                            ),
                          )
                        : Text(user != null ? 'Approve Login' : 'Sign In First'),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: _loading
                      ? null
                      : () => Navigator.of(context).pop(false),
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
            );
          },
        ),
      ),
    );
  }
}

class _ScannerErrorCard extends StatelessWidget {
  final bool isPermission;
  final String message;
  final VoidCallback onRetry;

  const _ScannerErrorCard({
    required this.isPermission,
    required this.message,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppTheme.background,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(28),
      child: Container(
        padding: const EdgeInsets.all(26),
        decoration: BoxDecoration(
          color: const Color(0xFF141316),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppTheme.accent.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isPermission
                    ? Icons.camera_alt_outlined
                    : Icons.videocam_off_outlined,
                color: AppTheme.accentLight,
                size: 28,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isPermission ? 'Camera Access Needed' : 'Camera Unavailable',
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
              height: 46,
              child: ElevatedButton(
                onPressed: onRetry,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF0A0A0C),
                  elevation: 0,
                  shape: const StadiumBorder(),
                ),
                child: const Text(
                  'Retry Camera',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
