import 'dart:math';
import 'package:flutter/material.dart';
import '../services/seasonal_theme_service.dart';

/// App startup loading view:
/// - When Christmas mode is active via admin/SeasonalThemeService: renders the Flow-generated
///   matte pine & crimson berry vinyl wreath spinning smoothly with subtle snow & Seeder mark.
/// - When admin removes Christmas mode: renders clean standard dark Seeder startup loading.
class ChristmasAppLoadingScreen extends StatefulWidget {
  const ChristmasAppLoadingScreen({super.key});

  @override
  State<ChristmasAppLoadingScreen> createState() => _ChristmasAppLoadingScreenState();
}

class _ChristmasAppLoadingScreenState extends State<ChristmasAppLoadingScreen>
    with TickerProviderStateMixin {
  late final AnimationController _spinCtrl;
  late final AnimationController _snowCtrl;
  late final AnimationController _fadeInCtrl;
  late final List<_SplashFlake> _flakes;

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    )..repeat();

    _snowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();

    _fadeInCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    )..forward();

    final rng = Random(2512);
    _flakes = List.generate(
      24,
      (i) => _SplashFlake(
        xFraction: rng.nextDouble(),
        yOffset: rng.nextDouble(),
        speed: 0.35 + rng.nextDouble() * 0.65,
        radius: 1.0 + rng.nextDouble() * 1.8,
        alpha: 0.16 + rng.nextDouble() * 0.28,
        driftPhase: rng.nextDouble() * pi * 2,
      ),
    );
  }

  @override
  void dispose() {
    _spinCtrl.dispose();
    _snowCtrl.dispose();
    _fadeInCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A0A0C),
      body: ValueListenableBuilder<bool>(
        valueListenable: SeasonalThemeService().christmasActiveNotifier,
        builder: (_, isChristmas, __) {
          return Stack(
            children: [
              if (isChristmas)
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _snowCtrl,
                      builder: (_, __) => CustomPaint(
                        painter: _SplashSnowPainter(
                          progress: _snowCtrl.value,
                          flakes: _flakes,
                        ),
                      ),
                    ),
                  ),
                ),

              Center(
                child: FadeTransition(
                  opacity: CurvedAnimation(parent: _fadeInCtrl, curve: Curves.easeOut),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isChristmas) ...[
                        SizedBox(
                          width: 196,
                          height: 196,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              RotationTransition(
                                turns: _spinCtrl,
                                child: Image.asset(
                                  'assets/christmas/christmas_loading_wreath.png',
                                  width: 196,
                                  height: 196,
                                  fit: BoxFit.contain,
                                ),
                              ),
                              // Stationary centered golden Seeder mark on vinyl label
                              Container(
                                width: 44,
                                height: 44,
                                decoration: const BoxDecoration(
                                  color: Color(0xFF141316),
                                  shape: BoxShape.circle,
                                ),
                                padding: const EdgeInsets.all(9),
                                child: Image.asset(
                                  'assets/branding/seeder_mark.png',
                                  fit: BoxFit.contain,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                      ] else ...[
                        Image.asset(
                          'assets/branding/seeder_mark.png',
                          width: 58,
                          height: 58,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(height: 18),
                      ],

                      const Text(
                        'Seeder',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: 88,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: LinearProgressIndicator(
                            minHeight: 2.5,
                            backgroundColor: Colors.white.withValues(alpha: 0.10),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Color(0xFFFBBF24),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SplashFlake {
  final double xFraction;
  final double yOffset;
  final double speed;
  final double radius;
  final double alpha;
  final double driftPhase;

  const _SplashFlake({
    required this.xFraction,
    required this.yOffset,
    required this.speed,
    required this.radius,
    required this.alpha,
    required this.driftPhase,
  });
}

class _SplashSnowPainter extends CustomPainter {
  final double progress;
  final List<_SplashFlake> flakes;

  const _SplashSnowPainter({
    required this.progress,
    required this.flakes,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    for (final f in flakes) {
      final yNorm = (f.yOffset + progress * f.speed) % 1.0;
      final drift = sin(progress * pi * 2 + f.driftPhase) * 10.0;
      final x = f.xFraction * size.width + drift;
      final y = yNorm * size.height;
      paint.color = Colors.white.withValues(alpha: f.alpha);
      canvas.drawCircle(Offset(x, y), f.radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SplashSnowPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
