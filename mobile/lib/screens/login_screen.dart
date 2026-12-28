import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/cloud_sync_service.dart';
import '../services/seasonal_theme_service.dart';
import '../widgets/christmas_theme_widgets.dart';

class LoginScreen extends StatefulWidget {
  final VoidCallback? onSuccess;
  final bool showGuestSkip;

  const LoginScreen({
    super.key,
    this.onSuccess,
    this.showGuestSkip = true,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  final CloudSyncService _cloudSync = CloudSyncService();
  final GlobalKey _actionsAnchorKey = GlobalKey();
  late final AnimationController _floatController;

  bool _isGoogleLoading = false;
  String? _errorText;

  static const List<String> _collageCovers = [
    'https://c.saavncdn.com/320/Tu-Mil-Jaaye-From-KING-Hindi-2026-20261031131042-500x500.jpg',
    'https://c.saavncdn.com/450/Gehra-Hua-From-Dhurandhar-Hindi-2025-20251205154217-500x500.jpg',
    'https://c.saavncdn.com/475/KALYANI-Remix-Malayalam-2026-20260622131127-500x500.jpg',
    'https://c.saavncdn.com/316/Mangal-Rang-From-Ramayana-Hindi-2026-20261024141033-500x500.jpg',
    'https://c.saavncdn.com/050/Hit-Songs-Malayalam-Malayalam-2026-20260724210707-500x500.jpg',
    'https://c.saavncdn.com/179/World-Music-Day-Best-Of-Bollywood-Hits-Hindi-2026-20260622111029-500x500.jpg',
    'https://c.saavncdn.com/020/Best-of-2026-India-Malayalam-2026-20261210073909-500x500.jpg',
    'https://c.saavncdn.com/840/Best-Of-Arijit-Singh-Collection-Of-Romantic-Songs-Hindi-2025-20251203161112-500x500.jpg',
    'https://c.saavncdn.com/534/KALYANI-Malayalam-2025-20251109053143-500x500.jpg',
    'https://c.saavncdn.com/350/Kollipraakk-From-Mayan-Chapter-1-Malayalam-2026-20261113150821-500x500.jpg',
  ];

  static const List<List<Color>> _fallbackGradients = [
    [Color(0xFFD97706), Color(0xFF1F1D22)],
    [Color(0xFFDB2777), Color(0xFF31102F)],
    [Color(0xFF0EA5E9), Color(0xFF0C2240)],
    [Color(0xFF10B981), Color(0xFF062C22)],
    [Color(0xFFF59E0B), Color(0xFF3B1F06)],
  ];

  @override
  void initState() {
    super.initState();
    _floatController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 22),
    )..repeat();
  }

