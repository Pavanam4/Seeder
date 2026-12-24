import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/cloud_sync_service.dart';
import '../services/logout_lock_service.dart';
import '../theme/app_theme.dart';

/// Full-screen setup page shown on first login (before language selection)
/// so the user sets a logout protection key (4+ digits, name, or word).
class LogoutKeySetupScreen extends StatefulWidget {
  final String userId;
  final VoidCallback onSaved;

  const LogoutKeySetupScreen({
    super.key,
    required this.userId,
    required this.onSaved,
  });

  @override
  State<LogoutKeySetupScreen> createState() => _LogoutKeySetupScreenState();
}

class _LogoutKeySetupScreenState extends State<LogoutKeySetupScreen> {
  final TextEditingController _controller = TextEditingController();
  bool _obscure = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final value = _controller.text.trim();
    if (value.length < 4) {
      setState(() => _error = 'Enter at least 4 characters (PIN, name, or word).');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    HapticFeedback.mediumImpact();
    await LogoutLockService().setLogoutKey(widget.userId, value);
    if (!mounted) return;
    setState(() => _saving = false);
    widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          Positioned(
            top: -130,
            left: -80,
            right: -80,
            height: 320,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -0.3),
                    radius: 0.95,
                    colors: [
                      AppTheme.accent.withValues(alpha: 0.24),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(26, 24, 26, 28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: BoxDecoration(
                            color: AppTheme.accent.withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppTheme.accentLight.withValues(alpha: 0.3),
                            ),
                          ),
                          child: const Icon(
                            Icons.lock_outline_rounded,
                            color: AppTheme.accentLight,
                            size: 30,
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      const Text(
                        'Protect Your Account',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Set a logout key (4 digits, a name, or a word). Anyone trying to sign out on this phone must enter it first.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 28),
                      TextField(
                        controller: _controller,
                        obscureText: _obscure,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => _save(),
                        onChanged: (_) {
                          if (_error != null) setState(() => _error = null);
                        },
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.2,
                        ),
                        decoration: InputDecoration(
                          hintText: 'e.g. 2026 or your secret word',
                          hintStyle: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 14,
                            letterSpacing: 0,
                          ),
                          filled: true,
                          fillColor: const Color(0xFF141316),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 17,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide(
                              color: AppTheme.accentLight.withValues(alpha: 0.6),
                              width: 1.2,
                            ),
                          ),
                          suffixIcon: IconButton(
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                            icon: Icon(
                              _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              color: Colors.white54,
                              size: 20,
                            ),
                          ),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 10),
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
                      const SizedBox(height: 22),
                      SizedBox(
                        height: 52,
                        child: ElevatedButton(
                          onPressed: _saving ? null : _save,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF0A0A0C),
                            elevation: 0,
                            shape: const StadiumBorder(),
                            textStyle: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                          child: _saving
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: Color(0xFF0A0A0C),
                                  ),
                                )
                              : const Text('Save & Continue'),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Prevents unauthorized sign-out & web 2FA bypass',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppTheme.textMuted,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Sleek bottom sheet prompt required before signing out on mobile.
Future<bool> showLogoutKeyPrompt(BuildContext context, String userId) async {
  final hasKey = await LogoutLockService().hasLogoutKey(userId);
  if (!hasKey) return true;
  if (!context.mounted) return false;

  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.65),
    builder: (ctx) => _LogoutKeyPromptSheet(userId: userId),
  );
  return result == true;
}

/// Password/security-key gate before entering the protected User Security vault.
/// Accepts the user's login-time security key OR (for Email accounts) account password.
Future<bool> showSecurityVaultPrompt(BuildContext context) async {
  final user = CloudSyncService().userNotifier.value;
  if (user == null) {
    // Guest user with no login account can inspect or export local data directly
    return true;
  }
  final hasKey = await LogoutLockService().hasLogoutKey(user.id);
  if (!hasKey && user.provider != 'email') return true;
  if (!context.mounted) return false;

  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.72),
    builder: (ctx) => _LogoutKeyPromptSheet(
      userId: user.id,
      userEmail: user.email,
      userProvider: user.provider,
      title: 'Unlock User Security',
      subtitle: user.provider == 'email'
          ? 'Enter your login security key or account password.'
          : 'Enter the security key you set at login time.',
      confirmLabel: 'Unlock Vault',
    ),
  );
  return result == true;
}

class _LogoutKeyPromptSheet extends StatefulWidget {
  final String userId;
  final String? userEmail;
  final String? userProvider;
  final String title;
  final String subtitle;
  final String confirmLabel;

  const _LogoutKeyPromptSheet({
    required this.userId,
    this.userEmail,
    this.userProvider,
    this.title = 'Enter Logout Key',
    this.subtitle = 'Confirm your protection key to sign out.',
    this.confirmLabel = 'Confirm Sign Out',
  });

  @override
  State<_LogoutKeyPromptSheet> createState() => _LogoutKeyPromptSheetState();
}

class _LogoutKeyPromptSheetState extends State<_LogoutKeyPromptSheet> {
  final TextEditingController _controller = TextEditingController();
  bool _obscure = true;
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final input = _controller.text;
    if (input.trim().isEmpty || _checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });

    bool ok = false;
    final hasKey = await LogoutLockService().hasLogoutKey(widget.userId);
    if (hasKey) {
      ok = await LogoutLockService().verifyLogoutKey(widget.userId, input);
    }
    if (!ok &&
        widget.userProvider == 'email' &&
        widget.userEmail != null &&
        widget.userEmail!.isNotEmpty) {
      ok = await CloudSyncService().verifyEmailPassword(widget.userEmail!, input);
    }

    if (!mounted) return;
    setState(() => _checking = false);
    if (ok) {
      HapticFeedback.mediumImpact();
      Navigator.of(context).pop(true);
    } else {
      HapticFeedback.heavyImpact();
      setState(() => _error = 'Incorrect password or security key. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(14, 0, 14, 14 + bottomInset),
        child: Container(
          padding: const EdgeInsets.fromLTRB(22, 16, 22, 20),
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
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.lock_rounded,
                  color: Color(0xFFF87171),
                  size: 24,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                widget.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _controller,
                autofocus: true,
                obscureText: _obscure,
                onSubmitted: (_) => _verify(),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                style: const TextStyle(color: Colors.white, fontSize: 15),
                decoration: InputDecoration(
                  hintText: 'Security key or password',
                  hintStyle: const TextStyle(color: AppTheme.textMuted),
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: 0.05),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _obscure = !_obscure),
                    icon: Icon(
                      _obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      color: Colors.white54,
                      size: 19,
                    ),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(
                    color: Color(0xFFF87171),
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _checking ? null : _verify,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: widget.confirmLabel == 'Confirm Sign Out'
                        ? const Color(0xFFEF4444)
                        : AppTheme.accent,
                    foregroundColor: widget.confirmLabel == 'Confirm Sign Out'
                        ? Colors.white
                        : Colors.black,
                    elevation: 0,
                    shape: const StadiumBorder(),
                  ),
                  child: _checking
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          widget.confirmLabel,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text(
                  'Cancel',
                  style: TextStyle(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w600,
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
