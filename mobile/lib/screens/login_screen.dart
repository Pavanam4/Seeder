import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/cloud_sync_service.dart';
import '../theme/app_theme.dart';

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

  bool _isGoogleLoading = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _floatController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat(reverse: true);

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
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => _EmailAuthSheet(
        onSuccess: () {
          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
          widget.onSuccess?.call();
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0F),
      body: Stack(
        children: [
          // Dark animated floating rounded tiles (matching reference layout in dark theme)
          AnimatedBuilder(
            animation: _floatController,
            builder: (_, __) {
              final t = _floatController.value;
              final dy1 = math.sin(t * math.pi) * 14;
              final dy2 = math.cos(t * math.pi) * 16;
              return Stack(
                children: [
                  Positioned(
                    top: -40 + dy1,
                    right: -30,
                    child: Transform.rotate(
                      angle: 0.24 + (t * 0.04),
                      child: Container(
                        width: 170,
                        height: 170,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.035),
                          borderRadius: BorderRadius.circular(34),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.04)),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: size.height * 0.25 + dy2,
                    left: -55,
                    child: Transform.rotate(
                      angle: -0.22 - (t * 0.04),
                      child: Container(
                        width: 165,
                        height: 165,
                        decoration: BoxDecoration(
                          color: AppTheme.accent.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(34),
                          border: Border.all(color: AppTheme.accent.withValues(alpha: 0.08)),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: size.height * 0.34 - dy1,
                    right: -45,
                    child: Transform.rotate(
                      angle: 0.18 - (t * 0.03),
                      child: Container(
                        width: 160,
                        height: 160,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1DB954).withValues(alpha: 0.045),
                          borderRadius: BorderRadius.circular(34),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.04)),
                        ),
                      ),
                    ),
                  ),
                  // Subtle ambient glow
                  Positioned(
                    top: size.height * 0.14,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        width: 260,
                        height: 260,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              AppTheme.accent.withValues(alpha: 0.14 + (t * 0.06)),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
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

                          // Editorial 2-line Title
                          Text(
                            'Your own\nMusic Space',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.playfairDisplay(
                              fontSize: 34,
                              height: 1.15,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                              letterSpacing: -0.4,
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Seeder.play • Web & Mobile Synced',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textMuted,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.3,
                            ),
                          ),

                          const SizedBox(height: 30),

                          // 1. Continue with Google (Dark Pill Button with 4-color Google Logo)
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1D1D24),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: const StadiumBorder(),
                              side: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
                              elevation: 0,
                            ),
                            onPressed: _isGoogleLoading ? null : _handleGoogleSignIn,
                            child: _isGoogleLoading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                                  )
                                : const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      _GoogleLogo(size: 19),
                                      SizedBox(width: 11),
                                      Text(
                                        'Continue with Google',
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),

                          const SizedBox(height: 12),

                          // 2. Continue with Email (Soft Pill Button)
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white.withValues(alpha: 0.08),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              shape: const StadiumBorder(),
                              side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                              elevation: 0,
                            ),
                            onPressed: _openEmailSheet,
                            child: const Text(
                              'Continue with Email',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),

                          if (_errorText != null) ...[
                            const SizedBox(height: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.35)),
                              ),
                              child: Text(
                                _errorText!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                              ),
                            ),
                          ],

                          const SizedBox(height: 16),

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

class _EmailAuthSheet extends StatefulWidget {
  final VoidCallback onSuccess;
  const _EmailAuthSheet({required this.onSuccess});

  @override
  State<_EmailAuthSheet> createState() => _EmailAuthSheetState();
}

class _EmailAuthSheetState extends State<_EmailAuthSheet> {
  final CloudSyncService _cloudSync = CloudSyncService();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();

  bool _isSignUp = false;
  bool _obscurePassword = true;
  bool _isSubmitting = false;
  String? _errorText;
  String? _infoText;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    super.dispose();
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
      setState(() => _infoText = 'Password reset email sent to ${_emailController.text.trim()}.');
    } else {
      setState(() => _errorText = res.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 22 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text(
              _isSignUp ? 'Create Email Account' : 'Continue with Email',
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white),
            ),
            const SizedBox(height: 14),
            if (_isSignUp) ...[
              TextField(
                controller: _nameController,
                textInputAction: TextInputAction.next,
                style: const TextStyle(color: Colors.white),
                decoration: _inputDecoration('Display name', Icons.person_outline_rounded),
              ),
              const SizedBox(height: 10),
            ],
            TextField(
              controller: _emailController,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofocus: true,
              style: const TextStyle(color: Colors.white),
              decoration: _inputDecoration('Email address', Icons.email_outlined),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passwordController,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              style: const TextStyle(color: Colors.white),
              decoration: _inputDecoration(
                'Password (min 6 chars)',
                Icons.lock_outline_rounded,
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    color: AppTheme.textMuted,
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
                  child: const Text('Forgot password?', style: TextStyle(color: AppTheme.textSecondary, fontSize: 12)),
                ),
              )
            else
              const SizedBox(height: 12),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.accent,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: const StadiumBorder(),
              ),
              onPressed: _isSubmitting ? null : _submit,
              child: _isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(
                      _isSignUp ? 'Create Account & Sync' : 'Sign In & Sync',
                      style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
                    ),
            ),
            TextButton(
              onPressed: () => setState(() {
                _isSignUp = !_isSignUp;
                _errorText = null;
                _infoText = null;
              }),
              child: Text(
                _isSignUp ? 'Already have an account? Sign In' : 'New to Seeder? Create Account',
                style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
              ),
            ),
            if (_errorText != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _errorText!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 12),
                ),
              ),
            if (_infoText != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _infoText!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF1DB954), fontSize: 12),
                ),
              ),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(String hint, IconData icon, {Widget? suffixIcon}) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 13.5),
      filled: true,
      fillColor: AppTheme.surfaceLight,
      prefixIcon: Icon(icon, color: AppTheme.accent, size: 20),
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppTheme.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppTheme.border),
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
