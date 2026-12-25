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

class _EmailAuthPageState extends State<_EmailAuthPage> {
  final CloudSyncService _cloudSync = CloudSyncService();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();

  final FocusNode _nameFocus = FocusNode();
  final FocusNode _emailFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();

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
  void initState() {
    super.initState();
    _emailController.addListener(_refreshUi);
    _passwordController.addListener(_refreshUi);
    _emailFocus.addListener(_refreshUi);
    _passwordFocus.addListener(_refreshUi);
    _nameFocus.addListener(_refreshUi);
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
        _infoText = 'Verification email sent.';
      });
    } else {
      setState(() => _errorText = 'Could not send email yet. Please retry in a moment.');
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
      setState(() => _infoText = 'Reset link sent to ${_emailController.text.trim()}.');
    } else {
      setState(() => _errorText = res.error);
    }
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

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF09090B);
    const bone = Color(0xFFF4F1EA);

    if (_awaitingVerification) {
      return Scaffold(
        backgroundColor: bg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded, color: bone, size: 22),
            onPressed: () {
              _cloudSync.clearPendingEmailVerification();
              setState(() {
                _awaitingVerification = false;
                _errorText = null;
                _infoText = null;
              });
            },
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 28),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Icon(Icons.mark_email_unread_outlined, color: bone, size: 32),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Check your inbox',
                      style: TextStyle(
                        color: bone,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.9,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text.rich(
                      TextSpan(
                        style: TextStyle(
                          color: bone.withValues(alpha: 0.58),
                          fontSize: 14.5,
                          height: 1.5,
                        ),
                        children: [
                          const TextSpan(text: 'We sent a verification link to '),
                          TextSpan(
                            text: _emailController.text.trim(),
                            style: const TextStyle(color: bone, fontWeight: FontWeight.w600),
                          ),
                          const TextSpan(text: '. Open the link, then tap Continue.'),
                        ],
                      ),
                    ),
                    if (_errorText != null) ...[
                      const SizedBox(height: 18),
                      Text(
                        _errorText!,
                        style: const TextStyle(color: Color(0xFFF87171), fontSize: 13),
                      ),
                    ],
                    if (_infoText != null) ...[
                      const SizedBox(height: 18),
                      Text(
                        _infoText!,
                        style: const TextStyle(color: Color(0xFF4ADE80), fontSize: 13),
                      ),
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
                        onPressed: _checkingVerified ? null : _checkEmailVerified,
                        child: _checkingVerified
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2.2, color: bg),
                              )
                            : const Text(
                                'Continue',
                                style: TextStyle(
                                  color: bg,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: TextButton(
                        onPressed: _resendCooldown > 0 ? null : _sendVerificationEmail,
                        child: Text(
                          _resendCooldown > 0
                              ? 'Resend email in ${_resendCooldown}s'
                              : 'Resend email',
                          style: TextStyle(
                            color: _resendCooldown > 0 ? Colors.white38 : bone.withValues(alpha: 0.72),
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
      );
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
                                onTap: _forgotPassword,
                                child: Text(
                                  'Forgot password?',
                                  style: TextStyle(
                                    color: bone.withValues(alpha: 0.62),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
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
                          Text(
                            _errorText!,
                            style: const TextStyle(color: Color(0xFFF87171), fontSize: 13),
                          ),
                        ],
                        if (_infoText != null) ...[
                          const SizedBox(height: 16),
                          Text(
                            _infoText!,
                            style: const TextStyle(color: Color(0xFF4ADE80), fontSize: 13),
                          ),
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
