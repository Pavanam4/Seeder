import 'dart:async';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/cloud_sync_service.dart';
import '../services/seasonal_theme_service.dart';
import '../theme/app_theme.dart';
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

class _LoginScreenState extends State<LoginScreen> with TickerProviderStateMixin {
  final CloudSyncService _cloudSync = CloudSyncService();

  late final AnimationController _entranceController;
  late final AnimationController _floatController;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;
  final GlobalKey _loginIslandKey = GlobalKey();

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
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _floatController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 22),
    )..repeat();

    _fadeAnim = CurvedAnimation(parent: _entranceController, curve: Curves.easeOut);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.06),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _entranceController, curve: Curves.easeOutCubic));

    _entranceController.forward();
  }

  @override
  void dispose() {
    _entranceController.dispose();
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
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 280),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (pageCtx, _, __) => _EmailAuthPage(
          onSuccess: () {
            if (pageCtx.mounted) Navigator.pop(pageCtx);
            widget.onSuccess?.call();
          },
        ),
        transitionsBuilder: (_, animation, __, child) {
          final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.05),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0C),
      body: Stack(
        children: [
          // Canva-style animated tilted 3-column music thumbnail collage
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
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.12),
                                  width: 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.45),
                                    blurRadius: 16,
                                    offset: const Offset(0, 8),
                                  ),
                                ],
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
                                    size: 34,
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
                      // Ambient violet breathing glow behind headline
                      Positioned(
                        bottom: size.height * 0.28,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Container(
                            width: 300,
                            height: 220,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  AppTheme.accent.withValues(
                                    alpha: 0.22 + math.sin(progress * math.pi * 2) * 0.06,
                                  ),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Smooth dark gradient scrim so title & buttons stay razor-sharp
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.28, 0.56, 0.78, 1.0],
                              colors: [
                                const Color(0xFF0A0A0C).withValues(alpha: 0.52),
                                const Color(0xFF0A0A0C).withValues(alpha: 0.26),
                                const Color(0xFF0A0A0C).withValues(alpha: 0.80),
                                const Color(0xFF0A0A0C).withValues(alpha: 0.96),
                                const Color(0xFF0A0A0C),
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

          // Seasonal Christmas Garland & Gentle Snowfall Overlay on Login Screen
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
                        islandKey: _loginIslandKey,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),

          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: FadeTransition(
                    opacity: _fadeAnim,
                    child: SlideTransition(
                      position: _slideAnim,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Spacer(flex: 3),

                          // Clean Seeder mark (borderless, crisp vector silhouette)
                          Center(
                            child: Image.asset(
                              'assets/branding/seeder_mark.png',
                              width: 56,
                              height: 56,
                              fit: BoxFit.contain,
                            ),
                          ),
                          const SizedBox(height: 18),

                          // Crisp Modern Title (matching Seeder UI typography)
                          const Text(
                            'Your own',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 34,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: -0.8,
                            ),
                          ),
                          ShaderMask(
                            shaderCallback: (bounds) => const LinearGradient(
                              colors: [Color(0xFFFFFFFF), Color(0xFFFDE68A), Color(0xFFFBBF24)],
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                            ).createShader(bounds),
                            child: const Text(
                              'Music Space',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 36,
                                height: 1.14,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: -0.9,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'Stream  •  Download  •  Sync everywhere',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.white.withValues(alpha: 0.62),
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.2,
                            ),
                          ),

                          const SizedBox(height: 26),

                          // Sleek #14131E Floating Action Island matching Seeder Bottom Switcher
                          Container(
                            key: _loginIslandKey,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFF141316).withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(28),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.45),
                                  blurRadius: 24,
                                  offset: const Offset(0, 12),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // 1. Continue with Google (Crisp White Active Pill)
                                SizedBox(
                                  height: 52,
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.white,
                                      foregroundColor: const Color(0xFF141316),
                                      shape: const StadiumBorder(),
                                      elevation: 0,
                                    ),
                                    onPressed: _isGoogleLoading ? null : _handleGoogleSignIn,
                                    child: _isGoogleLoading
                                        ? const SizedBox(
                                            width: 20,
                                            height: 20,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.2,
                                              color: Color(0xFF141316),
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
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF141316),
                                                ),
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                // 2. Continue with Email (Dark Glass Pill)
                                SizedBox(
                                  height: 52,
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.white.withValues(alpha: 0.07),
                                      foregroundColor: Colors.white,
                                      shape: const StadiumBorder(),
                                      side: BorderSide(color: Colors.white.withValues(alpha: 0.11)),
                                      elevation: 0,
                                    ),
                                    onPressed: _openEmailSheet,
                                    child: const Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Icon(Icons.mail_outline_rounded, size: 19, color: Colors.white),
                                        SizedBox(width: 10),
                                        Text(
                                          'Continue with Email',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w700,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          if (_errorText != null) ...[
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
                              ),
                              child: Text(
                                _errorText!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                              ),
                            ),
                          ],

                          const SizedBox(height: 14),

                          // Subtle Skip Login
                          if (widget.showGuestSkip)
                            TextButton(
                              onPressed: () async {
                                await _cloudSync.continueAsGuest();
                                widget.onSuccess?.call();
                              },
                              child: const Text(
                                'Skip login for now',
                                style: TextStyle(
                                  color: AppTheme.textMuted,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            )
                          else
                            TextButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: const Text(
                                'Cancel',
                                style: TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
                              ),
                            ),

                          const Spacer(flex: 1),
                        ],
                      ),
                    ),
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

