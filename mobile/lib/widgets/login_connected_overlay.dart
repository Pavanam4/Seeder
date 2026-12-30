import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../services/cloud_sync_service.dart';
import '../theme/app_theme.dart';

/// Minimalist human-crafted sign-in confirmation screen.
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

class _LoginConnectedOverlayState extends State<LoginConnectedOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progressController;
  bool _visible = false;
  bool _exiting = false;
  bool _completed = false;

  Timer? _enterTimer;
  Timer? _exitTimer;
  Timer? _finishTimer;

  @override
  void initState() {
    super.initState();
    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..forward();

    _enterTimer = Timer(const Duration(milliseconds: 60), () {
      if (mounted) setState(() => _visible = true);
    });
    _exitTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _exiting = true);
    });
    _finishTimer = Timer(const Duration(milliseconds: 2520), _finish);
  }

  void _finish() {
    if (_completed) return;
    _completed = true;
    widget.onComplete();
  }

  @override
  void dispose() {
    _enterTimer?.cancel();
    _exitTimer?.cancel();
    _finishTimer?.cancel();
    _progressController.dispose();
    super.dispose();
  }

  String _firstName(CloudUserProfile user) {
    final raw = user.displayName.trim();
    if (raw.isNotEmpty) {
      return raw.split(RegExp(r'\s+')).first;
    }
    final email = user.email ?? '';
    if (email.contains('@')) return email.split('@').first;
    return 'back';
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final firstName = _firstName(user);
    final providerNote = user.provider == 'google'
        ? 'Google account synced'
        : user.provider == 'phone'
            ? 'Phone verified & synced'
            : 'Library & preferences synced';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _finish,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        opacity: _exiting ? 0.0 : 1.0,
        child: Material(
          color: const Color(0xFF0B0B0D),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Top minimal brand bar
                  Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Image.asset(
                          'assets/branding/seeder_mark.png',
                          width: 20,
                          height: 20,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'SEEDER',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2.2,
                            color: Colors.white60,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Spacer(flex: 3),

                  // Clean Avatar + Corner Verified Badge
                  AnimatedScale(
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    scale: _visible ? 1.0 : 0.88,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 340),
                      opacity: _visible ? 1.0 : 0.0,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 76,
                            height: 76,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0xFF19191B),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                                width: 1.2,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: (user.photoUrl != null && user.photoUrl!.isNotEmpty)
                                ? CachedNetworkImage(
                                    imageUrl: user.photoUrl!,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, __, ___) => _initialAvatar(firstName),
                                  )
                                : _initialAvatar(firstName),
                          ),
                          Positioned(
                            right: -2,
                            bottom: -2,
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: AppTheme.accent,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFF0B0B0D),
                                  width: 2.5,
                                ),
                              ),
                              child: const Icon(
                                Icons.check_rounded,
                                size: 13,
                                color: Colors.black,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  // Clean Human Greeting
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 420),
                    opacity: _visible ? 1.0 : 0.0,
                    child: AnimatedSlide(
                      duration: const Duration(milliseconds: 420),
                      curve: Curves.easeOutCubic,
                      offset: _visible ? Offset.zero : const Offset(0, 0.12),
                      child: Column(
                        children: [
                          Text(
                            'Welcome, $firstName',
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              letterSpacing: -0.6,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            providerNote,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: Colors.white54,
                            ),
                          ),
                          if (user.email != null && user.email!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              user.email!,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.white38,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  const Spacer(flex: 3),

                  // Sleek minimal auto-progress line + Continue label
                  SizedBox(
                    width: 84,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: AnimatedBuilder(
                        animation: _progressController,
                        builder: (_, __) => LinearProgressIndicator(
                          value: _progressController.value,
                          minHeight: 2.5,
                          backgroundColor: Colors.white12,
                          valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.accent),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Continue',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white38,
                    ),
                  ),
                  const SizedBox(height: 26),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _initialAvatar(String name) {
    return Container(
      color: const Color(0xFF232327),
      alignment: Alignment.center,
      child: Text(
        name.isNotEmpty ? name[0].toUpperCase() : 'S',
        style: const TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}
