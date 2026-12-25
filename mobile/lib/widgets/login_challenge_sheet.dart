import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/login_challenge_service.dart';
import '../theme/app_theme.dart';

Future<void> showLoginChallengeSheet(
  BuildContext context,
  LoginChallenge challenge,
) async {
  HapticFeedback.heavyImpact();
  await showModalBottomSheet<void>(
    context: context,
    isDismissible: false,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.68),
    builder: (ctx) => _LoginChallengeSheetBody(challenge: challenge),
  );
}

class _LoginChallengeSheetBody extends StatefulWidget {
  final LoginChallenge challenge;
  const _LoginChallengeSheetBody({required this.challenge});

  @override
  State<_LoginChallengeSheetBody> createState() =>
      _LoginChallengeSheetBodyState();
}

class _LoginChallengeSheetBodyState extends State<_LoginChallengeSheetBody> {
  bool _submitting = false;
  Timer? _statusTimer;

  @override
  void initState() {
    super.initState();
    _statusTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_submitting || !mounted) return;
      final stillPending = await LoginChallengeService()
          .isChallengeStillPending(widget.challenge.docId);
      if (!stillPending && mounted && !_submitting) {
        await LoginChallengeService().dismissNativePushNotification(
          widget.challenge.docId,
          markHandledFlag: true,
        );
        if (mounted) Navigator.of(context).pop();
      }
    });
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }

  Future<void> _respond(bool approve) async {
    setState(() => _submitting = true);
    HapticFeedback.mediumImpact();
    await LoginChallengeService().respondToChallenge(
      widget.challenge.docId,
      approve: approve,
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 14),
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
        decoration: BoxDecoration(
          color: const Color(0xFF141316),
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
                Icons.shield_outlined,
                color: AppTheme.accentLight,
                size: 26,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Security Code',
              style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${widget.challenge.deviceName} is trying to sign in',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.045),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: AppTheme.accentLight.withValues(alpha: 0.22),
                ),
              ),
              child: Text(
                widget.challenge.formattedCode,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 4,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Enter this code on the web, or tap Approve below',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTheme.textMuted,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                onPressed: _submitting ? null : () => _respond(true),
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
                child: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF0A0A0C),
                        ),
                      )
                    : const Text('Approve Sign-In'),
              ),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: _submitting ? null : () => _respond(false),
              child: const Text(
                'Deny',
                style: TextStyle(
                  color: Color(0xFFF87171),
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
