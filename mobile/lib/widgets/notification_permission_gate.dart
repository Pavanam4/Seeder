import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// Wraps the app and ensures Android 13+ notification permission is granted.
/// If denied, displays a sleek "Allow to Continue" prompt that re-triggers
/// the native permission popup (or opens App Notification Settings if permanently denied).
class NotificationPermissionGate extends StatefulWidget {
  final Widget child;
  const NotificationPermissionGate({super.key, required this.child});

  @override
  State<NotificationPermissionGate> createState() =>
      _NotificationPermissionGateState();
}

class _NotificationPermissionGateState extends State<NotificationPermissionGate>
    with WidgetsBindingObserver {
  static const MethodChannel _channel =
      MethodChannel('com.seeder.seeder_player/updater');

  bool _checked = false;
  bool _granted = true;
  bool _requesting = false;
  int _attempts = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermission();
    }
  }

  Future<void> _checkPermission() async {
    if (!Platform.isAndroid) {
      if (mounted) {
        setState(() {
          _checked = true;
          _granted = true;
        });
      }
      return;
    }

    try {
      final ok = await _channel.invokeMethod<bool>('hasNotificationPermission');
      if (!mounted) return;
      setState(() {
        _checked = true;
        _granted = ok ?? true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checked = true;
        _granted = true;
      });
    }
  }

  Future<void> _requestAgain() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    HapticFeedback.mediumImpact();

    try {
      _attempts++;
      if (_attempts >= 2) {
        await _channel.invokeMethod('openNotificationSettings');
      } else {
        await _channel.invokeMethod('requestNotificationPermission');
      }
    } catch (_) {}

    await Future.delayed(const Duration(milliseconds: 350));
    await _checkPermission();
    if (mounted) setState(() => _requesting = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_checked || _granted) return widget.child;

    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: Material(
            color: AppTheme.background.withValues(alpha: 0.96),
            child: SafeArea(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(26),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                    decoration: BoxDecoration(
                      color: const Color(0xFF14131E),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: AppTheme.accent.withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color:
                                  AppTheme.accentLight.withValues(alpha: 0.28),
                            ),
                          ),
                          child: const Icon(
                            Icons.notifications_active_outlined,
                            color: AppTheme.accentLight,
                            size: 28,
                          ),
                        ),
                        const SizedBox(height: 18),
                        const Text(
                          'Enable Notifications',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Allow notifications for playback controls, update alerts, and security codes to continue.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppTheme.textSecondary,
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 22),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            onPressed: _requesting ? null : _requestAgain,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFF0A0A10),
                              elevation: 0,
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                              ),
                            ),
                            child: _requesting
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Color(0xFF0A0A10),
                                    ),
                                  )
                                : const Text('Allow to Continue'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
