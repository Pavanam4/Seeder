import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../services/cloud_sync_service.dart';
import '../theme/app_theme.dart';

/// Full-screen "Everything is Ready!" connection reveal modeled after the web
/// LoginSuccessConnectedReveal — two circular discs (user profile + Seeder disc)
/// glide inward and magnetically dock with a soft aurora glow.
class LoginConnectedOverlay extends StatefulWidget {
  final CloudUserProfile user;
  final VoidCallback onComplete;

  const LoginConnectedOverlay({
    super.key,
    required this.user,
    required this.onComplete,
  });

  @override
  State<LoginConnectedOverlay> createState() => _LoginConnectedOverlayState();
}

class _LoginConnectedOverlayState extends State<LoginConnectedOverlay> {
  bool _isDocked = false;
  bool _showContent = false;
  bool _isDissolving = false;
  bool _completed = false;

  Timer? _dockTimer;
  Timer? _dissolveTimer;
  Timer? _finishTimer;

  @override
  void initState() {
    super.initState();
    _dockTimer = Timer(const Duration(milliseconds: 240), () {
      if (!mounted) return;
      setState(() {
        _isDocked = true;
        _showContent = true;
      });
    });
    _dissolveTimer = Timer(const Duration(milliseconds: 2400), () {
      if (!mounted) return;
      setState(() => _isDissolving = true);
    });
    _finishTimer = Timer(const Duration(milliseconds: 2850), _finish);
  }

  void _finish() {
    if (_completed) return;
    _completed = true;
    widget.onComplete();
  }

  @override
  void dispose() {
    _dockTimer?.cancel();
    _dissolveTimer?.cancel();
    _finishTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final name = user.displayName.isNotEmpty
        ? user.displayName
        : (user.email != null && user.email!.contains('@')
            ? user.email!.split('@').first
            : 'Your account');
    final providerLabel = user.provider == 'google'
        ? 'Connected with Google'
        : user.provider == 'phone'
            ? 'Verified via Mobile'
            : 'Account connected';

    return GestureDetector(
      onTap: _finish,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        opacity: _isDissolving ? 0.0 : 1.0,
        child: Material(
          color: const Color(0xFF07070D),
          child: Stack(
            children: [
              // Ambient Aurora Glow Orbs
              Positioned(
                top: -80,
                left: -60,
                child: Container(
                  width: 300,
                  height: 300,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        AppTheme.accent.withValues(alpha: 0.30),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: -70,
                right: -60,
                child: Container(
                  width: 280,
                  height: 280,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        const Color(0xFF06B6D4).withValues(alpha: 0.22),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),

              SafeArea(
                child: SizedBox.expand(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Spacer(flex: 2),

                      // Top Frosted Provider Pill
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 450),
                        opacity: _showContent ? 1.0 : 0.0,
                        child: AnimatedSlide(
                          duration: const Duration(milliseconds: 450),
                          curve: Curves.easeOutCubic,
                          offset: _showContent ? Offset.zero : const Offset(0, -0.3),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 18,
                                  height: 18,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFFBBF24),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.check_rounded,
                                    size: 12,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  providerLabel,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      const SizedBox(height: 36),

                      // Central Connection Stage: 2 Circles Docking Together
                      SizedBox(
                        height: 132,
                        width: 280,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            // Soft radial glow bloom behind docked circles
                            AnimatedScale(
                              duration: const Duration(milliseconds: 650),
                              curve: Curves.easeOutCubic,
                              scale: _isDocked ? 1.25 : 0.4,
                              child: AnimatedOpacity(
                                duration: const Duration(milliseconds: 550),
                                opacity: _isDocked ? 1.0 : 0.0,
                                child: Container(
                                  width: 150,
                                  height: 150,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: RadialGradient(
                                      colors: [
                                        const Color(0xFFFDE047).withValues(alpha: 0.45),
                                        Colors.transparent,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                            // Left Circle: User Profile Avatar
                            AnimatedAlign(
                              duration: const Duration(milliseconds: 680),
                              curve: Curves.easeOutBack,
                              alignment: _isDocked
                                  ? const Alignment(-0.34, 0)
                                  : const Alignment(-0.98, 0),
                              child: Container(
                                width: 92,
                                height: 92,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFF1A1828),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.25),
                                    width: 2.5,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.55),
                                      blurRadius: 24,
                                      offset: const Offset(0, 10),
                                    ),
                                  ],
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: (user.photoUrl != null && user.photoUrl!.isNotEmpty)
                                    ? CachedNetworkImage(
                                        imageUrl: user.photoUrl!,
                                        fit: BoxFit.cover,
                                        errorWidget: (_, __, ___) => _initialAvatar(name),
                                      )
                                    : _initialAvatar(name),
                              ),
                            ),

                            // Right Circle: Pure White Seeder Disc
                            AnimatedAlign(
                              duration: const Duration(milliseconds: 680),
                              curve: Curves.easeOutBack,
                              alignment: _isDocked
                                  ? const Alignment(0.34, 0)
                                  : const Alignment(0.98, 0),
                              child: Container(
                                width: 92,
                                height: 92,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFF0A0A0C),
                                  border: Border.all(
                                    color: const Color(0xFFFBBF24).withValues(alpha: 0.55),
                                    width: 2.5,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFFFBBF24).withValues(alpha: 0.24),
                                      blurRadius: 24,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: Image.asset(
                                    'assets/branding/seeder_mark.png',
                                    width: 46,
                                    height: 46,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            ),

                            // Glowing center link dot when docked
                            AnimatedScale(
                              duration: const Duration(milliseconds: 420),
                              curve: Curves.easeOutBack,
                              scale: _isDocked ? 1.0 : 0.0,
                              child: Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFF141316),
                                  border: Border.all(
                                    color: const Color(0xFFFDE047),
                                    width: 2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFFFDE047).withValues(alpha: 0.6),
                                      blurRadius: 12,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.link_rounded,
                                  size: 14,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 30),

                      // Hero Copy
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 520),
                        opacity: _showContent ? 1.0 : 0.0,
                        child: AnimatedSlide(
                          duration: const Duration(milliseconds: 520),
                          curve: Curves.easeOutCubic,
                          offset: _showContent ? Offset.zero : const Offset(0, 0.25),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 30),
                            child: Column(
                              children: [
                                const Text(
                                  'Everything is Ready!',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                    letterSpacing: -0.6,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text.rich(
                                  TextSpan(
                                    style: TextStyle(
                                      fontSize: 14,
                                      height: 1.5,
                                      color: Colors.white.withValues(alpha: 0.66),
                                    ),
                                    children: [
                                      const TextSpan(text: 'Connected '),
                                      TextSpan(
                                        text: name,
                                        style: const TextStyle(
                                          color: Color(0xFFC4B5FD),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const TextSpan(
                                        text:
                                            ' to Seeder.\nLibrary, likes, and playback are synced across your devices.',
                                      ),
                                    ],
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),

                      const Spacer(flex: 3),

                      Padding(
                        padding: const EdgeInsets.only(bottom: 24),
                        child: Text(
                          'Tap anywhere to continue',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.36),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _initialAvatar(String name) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFD97706), Color(0xFF1F1D22)],
        ),
      ),
      child: Center(
        child: Text(
          name.isNotEmpty ? name[0].toUpperCase() : 'U',
          style: const TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