  @override
  void dispose() {
    _floatController.dispose();
    super.dispose();
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _isGoogleLoading = true;
      _errorText = null;
    });

    final res = await _cloudSync.signInWithGoogle();
    if (!mounted) return;
    setState(() => _isGoogleLoading = false);

    if (res.success) {
      widget.onSuccess?.call();
    } else {
      setState(() => _errorText = res.error);
    }
  }

  void _openEmailSheet() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (pageCtx) => _EmailAuthPage(
          onSuccess: () {
            if (pageCtx.mounted) Navigator.pop(pageCtx);
            widget.onSuccess?.call();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    const bg = Color(0xFF09090B);
    const bone = Color(0xFFF4F1EA);

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        children: [
          // Animated tilted 3-column scrolling song & playlist artwork collage
          Positioned.fill(
            child: ClipRect(
              child: AnimatedBuilder(
                animation: _floatController,
                builder: (_, __) {
                  final progress = _floatController.value;
                  final tileSize = (size.width * 0.34).clamp(112.0, 152.0);
                  const gap = 14.0;
                  final stride = tileSize + gap;
                  final cycle = stride * 4;

                  Widget buildColumn(int colIdx, double direction) {
                    final rawOffset = (progress * cycle * direction) % cycle;
                    final yOffset = direction > 0 ? rawOffset - cycle : -rawOffset;
                    return Transform.translate(
                      offset: Offset(0, yOffset - stride),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(9, (i) {
                          final idx = (i + colIdx * 3) % _collageCovers.length;
                          final grad = _fallbackGradients[(idx + colIdx) % _fallbackGradients.length];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: gap),
                            child: Container(
                              width: tileSize,
                              height: tileSize,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.12),
                                  width: 1,
                                ),
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: grad,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: CachedNetworkImage(
                                imageUrl: _collageCovers[idx],
                                fit: BoxFit.cover,
                                fadeInDuration: const Duration(milliseconds: 350),
                                placeholder: (_, __) => Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: grad,
                                    ),
                                  ),
                                ),
                                errorWidget: (_, __, ___) => Center(
                                  child: Icon(
                                    Icons.music_note_rounded,
                                    color: Colors.white.withValues(alpha: 0.55),
                                    size: 32,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }),
                      ),
                    );
                  }

                  return Stack(
                    children: [
                      Positioned(
                        top: -size.height * 0.12,
                        left: -tileSize * 0.25,
                        right: -tileSize * 0.25,
                        child: Transform.rotate(
                          angle: -0.14,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              buildColumn(0, 1.0),
                              const SizedBox(width: gap),
                              buildColumn(1, -1.0),
                              const SizedBox(width: gap),
                              buildColumn(2, 1.0),
                            ],
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.26, 0.54, 0.78, 1.0],
                              colors: [
                                bg.withValues(alpha: 0.54),
                                bg.withValues(alpha: 0.28),
                                bg.withValues(alpha: 0.84),
                                bg.withValues(alpha: 0.97),
                                bg,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),

          // Seasonal Christmas Garland & Snowfall when enabled in Admin
          ValueListenableBuilder<bool>(
            valueListenable: SeasonalThemeService().christmasActiveNotifier,
            builder: (_, xmasActive, __) {
              if (!xmasActive) return const SizedBox.shrink();
              return IgnorePointer(
                child: Stack(
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: Image.asset(
                        'assets/christmas/login_garland.png',
                        width: size.width,
                        fit: BoxFit.fitWidth,
                        alignment: Alignment.topCenter,
                      ),
                    ),
                    Positioned.fill(
                      child: ChristmasSnowfallOverlay(
                        key: const ValueKey('xmas_snow_login'),
                        islandKey: _actionsAnchorKey,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Clean top masthead
                      Row(
                        children: [
                          Image.asset(
                            'assets/branding/seeder_mark.png',
                            width: 28,
                            height: 28,
                            fit: BoxFit.contain,
                          ),
                          const SizedBox(width: 10),
                          const Text(
                            'SEEDER',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 2.0,
                              color: bone,
                            ),
                          ),
                        ],
                      ),

                      const Spacer(),

                      // Restraint-led editorial headline
                      const Text(
                        'Listen cleanly.',
                        style: TextStyle(
                          fontSize: 38,
                          height: 1.05,
                          fontWeight: FontWeight.w800,
                          color: bone,
                          letterSpacing: -1.3,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Your songs, offline playlists, and podcasts synced across devices.',
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.45,
                          color: bone.withValues(alpha: 0.56),
                          fontWeight: FontWeight.w400,
                        ),
                      ),

                      const SizedBox(height: 36),

                      // Direct action buttons (no outer wrapper box)
                      Column(
                        key: _actionsAnchorKey,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: 54,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: bg,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                elevation: 0,
                              ),
                              onPressed: _isGoogleLoading ? null : _handleGoogleSignIn,
                              child: _isGoogleLoading
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: bg,
                                      ),
                                    )
                                  : const Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        _GoogleLogo(size: 19),
                                        SizedBox(width: 11),
                                        Text(
                                          'Continue with Google',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: bg,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 54,
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                backgroundColor: const Color(0xFF131317),
                                foregroundColor: bone,
                                side: const BorderSide(color: Color(0xFF27272D)),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: _openEmailSheet,
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.mail_outline_rounded, size: 19, color: bone),
                                  SizedBox(width: 10),
                                  Text(
                                    'Continue with Email',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: bone,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),

                      if (_errorText != null) ...[
                        const SizedBox(height: 14),
                        Text(
                          _errorText!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFF87171), fontSize: 12.5),
                        ),
                      ],

                      const SizedBox(height: 14),

                      if (widget.showGuestSkip)
                        Center(
                          child: TextButton(
                            onPressed: () async {
                              await _cloudSync.continueAsGuest();
                              widget.onSuccess?.call();
                            },
                            child: Text(
                              'Skip for now',
                              style: TextStyle(
                                color: bone.withValues(alpha: 0.48),
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        )
                      else
                        Center(
                          child: TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            child: Text(
                              'Cancel',
                              style: TextStyle(
                                color: bone.withValues(alpha: 0.48),
                                fontSize: 13,
                              ),
                            ),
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

class _EmailAuthPage extends StatefulWidget {
  final VoidCallback onSuccess;
  const _EmailAuthPage({required this.onSuccess});

  @override
  State<_EmailAuthPage> createState() => _EmailAuthPageState();
}

enum _EmailFlowStep {
  credentials,
  verifyEmailSent,
  forgotPassword,
  resetEmailSent,
}

class _EmailAuthPageState extends State<_EmailAuthPage> {
  final CloudSyncService _cloudSync = CloudSyncService();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _resetEmailController = TextEditingController();

  final FocusNode _nameFocus = FocusNode();
  final FocusNode _emailFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();
  final FocusNode _resetEmailFocus = FocusNode();

  _EmailFlowStep _step = _EmailFlowStep.credentials;
  bool _isSignUp = false;
  bool _obscurePassword = true;
  bool _isSubmitting = false;
  bool _checkingVerified = false;
  bool _sendingReset = false;
  bool _resendingEmail = false;
  int _resendCooldown = 0;
  Timer? _resendTimer;
  String? _errorText;
  String? _infoText;

  @override
  void initState() {
    super.initState();
    _emailController.addListener(_refreshUi);
    _passwordController.addListener(_refreshUi);
    _resetEmailController.addListener(_refreshUi);
    _emailFocus.addListener(_refreshUi);
    _passwordFocus.addListener(_refreshUi);
    _nameFocus.addListener(_refreshUi);
    _resetEmailFocus.addListener(_refreshUi);
  }

  void _refreshUi() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _nameFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _resetEmailFocus.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    _resetEmailController.dispose();
    super.dispose();
  }

  void _startResendCooldown() {
    _resendTimer?.cancel();
    setState(() => _resendCooldown = 30);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendCooldown <= 1) {
        timer.cancel();
        setState(() => _resendCooldown = 0);
      } else {
        setState(() => _resendCooldown--);
      }
    });
  }

  Future<void> _sendVerificationEmail({bool isResend = false}) async {
    if (isResend) setState(() => _resendingEmail = true);
    final ok = await _cloudSync.sendPendingEmailVerification();
    if (!mounted) return;
    setState(() => _resendingEmail = false);
    if (ok) {
      _startResendCooldown();
      setState(() {
        _errorText = null;
        _infoText = isResend
            ? 'Sent a fresh verification link to ${_emailController.text.trim()}.'
            : null;
      });
    } else {
      setState(() => _errorText = 'Could not send verification email yet. Please retry in a moment.');
    }
  }

  Future<void> _checkEmailVerified() async {
    setState(() {
      _checkingVerified = true;
      _errorText = null;
      _infoText = null;
    });
    final verified = await _cloudSync.confirmPendingEmailVerification();
    if (!mounted) return;
    if (verified) {
      HapticFeedback.mediumImpact();
      setState(() => _checkingVerified = false);
      widget.onSuccess();
    } else {
      setState(() {
        _checkingVerified = false;
        _errorText = 'Not confirmed yet. Open the link in your inbox and return here.';
      });
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _isSubmitting = true;
      _errorText = null;
      _infoText = null;
    });

    final res = await _cloudSync.signInWithEmailPassword(
      _emailController.text,
      _passwordController.text,
      isSignUp: _isSignUp,
      displayName: _nameController.text,
    );

    if (!mounted) return;
    setState(() => _isSubmitting = false);

    if (res.success) {
      HapticFeedback.mediumImpact();
      if (res.requiresVerification) {
        setState(() {
          _step = _EmailFlowStep.verifyEmailSent;
          _errorText = null;
          _infoText = null;
        });
        await _sendVerificationEmail();
        return;
      }
      widget.onSuccess();
    } else {
      setState(() => _errorText = res.error);
    }
  }

  void _openForgotPasswordFlow() {
    HapticFeedback.selectionClick();
    FocusScope.of(context).unfocus();
    _resetEmailController.text = _emailController.text.trim();
    setState(() {
      _step = _EmailFlowStep.forgotPassword;
      _errorText = null;
      _infoText = null;
    });
    if (_resetEmailController.text.isEmpty) {
      Future.delayed(const Duration(milliseconds: 140), () {
        if (mounted) _resetEmailFocus.requestFocus();
      });
    }
  }

  Future<void> _sendPasswordReset({bool isResend = false}) async {
    FocusScope.of(context).unfocus();
    final targetEmail = _resetEmailController.text.trim().toLowerCase();
    setState(() {
      if (isResend) {
        _resendingEmail = true;
      } else {
        _sendingReset = true;
      }
      _errorText = null;
      _infoText = null;
    });

    final res = await _cloudSync.sendPasswordReset(targetEmail);
    if (!mounted) return;
    setState(() {
      _sendingReset = false;
      _resendingEmail = false;
    });

    if (res.success) {
      HapticFeedback.lightImpact();
      _emailController.text = targetEmail;
      _startResendCooldown();
      setState(() {
        _step = _EmailFlowStep.resetEmailSent;
        _errorText = null;
        _infoText = isResend ? 'Sent another reset link to $targetEmail.' : null;
      });
    } else {
      setState(() => _errorText = res.error);
    }
  }

  Future<void> _openInboxApp() async {
    HapticFeedback.selectionClick();
    final opened = await _cloudSync.openEmailApp();
    if (!mounted) return;
    if (!opened) {
      setState(() {
        _infoText = 'Open your email app (Gmail / Outlook) and look for a message from Seeder.';
      });
    }
  }

  void _returnToSignInAfterReset() {
    HapticFeedback.selectionClick();
    final resetEmail = _resetEmailController.text.trim();
    if (resetEmail.isNotEmpty) {
      _emailController.text = resetEmail;
    }
    _passwordController.clear();
    setState(() {
      _isSignUp = false;
      _step = _EmailFlowStep.credentials;
      _errorText = null;
      _infoText = 'Enter your new password once updated.';
    });
    Future.delayed(const Duration(milliseconds: 140), () {
      if (mounted) _passwordFocus.requestFocus();
    });
  }

  void _setMode(bool signUp) {
    if (_isSignUp == signUp) return;
    HapticFeedback.selectionClick();
    setState(() {
      _isSignUp = signUp;
      _errorText = null;
      _infoText = null;
    });
  }

  Widget _buildStatusBanner({required String message, required bool isError}) {
    final tint = isError ? const Color(0xFFF87171) : const Color(0xFF4ADE80);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tint.withValues(alpha: 0.28)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
            color: tint,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                color: tint,
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildForgotPasswordView(BuildContext context) {
    const bg = Color(0xFF09090B);
    const bone = Color(0xFFF4F1EA);
    final emailText = _resetEmailController.text.trim();
    final hasValidEmail = emailText.contains('@') && emailText.contains('.');
    final canSend = hasValidEmail && !_sendingReset;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 22, 4),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, color: bone, size: 22),
                    onPressed: () {
                      setState(() {
                        _step = _EmailFlowStep.credentials;
                        _errorText = null;
                        _infoText = null;
                      });
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: const Color(0xFF131317),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFFFBBF24).withValues(alpha: 0.35),
                              ),
                            ),
                            child: const Icon(
                              Icons.lock_reset_rounded,
                              color: Color(0xFFFBBF24),
                              size: 24,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'Reset password',
                          style: TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            color: bone,
                            letterSpacing: -0.9,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Enter the email linked to your account. We will send you a link to set a new password.',
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.48,
                            color: bone.withValues(alpha: 0.56),
                          ),
                        ),
                        const SizedBox(height: 28),
                        const Text(
                          'Email address',
                          style: TextStyle(
                            color: bone,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _resetEmailController,
                          focusNode: _resetEmailFocus,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) {
                            if (canSend) _sendPasswordReset();
                          },
                          style: const TextStyle(color: bone, fontSize: 15),
                          decoration: _cleanFieldDecoration(
                            hint: 'you@example.com',
                            suffixIcon: _resetEmailController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 18),
                                    onPressed: () {
                                      _resetEmailController.clear();
                                      _resetEmailFocus.requestFocus();
                                    },
                                  )
                                : null,
                          ),
                        ),
                        if (_errorText != null) ...[
                          const SizedBox(height: 16),
                          _buildStatusBanner(message: _errorText!, isError: true),
                        ],
                        const SizedBox(height: 24),
                        SizedBox(
                          height: 52,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: canSend ? Colors.white : const Color(0xFF232329),
                              foregroundColor: bg,
                              disabledBackgroundColor: const Color(0xFF232329),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                            onPressed: canSend ? () => _sendPasswordReset() : null,
                            child: _sendingReset
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2.2, color: bg),
                                  )
                                : Text(
                                    'Send reset link',
                                    style: TextStyle(
                                      color: canSend ? bg : Colors.white54,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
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
      ),
    );
  }

  Widget _buildEmailSentView(BuildContext context, {required bool isPasswordReset}) {
    const bg = Color(0xFF09090B);
    const bone = Color(0xFFF4F1EA);

    final targetEmail = isPasswordReset
        ? _resetEmailController.text.trim()
        : _emailController.text.trim();

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 20, 4),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, color: bone, size: 22),
                    onPressed: () {
                      if (!isPasswordReset) {
                        _cloudSync.clearPendingEmailVerification();
                      }
                      setState(() {
                        _step = isPasswordReset
                            ? _EmailFlowStep.forgotPassword
                            : _EmailFlowStep.credentials;
                        _errorText = null;
                        _infoText = null;
                      });
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          isPasswordReset ? 'Check your inbox' : 'Verify your email',
                          style: const TextStyle(
                            color: bone,
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.9,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text.rich(
                          TextSpan(
                            style: TextStyle(
                              color: bone.withValues(alpha: 0.56),
                              fontSize: 14.5,
                              height: 1.5,
                            ),
                            children: [
                              TextSpan(
                                text: isPasswordReset
                                    ? 'Reset link sent to '
                                    : 'Verification link sent to ',
                              ),
                              TextSpan(
                                text: targetEmail,
                                style: const TextStyle(color: bone, fontWeight: FontWeight.w700),
                              ),
                              TextSpan(
                                text: isPasswordReset
                                    ? '. Open it to set a new password.'
                                    : '. Tap the link, then return here.',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: GestureDetector(
                            onTap: () {
                              if (!isPasswordReset) {
                                _cloudSync.clearPendingEmailVerification();
                              }
                              setState(() {
                                _step = isPasswordReset
                                    ? _EmailFlowStep.forgotPassword
                                    : _EmailFlowStep.credentials;
                                _errorText = null;
                                _infoText = null;
                              });
                            },
                            child: Text(
                              'Wrong email? Change',
                              style: TextStyle(
                                color: bone.withValues(alpha: 0.65),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),

                        if (_errorText != null) ...[
                          const SizedBox(height: 18),
                          _buildStatusBanner(message: _errorText!, isError: true),
                        ],
                        if (_infoText != null) ...[
                          const SizedBox(height: 18),
                          _buildStatusBanner(message: _infoText!, isError: false),
                        ],

                        const Spacer(),

                        SizedBox(
                          height: 52,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: bg,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                            onPressed: isPasswordReset
                                ? _openInboxApp
                                : (_checkingVerified ? null : _checkEmailVerified),
                            child: !isPasswordReset && _checkingVerified
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2.2, color: bg),
                                  )
                                : Text(
                                    isPasswordReset ? 'Open email app' : 'Continue',
                                    style: const TextStyle(
                                      color: bg,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 10),

                        SizedBox(
                          height: 48,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              backgroundColor: const Color(0xFF131317),
                              foregroundColor: bone,
                              side: const BorderSide(color: Color(0xFF27272D)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: isPasswordReset ? _returnToSignInAfterReset : _openInboxApp,
                            child: Text(
                              isPasswordReset ? 'Back to Sign in' : 'Open email app',
                              style: const TextStyle(
                                color: bone,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),

                        Center(
                          child: TextButton(
                            onPressed: (_resendCooldown > 0 || _resendingEmail)
                                ? null
                                : () => isPasswordReset
                                    ? _sendPasswordReset(isResend: true)
                                    : _sendVerificationEmail(isResend: true),
                            child: _resendingEmail
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: bone),
                                  )
                                : Text(
                                    _resendCooldown > 0
                                        ? 'Resend in ${_resendCooldown}s'
                                        : 'Resend email',
                                    style: TextStyle(
                                      color: _resendCooldown > 0
                                          ? Colors.white38
                                          : bone.withValues(alpha: 0.72),
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF09090B);
    const bone = Color(0xFFF4F1EA);

    if (_step == _EmailFlowStep.forgotPassword) {
      return _buildForgotPasswordView(context);
    }
    if (_step == _EmailFlowStep.resetEmailSent) {
      return _buildEmailSentView(context, isPasswordReset: true);
    }
    if (_step == _EmailFlowStep.verifyEmailSent) {
      return _buildEmailSentView(context, isPasswordReset: false);
    }

    final emailText = _emailController.text.trim();
    final passwordText = _passwordController.text;
    final hasValidEmail = emailText.contains('@') && emailText.contains('.');
    final hasMinPassword = passwordText.length >= 6;
    final canSubmit = hasValidEmail && hasMinPassword && !_isSubmitting;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            // Clean AppBar-like row with Back + Sign in / Sign up underline toggle
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 22, 4),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, color: bone, size: 22),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  _UnderlineTab(
                    label: 'Sign in',
                    active: !_isSignUp,
                    onTap: () => _setMode(false),
                  ),
                  const SizedBox(width: 20),
                  _UnderlineTab(
                    label: 'Sign up',
                    active: _isSignUp,
                    onTap: () => _setMode(true),
                  ),
                ],
              ),
            ),

            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _isSignUp ? 'Create account' : 'Sign in',
                          style: const TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            color: bone,
                            letterSpacing: -0.9,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _isSignUp
                              ? 'Use your email to create a Seeder account.'
                              : 'Enter your email and password to continue.',
                          style: TextStyle(
                            fontSize: 14,
                            color: bone.withValues(alpha: 0.54),
                          ),
                        ),
                        const SizedBox(height: 28),

                        AnimatedSize(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          child: _isSignUp
                              ? Padding(
                                  padding: const EdgeInsets.only(bottom: 18),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Name',
                                        style: TextStyle(
                                          color: bone,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      TextField(
                                        controller: _nameController,
                                        focusNode: _nameFocus,
                                        textInputAction: TextInputAction.next,
                                        onSubmitted: (_) => _emailFocus.requestFocus(),
                                        style: const TextStyle(color: bone, fontSize: 15),
                                        decoration: _cleanFieldDecoration(hint: 'Your name'),
                                      ),
                                    ],
                                  ),
                                )
                              : const SizedBox.shrink(),
                        ),

                        const Text(
                          'Email',
                          style: TextStyle(
                            color: bone,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _emailController,
                          focusNode: _emailFocus,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          onSubmitted: (_) => _passwordFocus.requestFocus(),
                          style: const TextStyle(color: bone, fontSize: 15),
                          decoration: _cleanFieldDecoration(
                            hint: 'you@example.com',
                            suffixIcon: _emailController.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 18),
                                    onPressed: () {
                                      _emailController.clear();
                                      _emailFocus.requestFocus();
                                    },
                                  )
                                : null,
                          ),
                        ),

                        const SizedBox(height: 18),

                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Password',
                              style: TextStyle(
                                color: bone,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (!_isSignUp)
                              GestureDetector(
                                onTap: _openForgotPasswordFlow,
                                child: Text(
                                  'Forgot password?',
                                  style: TextStyle(
                                    color: const Color(0xFFFBBF24).withValues(alpha: 0.9),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              )
                            else
                              Text(
                                hasMinPassword ? 'Looks good' : 'Min 6 characters',
                                style: TextStyle(
                                  color: hasMinPassword
                                      ? const Color(0xFF4ADE80)
                                      : bone.withValues(alpha: 0.45),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _passwordController,
                          focusNode: _passwordFocus,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) {
                            if (canSubmit) _submit();
                          },
                          style: const TextStyle(color: bone, fontSize: 15),
                          decoration: _cleanFieldDecoration(
                            hint: '••••••••',
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                color: Colors.white54,
                                size: 19,
                              ),
                              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                            ),
                          ),
                        ),

                        if (_errorText != null) ...[
                          const SizedBox(height: 16),
                          _buildStatusBanner(message: _errorText!, isError: true),
                        ],
                        if (_infoText != null) ...[
                          const SizedBox(height: 16),
                          _buildStatusBanner(message: _infoText!, isError: false),
                        ],

                        const SizedBox(height: 26),

                        SizedBox(
                          height: 52,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: canSubmit ? Colors.white : const Color(0xFF232329),
                              foregroundColor: bg,
                              disabledBackgroundColor: const Color(0xFF232329),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                            onPressed: _isSubmitting ? null : _submit,
                            child: _isSubmitting
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2.2, color: bg),
                                  )
                                : Text(
                                    _isSignUp ? 'Create account' : 'Continue',
                                    style: TextStyle(
                                      color: canSubmit ? bg : Colors.white54,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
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
      ),
    );
  }

  InputDecoration _cleanFieldDecoration({
    required String hint,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.24), fontSize: 14.5),
      filled: true,
      fillColor: const Color(0xFF131317),
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF27272D)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF27272D)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.white, width: 1.3),
      ),
    );
  }
}

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final CloudSyncService _cloudSync = CloudSyncService();
  final TextEditingController _currentController = TextEditingController();
  final TextEditingController _newController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _isSaving = false;
  bool _done = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _currentController.addListener(_refresh);
    _newController.addListener(_refresh);
    _confirmController.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    final res = await _cloudSync.changeEmailPassword(
      currentPassword: _currentController.text,
      newPassword: _newController.text,
    );

    if (!mounted) return;
    setState(() => _isSaving = false);

    if (res.success) {
      HapticFeedback.mediumImpact();
      setState(() => _done = true);
    } else {
      setState(() => _errorText = res.error);
    }
  }

  InputDecoration _minimalDecoration(String hint, bool obscure, VoidCallback toggle) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.24), fontSize: 14.5),
      filled: true,
      fillColor: const Color(0xFF131317),
      contentPadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
      suffixIcon: IconButton(
        icon: Icon(
          obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          color: Colors.white54,
          size: 19,
        ),
        onPressed: toggle,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF27272D)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF27272D)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Colors.white, width: 1.3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF09090B);
    const bone = Color(0xFFF4F1EA);

    final email = _cloudSync.userNotifier.value?.email ?? '';
    final hasMin = _newController.text.length >= 6;
    final matches = _newController.text.isNotEmpty && _newController.text == _confirmController.text;
    final canSave = _currentController.text.isNotEmpty && hasMin && matches && !_isSaving;

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 20, 4),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, color: bone, size: 22),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: _done
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Align(
                                alignment: Alignment.centerLeft,
                                child: Icon(Icons.check_circle_outline_rounded, color: Color(0xFF4ADE80), size: 34),
                              ),
                              const SizedBox(height: 18),
                              const Text(
                                'Password updated',
                                style: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                  color: bone,
                                  letterSpacing: -0.9,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Your password has been saved cleanly.',
                                style: TextStyle(color: bone.withValues(alpha: 0.56), fontSize: 14.5),
                              ),
                              const SizedBox(height: 28),
                              SizedBox(
                                height: 52,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: bg,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    elevation: 0,
                                  ),
                                  onPressed: () => Navigator.of(context).pop(),
                                  child: const Text(
                                    'Done',
                                    style: TextStyle(color: bg, fontSize: 15, fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'Change password',
                                style: TextStyle(
                                  fontSize: 30,
                                  fontWeight: FontWeight.w800,
                                  color: bone,
                                  letterSpacing: -0.9,
                                ),
                              ),
                              if (email.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'For $email',
                                  style: TextStyle(color: bone.withValues(alpha: 0.54), fontSize: 14),
                                ),
                              ],
                              const SizedBox(height: 26),
                              const Text(
                                'Current password',
                                style: TextStyle(color: bone, fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _currentController,
                                obscureText: _obscureCurrent,
                                textInputAction: TextInputAction.next,
                                style: const TextStyle(color: bone, fontSize: 15),
                                decoration: _minimalDecoration(
                                  'Enter current password',
                                  _obscureCurrent,
                                  () => setState(() => _obscureCurrent = !_obscureCurrent),
                                ),
                              ),
                              const SizedBox(height: 18),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'New password',
                                    style: TextStyle(color: bone, fontSize: 13, fontWeight: FontWeight.w600),
                                  ),
                                  Text(
                                    hasMin ? 'Looks good' : 'Min 6 characters',
                                    style: TextStyle(
                                      color: hasMin ? const Color(0xFF4ADE80) : bone.withValues(alpha: 0.45),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _newController,
                                obscureText: _obscureNew,
                                textInputAction: TextInputAction.next,
                                style: const TextStyle(color: bone, fontSize: 15),
                                decoration: _minimalDecoration(
                                  'Enter new password',
                                  _obscureNew,
                                  () => setState(() => _obscureNew = !_obscureNew),
                                ),
                              ),
                              const SizedBox(height: 18),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    'Confirm password',
                                    style: TextStyle(color: bone, fontSize: 13, fontWeight: FontWeight.w600),
                                  ),
                                  if (_confirmController.text.isNotEmpty)
                                    Text(
                                      matches ? 'Matched' : 'Does not match',
                                      style: TextStyle(
                                        color: matches ? const Color(0xFF4ADE80) : const Color(0xFFF87171),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _confirmController,
                                obscureText: _obscureConfirm,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) {
                                  if (canSave) _save();
                                },
                                style: const TextStyle(color: bone, fontSize: 15),
                                decoration: _minimalDecoration(
                                  'Confirm new password',
                                  _obscureConfirm,
                                  () => setState(() => _obscureConfirm = !_obscureConfirm),
                                ),
                              ),
                              if (_errorText != null) ...[
                                const SizedBox(height: 16),
                                Text(
                                  _errorText!,
                                  style: const TextStyle(color: Color(0xFFF87171), fontSize: 13),
                                ),
                              ],
                              const SizedBox(height: 26),
                              SizedBox(
                                height: 52,
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: canSave ? Colors.white : const Color(0xFF232329),
                                    foregroundColor: bg,
                                    disabledBackgroundColor: const Color(0xFF232329),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    elevation: 0,
                                  ),
                                  onPressed: canSave ? _save : null,
                                  child: _isSaving
                                      ? const SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(strokeWidth: 2.2, color: bg),
                                        )
                                      : Text(
                                          'Save password',
                                          style: TextStyle(
                                            color: canSave ? bg : Colors.white54,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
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
      ),
    );
  }
}