class _EmailAuthPageState extends State<_EmailAuthPage> {
  final CloudSyncService _cloudSync = CloudSyncService();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();

  bool _isSignUp = false;
  bool _obscurePassword = true;
  bool _isSubmitting = false;
  bool _awaitingVerification = false;
  bool _checkingVerified = false;
  int _resendCooldown = 0;
  Timer? _resendTimer;
  String? _errorText;
  String? _infoText;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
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

  Future<void> _sendVerificationEmail() async {
    final ok = await _cloudSync.sendPendingEmailVerification();
    if (!mounted) return;
    if (ok) {
      _startResendCooldown();
      setState(() {
        _errorText = null;
        _infoText = 'Verification link sent to your inbox.';
      });
    } else {
      setState(() => _errorText = 'Could not send email yet. Wait a moment and try again.');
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
        _errorText = 'Not verified yet. Open the link we sent to your inbox.';
      });
    }
  }

  Future<void> _submit() async {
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
      if (res.requiresVerification) {
        setState(() {
          _awaitingVerification = true;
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

  Future<void> _forgotPassword() async {
    setState(() {
      _errorText = null;
      _infoText = null;
    });
    final res = await _cloudSync.sendPasswordReset(_emailController.text);
    if (!mounted) return;
    if (res.success) {
      setState(() => _infoText = 'Password reset link sent to ${_emailController.text.trim()}.');
    } else {
      setState(() => _errorText = res.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_awaitingVerification) {
      return Scaffold(
        backgroundColor: const Color(0xFF0A0A0C),
        body: Stack(
          children: [
            Positioned(
              top: -120,
              left: -80,
              right: -80,
              height: 300,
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
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
                child: Column(
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Material(
                        color: Colors.white.withValues(alpha: 0.06),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () {
                            _cloudSync.clearPendingEmailVerification();
                            setState(() {
                              _awaitingVerification = false;
                              _errorText = null;
                              _infoText = null;
                            });
                          },
                          child: const SizedBox(
                            width: 40,
                            height: 40,
                            child: Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20),
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        color: AppTheme.accent.withValues(alpha: 0.16),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppTheme.accentLight.withValues(alpha: 0.3),
                        ),
                      ),
                      child: const Icon(
                        Icons.mark_email_unread_outlined,
                        color: AppTheme.accentLight,
                        size: 32,
                      ),
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      'Verify your email',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 27,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'We sent a verification link to',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141316),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                      ),
                      child: Text(
                        _emailController.text.trim(),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Open your inbox, tap the link, then continue below.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.52),
                        fontSize: 12.5,
                      ),
                    ),
                    if (_errorText != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _errorText!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFFF87171), fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ],
                    if (_infoText != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _infoText!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF4ADE80), fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ],
                    const Spacer(),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xFF0A0A0C),
                          shape: const StadiumBorder(),
                          elevation: 0,
                        ),
                        onPressed: _checkingVerified ? null : _checkEmailVerified,
                        child: _checkingVerified
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: Color(0xFF0A0A0C),
                                ),
                              )
                            : const Text(
                                "I've verified — Continue",
                                style: TextStyle(
                                  color: Color(0xFF0A0A0C),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: _resendCooldown > 0 ? null : _sendVerificationEmail,
                      child: Text(
                        _resendCooldown > 0
                            ? 'Resend email in ${_resendCooldown}s'
                            : 'Resend verification email',
                        style: TextStyle(
                          color: _resendCooldown > 0
                              ? Colors.white38
                              : AppTheme.accentLight,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0C),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    _isSignUp ? 'Create account' : 'Log in',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _isSignUp
                        ? 'Enter your details to get started'
                        : 'Use your email and password',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.white.withValues(alpha: 0.55),
                    ),
                  ),
                  const SizedBox(height: 36),

                  if (_isSignUp) ...[
                    _fieldLabel('Name'),
                    const SizedBox(height: 7),
                    TextField(
                      controller: _nameController,
                      textInputAction: TextInputAction.next,
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                      decoration: _minimalInput('Your name'),
                    ),
                    const SizedBox(height: 18),
                  ],

                  _fieldLabel('Email'),
                  const SizedBox(height: 7),
                  TextField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                    decoration: _minimalInput('you@example.com'),
                  ),
                  const SizedBox(height: 18),

                  _fieldLabel('Password'),
                  const SizedBox(height: 7),
                  TextField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                    style: const TextStyle(color: Colors.white, fontSize: 15),
                    decoration: _minimalInput(
                      'At least 6 characters',
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          color: Colors.white54,
                          size: 20,
                        ),
                        onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                      ),
                    ),
                  ),

                  if (!_isSignUp)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _forgotPassword,
                        child: Text(
                          'Forgot password?',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.6),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    )
                  else
                    const SizedBox(height: 26),

                  if (!_isSignUp) const SizedBox(height: 12),

                  SizedBox(
                    height: 54,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF0A0A0C),
                        shape: const StadiumBorder(),
                        elevation: 0,
                      ),
                      onPressed: _isSubmitting ? null : _submit,
                      child: _isSubmitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Color(0xFF0A0A0C),
                              ),
                            )
                          : Text(
                              _isSignUp ? 'Create account' : 'Continue',
                              style: const TextStyle(
                                color: Color(0xFF0A0A0C),
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                  ),

                  if (_errorText != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        _errorText!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.redAccent, fontSize: 12.5),
                      ),
                    ),
                  if (_infoText != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(
                        _infoText!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF4ADE80), fontSize: 12.5),
                      ),
                    ),

                  const SizedBox(height: 28),
                  Center(
                    child: TextButton(
                      onPressed: () => setState(() {
                        _isSignUp = !_isSignUp;
                        _errorText = null;
                        _infoText = null;
                      }),
                      child: Text.rich(
                        TextSpan(
                          style: TextStyle(
                            fontSize: 13.5,
                            color: Colors.white.withValues(alpha: 0.55),
                          ),
                          children: [
                            TextSpan(
                              text: _isSignUp
                                  ? 'Already have an account? '
                                  : "Don't have an account? ",
                            ),
                            TextSpan(
                              text: _isSignUp ? 'Log in' : 'Sign up',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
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
    );
  }

  Widget _fieldLabel(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: Colors.white,
      ),
    );
  }

  InputDecoration _minimalInput(String hint, {Widget? suffixIcon}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.30), fontSize: 14.5),
      filled: true,
      fillColor: const Color(0xFF18181F),
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Colors.white, width: 1.2),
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
    canvas.drawArc(rect, -math.pi * 0.78, math.pi * 0.56, false, paint);

    paint.color = const Color(0xFFFBBC05);
    canvas.drawArc(rect, math.pi * 0.72, math.pi * 0.50, false, paint);

    paint.color = const Color(0xFF34A853);
    canvas.drawArc(rect, math.pi * 0.18, math.pi * 0.54, false, paint);

    paint.color = const Color(0xFF4285F4);
    canvas.drawArc(rect, -0.05, math.pi * 0.25, false, paint);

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
