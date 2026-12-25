import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';

/// Ensures Android push notifications and unrestricted background delivery
/// permissions are requested cleanly on app open, explaining why each is used.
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
  static const String _bgPromptSkippedKey = 'seeder_bg_battery_prompt_skipped_v1';

  bool _checked = false;
  bool _notifGranted = true;
  bool _batteryExempt = true;
  bool _bgPromptSkipped = false;
  bool _requesting = false;
  int _notifAttempts = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPermissions();
    }
  }

  Future<void> _checkPermissions() async {
    if (!Platform.isAndroid) {
      if (mounted) {
        setState(() {
          _checked = true;
          _notifGranted = true;
          _batteryExempt = true;
        });
      }
      return;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final skippedBg = prefs.getBool(_bgPromptSkippedKey) ?? false;
      final notifOk =
          await _channel.invokeMethod<bool>('hasNotificationPermission');
      final batteryOk =
          await _channel.invokeMethod<bool>('isBatteryOptimizationIgnored');

      if ((batteryOk ?? false) && !_batteryExempt) {
        _channel.invokeMethod('rescheduleBackgroundServices').catchError((_) {});
      }

      if (!mounted) return;
      setState(() {
        _checked = true;
        _notifGranted = notifOk ?? true;
        _batteryExempt = batteryOk ?? true;
        _bgPromptSkipped = skippedBg;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _checked = true;
        _notifGranted = true;
        _batteryExempt = true;
      });
    }
  }

  Future<void> _requestNeededPermission() async {
    if (_requesting) return;
    setState(() => _requesting = true);
    HapticFeedback.mediumImpact();

    try {
      if (!_notifGranted) {
        _notifAttempts++;
        if (_notifAttempts >= 2) {
          await _channel.invokeMethod('openNotificationSettings');
        } else {
          await _channel.invokeMethod('requestNotificationPermission');
        }
      } else if (!_batteryExempt) {
        await _channel.invokeMethod('requestIgnoreBatteryOptimizations');
      }
    } catch (_) {}

    await Future.delayed(const Duration(milliseconds: 350));
    await _checkPermissions();
    if (mounted) setState(() => _requesting = false);
  }

  Future<void> _skipBackgroundPrompt() async {
    HapticFeedback.selectionClick();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_bgPromptSkippedKey, true);
    } catch (_) {}
    if (mounted) {
      setState(() => _bgPromptSkipped = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final needsNotif = !_notifGranted;
    final needsBattery = _notifGranted && !_batteryExempt && !_bgPromptSkipped;
    if (!_checked || (!needsNotif && !needsBattery)) return widget.child;

    final isNotifStep = needsNotif;
    final title = isNotifStep
        ? 'Allow Push Notifications'
        : 'Allow Background Push Delivery';
    final subtitle = isNotifStep
        ? 'Seeder needs notification access so security codes and playback controls appear cleanly on your phone.'
        : 'Let Seeder run unrestricted in the background so Google sign-in codes arrive instantly even when the app is closed.';
    final buttonText =
        isNotifStep ? 'Allow Notifications' : 'Allow Background Activity';

    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: Material(
            color: AppTheme.background.withValues(alpha: 0.96),
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
                    decoration: BoxDecoration(
                      color: const Color(0xFF141316),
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
                          child: Icon(
                            isNotifStep
                                ? Icons.notifications_active_outlined
                                : Icons.shield_outlined,
                            color: AppTheme.accentLight,
                            size: 28,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          subtitle,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppTheme.textSecondary,
                            fontSize: 13.5,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.04),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.07),
                            ),
                          ),
                          child: const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'WHY WE USE THIS',
                                style: TextStyle(
                                  color: AppTheme.accentLight,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              SizedBox(height: 10),
                              _ReasonRow(
                                icon: Icons.verified_user_outlined,
                                text:
                                    'Google Security Codes: Delivers 6-digit login codes & Approve/Deny alerts even when Seeder is closed.',
                              ),
                              SizedBox(height: 8),
                              _ReasonRow(
                                icon: Icons.notifications_none_rounded,
                                text:
                                    'Updates & Normal Alerts: Sends new app update alerts, recommendations, and playback controls reliably.',
                              ),
                              SizedBox(height: 8),
                              _ReasonRow(
                                icon: Icons.battery_charging_full_outlined,
                                text:
                                    'No Battery Blocking: Prevents Android battery saver from freezing background notification delivery.',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            onPressed:
                                _requesting ? null : _requestNeededPermission,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: const Color(0xFF0A0A0C),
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
                                      color: Color(0xFF0A0A0C),
                                    ),
                                  )
                                : Text(buttonText),
                          ),
                        ),
                        if (!isNotifStep) ...[
                          const SizedBox(height: 6),
                          TextButton(
                            onPressed:
                                _requesting ? null : _skipBackgroundPrompt,
                            child: const Text(
                              'Skip for now',
                              style: TextStyle(
                                color: AppTheme.textMuted,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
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

class _ReasonRow extends StatelessWidget {
  final IconData icon;
  final String text;
  const _ReasonRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1.5),
          child: Icon(icon, size: 15, color: AppTheme.accentLight),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 12.2,
              height: 1.38,
            ),
          ),
        ),
      ],
    );
  }
}