class _UnderlineTab extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _UnderlineTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const bone = Color(0xFFF4F1EA);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              label,
              style: TextStyle(
                color: active ? bone : bone.withValues(alpha: 0.45),
                fontSize: 14,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: 2,
            width: active ? 24 : 0,
            decoration: BoxDecoration(
              color: const Color(0xFFFBBF24),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }
}

class _GoogleLogo extends StatelessWidget {
  final double size;
  const _GoogleLogo({this.size = 20});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _GoogleLogoPainter(),
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final stroke = size.width * 0.19;
    final radius = (size.width - stroke) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.butt;

    paint.color = const Color(0xFFEA4335);
    canvas.drawArc(rect, -3.1415926 * 0.78, 3.1415926 * 0.56, false, paint);

    paint.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, 3.1415926 * 0.72, 3.1415926 * 0.50, false, paint);

    paint.color = const Color(0xFF34A853);
    canvas.drawArc(rect, 3.1415926 * 0.18, 3.1415926 * 0.54, false, paint);

    paint.color = const Color(0xFF4285F4);
    canvas.drawArc(rect, -0.05, 3.1415926 * 0.25, false, paint);

    final barPaint = Paint()
      ..color = const Color(0xFF4285F4)
      ..style = PaintingStyle.fill;
    final barHeight = stroke * 0.96;
    canvas.drawRect(
      Rect.fromLTWH(
        center.dx - stroke * 0.05,
        center.dy - barHeight / 2,
        size.width / 2 - stroke * 0.05,
        barHeight,
      ),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
