import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Shared touch-physics bridge so pointer drags on the bottom island switcher
/// push accumulated snow bins into a rolling round snowball.
class SnowTouchController {
  _SnowSimulation? _sim;

  void _attach(_SnowSimulation sim) => _sim = sim;
  void _detach(_SnowSimulation sim) {
    if (_sim == sim) _sim = null;
  }

  void handleDrag(double localX, double deltaDx, double islandWidth) {
    _sim?.applyTouchDrag(localX, deltaDx, islandWidth);
  }

  void handleDragEnd(double velocityX) {
    _sim?.releaseDrag(velocityX);
  }
}

/// Responsive full-screen Christmas snowfall that accumulates along the top rim
/// of the bottom island switcher ([islandKey]), melts/drips icy droplets, and
/// responds to horizontal touch dragging by sweeping snow into a round snowball.
class ChristmasSnowfallOverlay extends StatefulWidget {
  final GlobalKey islandKey;
  final SnowTouchController? touchController;

  const ChristmasSnowfallOverlay({
    super.key,
    required this.islandKey,
    this.touchController,
  });

  @override
  State<ChristmasSnowfallOverlay> createState() => _ChristmasSnowfallOverlayState();
}

class _ChristmasSnowfallOverlayState extends State<ChristmasSnowfallOverlay>
    with SingleTickerProviderStateMixin {
  final GlobalKey _stackKey = GlobalKey();
  late final Ticker _ticker;
  final Random _rng = Random();
  final _SnowSimulation _sim = _SnowSimulation();

  Duration _lastElapsed = Duration.zero;
  Rect? _islandRect;
  Size _viewportSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _sim.seed(_rng);
    widget.touchController?._attach(_sim);
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didUpdateWidget(covariant ChristmasSnowfallOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.touchController != widget.touchController) {
      oldWidget.touchController?._detach(_sim);
      widget.touchController?._attach(_sim);
    }
  }

  @override
  void dispose() {
    widget.touchController?._detach(_sim);
    _ticker.dispose();
    super.dispose();
  }

  Rect? _measureIslandRect() {
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final islandBox = widget.islandKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null ||
        islandBox == null ||
        !stackBox.attached ||
        !islandBox.attached ||
        !islandBox.hasSize) {
      return null;
    }
    final topLeft = stackBox.globalToLocal(islandBox.localToGlobal(Offset.zero));
    return topLeft & islandBox.size;
  }

  void _onTick(Duration elapsed) {
    final rawDt = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;
    final dt = rawDt.clamp(0.004, 0.05);

    _islandRect = _measureIslandRect();
    _sim.step(dt, _viewportSize, _islandRect, _rng);
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: LayoutBuilder(
        key: _stackKey,
        builder: (context, constraints) {
          _viewportSize = constraints.biggest;
          return CustomPaint(
            size: _viewportSize,
            painter: _SnowPainter(
              sim: _sim,
              repaint: _sim,
              islandRectProvider: () => _islandRect,
            ),
          );
        },
      ),
    );
  }
}

class _Snowflake {
  double x;
  double y;
  double radius;
  double speed;
  double swayAmp;
  double swayFreq;
  double phase;
  double opacity;

  _Snowflake({
    required this.x,
    required this.y,
    required this.radius,
    required this.speed,
    required this.swayAmp,
    required this.swayFreq,
    required this.phase,
    required this.opacity,
  });
}

class _SnowDrip {
  double xRatio;
  double growth;
  double dropY;
  double fallSpeed;
  bool falling;
  double radius;
  double opacity;

  _SnowDrip({
    required this.xRatio,
    required this.growth,
    required this.dropY,
    required this.fallSpeed,
    required this.falling,
    required this.radius,
    required this.opacity,
  });
}

class _LandingSpark {
  double x;
  double y;
  double life;
  double radius;

  _LandingSpark(this.x, this.y, this.radius) : life = 1.0;
}

class _RolledSnowball {
  double xRatio = 0.5; // 0..1 across snow span
  double mass = 0.0; // grows as snow is gathered via touch drag
  double radius = 0.0;
  double rollAngle = 0.0;
  double coastVelocity = 0.0; // normalized ratio/sec after finger release
  double idleTimer = 0.0;
}

class _SnowSimulation extends ChangeNotifier {
  static const int _flakeCount = 46;
  static const int _snowBins = 28;
  static const int _dripCount = 7;

  final List<_Snowflake> flakes = [];
  final List<_SnowDrip> drips = [];
  final List<_LandingSpark> sparks = [];
  final List<double> snowHeights = List<double>.filled(_snowBins, 4.2);
  final _RolledSnowball snowball = _RolledSnowball();
  double time = 0;

  void seed(Random rng) {
    flakes.clear();
    for (var i = 0; i < _flakeCount; i++) {
      flakes.add(
        _Snowflake(
          x: rng.nextDouble(),
          y: rng.nextDouble(),
          radius: 1.1 + rng.nextDouble() * 1.9,
          speed: 0.055 + rng.nextDouble() * 0.085,
          swayAmp: 6.0 + rng.nextDouble() * 12.0,
          swayFreq: 0.9 + rng.nextDouble() * 1.5,
          phase: rng.nextDouble() * pi * 2,
          opacity: 0.38 + rng.nextDouble() * 0.50,
        ),
      );
    }

    drips.clear();
    for (var i = 0; i < _dripCount; i++) {
      drips.add(
        _SnowDrip(
          xRatio: 0.08 + rng.nextDouble() * 0.84,
          growth: rng.nextDouble(),
          dropY: 0,
          fallSpeed: 38.0 + rng.nextDouble() * 34.0,
          falling: false,
          radius: 1.6 + rng.nextDouble() * 1.3,
          opacity: 0.55 + rng.nextDouble() * 0.35,
        ),
      );
    }

    for (var i = 0; i < _snowBins; i++) {
      final edgeFactor = sin((i / (_snowBins - 1)) * pi);
      snowHeights[i] = 3.2 + edgeFactor * 4.0;
    }
  }

  /// Called live when the user touches / drags left or right on the bottom island switcher.
  /// Sweeps snow from adjacent bins into a rolling round snowball whose size reflects gathered snow.
  void applyTouchDrag(double localX, double deltaDx, double islandWidth) {
    if (islandWidth <= 40 || deltaDx.abs() < 0.25) return;
    final spanW = max(20.0, islandWidth - 36.0);
    final relX = ((localX - 18.0) / spanW).clamp(0.02, 0.98);
    final aheadOffset = deltaDx < 0 ? -0.025 : 0.025;
    final targetRatio = (relX + aheadOffset).clamp(0.04, 0.96);

    final centerBin = (relX * (_snowBins - 1)).round().clamp(0, _snowBins - 1);
    double collected = 0.0;
    for (var offset = -2; offset <= 2; offset++) {
      final b = (centerBin + offset).clamp(0, _snowBins - 1);
      final takeFrac = offset == 0 ? 0.55 : (offset.abs() == 1 ? 0.35 : 0.18);
      if (snowHeights[b] > 0.7) {
        final scoop = (snowHeights[b] - 0.7) * takeFrac * (deltaDx.abs() / 14.0).clamp(0.2, 1.0);
        snowHeights[b] = max(0.6, snowHeights[b] - scoop);
        collected += scoop;
      }
    }

    snowball.mass = (snowball.mass + collected * 1.15 + deltaDx.abs() * 0.04).clamp(1.2, 34.0);
    snowball.radius = (4.2 + sqrt(snowball.mass) * 2.15).clamp(4.2, 16.5);
    snowball.xRatio = targetRatio;
    snowball.rollAngle += deltaDx / max(4.5, snowball.radius);
    snowball.coastVelocity = (deltaDx / spanW) * 14.0;
    snowball.idleTimer = 0.0;
    notifyListeners();
  }

  void releaseDrag(double velocityX) {
    if (velocityX.abs() > 20) {
      snowball.coastVelocity = (velocityX / 900.0).clamp(-1.4, 1.4);
    }
  }

  void step(double dt, Size size, Rect? island, Random rng) {
    if (size.isEmpty) return;
    time += dt;

    // Snow gently refills slightly over time up to equilibrium crest
    for (var i = 0; i < _snowBins; i++) {
      final minBase = 2.6 + sin((i / (_snowBins - 1)) * pi) * 2.4;
      if (snowHeights[i] > minBase + 1.5) {
        snowHeights[i] = max(minBase, snowHeights[i] - dt * 0.10);
      } else if (snowHeights[i] < minBase) {
        // Slowly regenerate so user can keep playing with the snow
        snowHeights[i] = min(minBase, snowHeights[i] + dt * 0.12);
      }
    }

    // Roll & gradually melt idle rolled snowball back into the bank
    if (snowball.mass > 0.1) {
      snowball.idleTimer += dt;
      if (snowball.coastVelocity.abs() > 0.005) {
        snowball.xRatio += snowball.coastVelocity * dt;
        snowball.rollAngle += snowball.coastVelocity * 8.0 * dt;
        if (snowball.xRatio <= 0.04) {
          snowball.xRatio = 0.04;
          snowball.coastVelocity = -snowball.coastVelocity * 0.35;
        } else if (snowball.xRatio >= 0.96) {
          snowball.xRatio = 0.96;
          snowball.coastVelocity = -snowball.coastVelocity * 0.35;
        }
        snowball.coastVelocity *= pow(0.06, dt).toDouble();
      }
      if (snowball.idleTimer > 4.5) {
        final melt = dt * 1.4;
        snowball.mass = max(0.0, snowball.mass - melt);
        snowball.radius = snowball.mass > 0.15
            ? (4.0 + sqrt(snowball.mass) * 2.15).clamp(2.0, 16.5)
            : 0.0;
        // Return melted mass subtly to nearby bin
        final bin = (snowball.xRatio * (_snowBins - 1)).round().clamp(1, _snowBins - 2);
        snowHeights[bin] = min(10.5, snowHeights[bin] + melt * 0.35);
      }
    }

    // Advance snowflakes & check collision with bottom island switcher
    for (final f in flakes) {
      f.y += f.speed * dt;
      final px = f.x * size.width + sin(time * f.swayFreq + f.phase) * f.swayAmp;
      final py = f.y * size.height;

      var landed = false;
      if (island != null &&
          island.width > 40 &&
          px >= island.left + 12 &&
          px <= island.right - 12 &&
          py >= island.top - 2 &&
          py <= island.top + 14) {
        final binF = ((px - island.left) / island.width) * (_snowBins - 1);
        final bin = binF.round().clamp(1, _snowBins - 2);
        snowHeights[bin] = min(11.0, snowHeights[bin] + 1.5);
        snowHeights[bin - 1] = min(10.5, snowHeights[bin - 1] + 0.75);
        snowHeights[bin + 1] = min(10.5, snowHeights[bin + 1] + 0.75);
        if (sparks.length < 18) {
          sparks.add(_LandingSpark(px, island.top + 1, f.radius * 0.9));
        }
        landed = true;
      }

      if (landed || f.y > 1.03) {
        f.y = -0.02 - rng.nextDouble() * 0.08;
        f.x = rng.nextDouble();
      }
    }

    // Update snow-melt droplets hanging/dripping from the island switcher
    for (final d in drips) {
      if (!d.falling) {
        d.growth += dt * (0.28 + rng.nextDouble() * 0.14);
        if (d.growth >= 1.0) {
          d.falling = true;
          d.dropY = 0;
        }
      } else {
        d.dropY += d.fallSpeed * dt;
        d.fallSpeed += 95.0 * dt;
        if (d.dropY > 36.0) {
          d.falling = false;
          d.growth = 0;
          d.dropY = 0;
          d.fallSpeed = 36.0 + rng.nextDouble() * 28.0;
          d.xRatio = 0.08 + rng.nextDouble() * 0.84;
        }
      }
    }

    for (var i = sparks.length - 1; i >= 0; i--) {
      sparks[i].life -= dt * 2.2;
      if (sparks[i].life <= 0) sparks.removeAt(i);
    }

    notifyListeners();
  }
}

class _SnowPainter extends CustomPainter {
  final _SnowSimulation sim;
  final Rect? Function() islandRectProvider;

  _SnowPainter({
    required this.sim,
    required Listenable repaint,
    required this.islandRectProvider,
  }) : super(repaint: repaint);

  @override
  void paint(Canvas canvas, Size size) {
    final island = islandRectProvider();

    // 1. Falling small snowflakes
    final flakePaint = Paint()..style = PaintingStyle.fill;
    for (final f in sim.flakes) {
      final px = f.x * size.width + sin(sim.time * f.swayFreq + f.phase) * f.swayAmp;
      final py = f.y * size.height;
      flakePaint.color = Colors.white.withValues(alpha: f.opacity);
      canvas.drawCircle(Offset(px, py), f.radius, flakePaint);
      if (f.radius > 2.0) {
        flakePaint.color = const Color(0xFFE0F2FE).withValues(alpha: f.opacity * 0.28);
        canvas.drawCircle(Offset(px, py), f.radius * 1.9, flakePaint);
      }
    }

    if (island == null || island.width < 60) return;

    // 2. Responsive accumulated snowbank along curved top rim of island switcher
    final startX = island.left + 18;
    final endX = island.right - 18;
    final spanW = endX - startX;
    if (spanW <= 20) return;

    final path = Path();
    final stepX = spanW / (_SnowSimulation._snowBins - 1);
    final baseRimY = island.top + 1.2;

    path.moveTo(startX, baseRimY + 1.5);
    for (var i = 0; i < _SnowSimulation._snowBins; i++) {
      final x = startX + i * stepX;
      final rimWave = sin(i * 1.35 + sim.time * 0.4) * 1.1;
      final y = baseRimY + 1.8 + rimWave.abs();
      if (i == 0) {
        path.lineTo(x, y);
      } else {
        final prevX = startX + (i - 1) * stepX;
        final midX = (prevX + x) * 0.5;
        path.quadraticBezierTo(prevX, y, midX, y);
      }
    }
    path.lineTo(endX, baseRimY + 1.5);

    for (var i = _SnowSimulation._snowBins - 1; i >= 0; i--) {
      final x = startX + i * stepX;
      final taper = sin((i / (_SnowSimulation._snowBins - 1)) * pi);
      final h = sim.snowHeights[i] * (0.45 + 0.55 * taper);
      final y = baseRimY - h;
      if (i == _SnowSimulation._snowBins - 1) {
        path.lineTo(x, baseRimY);
      } else {
        final nextX = startX + (i + 1) * stepX;
        final nextTaper = sin(((i + 1) / (_SnowSimulation._snowBins - 1)) * pi);
        final nextY = baseRimY - sim.snowHeights[i + 1] * (0.45 + 0.55 * nextTaper);
        path.quadraticBezierTo(
          (x + nextX) * 0.5,
          (y + nextY) * 0.5,
          x,
          y,
        );
      }
    }
    path.close();

    canvas.drawPath(
      path.shift(const Offset(0, 1.5)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );

    final snowRect = Rect.fromLTWH(startX, baseRimY - 14, spanW, 20);
    canvas.drawPath(
      path,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFFFFFFFF),
            Color(0xFFE0F2FE),
            Color(0xFFBAE6FD),
          ],
        ).createShader(snowRect),
    );

    // 3. Touch-rolled 3D round snowball resting/rolling along top snowbank
    final ball = sim.snowball;
    if (ball.radius > 1.8) {
      final bx = startX + ball.xRatio * spanW;
      final by = baseRimY - ball.radius * 0.78;
      final center = Offset(bx, by);

      canvas.drawCircle(
        center.translate(0, 2.0),
        ball.radius,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      );

      final ballRect = Rect.fromCircle(center: center, radius: ball.radius);
      canvas.drawCircle(
        center,
        ball.radius,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.35, -0.35),
            radius: 0.95,
            colors: [
              Color(0xFFFFFFFF),
              Color(0xFFE0F2FE),
              Color(0xFF93C5FD),
            ],
            stops: [0.0, 0.62, 1.0],
          ).createShader(ballRect),
      );

      // Rotating surface snow specks so the ball visibly rolls when dragged left/right
      final speckPaint = Paint()..color = const Color(0xFFDBEAFE).withValues(alpha: 0.7);
      for (var k = 0; k < 3; k++) {
        final a = ball.rollAngle + k * (2 * pi / 3);
        final dist = ball.radius * 0.45;
        canvas.drawCircle(
          center.translate(cos(a) * dist, sin(a) * dist * 0.7),
          (ball.radius * 0.14).clamp(0.8, 2.2),
          speckPaint,
        );
      }
    }

    // 4. Landing sparkles
    for (final s in sim.sparks) {
      flakePaint.color = Colors.white.withValues(alpha: s.life * 0.85);
      canvas.drawCircle(Offset(s.x, s.y), s.radius * (1.4 - s.life * 0.4), flakePaint);
    }

    // 5. Dripping snow-melt droplets
    for (final d in sim.drips) {
      final dx = startX + d.xRatio * spanW;
      final attachY = baseRimY + 2.0;

      if (!d.falling) {
        final len = 2.0 + d.growth * 9.0;
        final dropPath = Path()
          ..moveTo(dx - 2.0, attachY)
          ..quadraticBezierTo(dx, attachY + len, dx, attachY + len)
          ..quadraticBezierTo(dx + 2.0, attachY + len * 0.4, dx + 2.0, attachY)
          ..close();
        canvas.drawPath(
          dropPath,
          Paint()..color = const Color(0xFFE0F2FE).withValues(alpha: d.opacity * 0.78),
        );
        canvas.drawCircle(
          Offset(dx, attachY + len),
          d.radius * (0.4 + 0.6 * d.growth),
          Paint()..color = Colors.white.withValues(alpha: d.opacity * 0.9),
        );
      } else {
        final fallY = attachY + 9.0 + d.dropY;
        final fade = (1.0 - (d.dropY / 36.0)).clamp(0.0, 1.0);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(dx, fallY),
            width: d.radius * 1.4,
            height: d.radius * 2.4,
          ),
          Paint()..color = const Color(0xFFBAE6FD).withValues(alpha: d.opacity * fade * 0.88),
        );
        canvas.drawCircle(
          Offset(dx - 0.3, fallY - 0.4),
          d.radius * 0.45,
          Paint()..color = Colors.white.withValues(alpha: fade * 0.85),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter oldDelegate) => true;
}

/// Full-screen overlay tracking [switcherKey] (the top Music | Podcasts capsule):
/// 1) Sleigh lands & Santa stays in vehicle for 5 seconds
/// 2) Santa exits vehicle (leaving empty sleigh) and sits on top of Music|Podcasts for 10 seconds
/// 3) Santa hops back in & flies upward completely off the top edge of the screen
/// 4) Waits off-screen for 30-50 seconds, then swoops back down to repeat
class SantaSleighStageOverlay extends StatefulWidget {
  final GlobalKey switcherKey;
  final bool active;

  const SantaSleighStageOverlay({
    super.key,
    required this.switcherKey,
    required this.active,
  });

  @override
  State<SantaSleighStageOverlay> createState() => _SantaSleighStageOverlayState();
}

enum _SantaPhase {
  entering, // 1.4s glide from top sky onto Music | Podcasts switcher
  stayingInSleigh, // 5.0s parked on switcher
  exitingToSit, // 0.6s hop out onto switcher top
  sittingOnSwitcher, // 10.0s sitting happily on Music | Podcasts capsule
  boardingSleigh, // 0.6s hop back into empty sleigh
  flyingOutTop, // 2.6s climb & exit above top of screen
  away, // 30-50s off-screen before returning
}

class _SantaSleighStageOverlayState extends State<SantaSleighStageOverlay>
    with SingleTickerProviderStateMixin {
  final GlobalKey _overlayKey = GlobalKey();
  final Random _rng = Random();
  late final Ticker _ticker;

  Duration _lastElapsed = Duration.zero;
  _SantaPhase _phase = _SantaPhase.stayingInSleigh;
  double _phaseElapsed = 0.0;
  double _totalTime = 0.0;
  double _awayDuration = 38.0; // randomized 30..50s each cycle
  Rect? _switcherRect;
  Size _stageSize = Size.zero;

  static const double _enterDur = 1.4;
  static const double _stayDur = 5.0;
  static const double _hopDur = 0.6;
  static const double _sitDur = 10.0;
  static const double _flyOutDur = 2.6;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    if (widget.active) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(covariant SantaSleighStageOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_ticker.isActive) {
      _phase = _SantaPhase.stayingInSleigh;
      _phaseElapsed = 0.0;
      _lastElapsed = Duration.zero;
      _ticker.start();
    } else if (!widget.active && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  Rect? _measureSwitcher() {
    final stageBox = _overlayKey.currentContext?.findRenderObject() as RenderBox?;
    final swBox = widget.switcherKey.currentContext?.findRenderObject() as RenderBox?;
    if (stageBox == null ||
        swBox == null ||
        !stageBox.attached ||
        !swBox.attached ||
        !swBox.hasSize) {
      return null;
    }
    final topLeft = stageBox.globalToLocal(swBox.localToGlobal(Offset.zero));
    return topLeft & swBox.size;
  }

  void _onTick(Duration elapsed) {
    final rawDt = _lastElapsed == Duration.zero
        ? 0.016
        : (elapsed - _lastElapsed).inMicroseconds / 1000000.0;
    _lastElapsed = elapsed;
    final dt = rawDt.clamp(0.004, 0.06);

    _totalTime += dt;
    _phaseElapsed += dt;

    switch (_phase) {
      case _SantaPhase.entering:
        if (_phaseElapsed >= _enterDur) {
          _phase = _SantaPhase.stayingInSleigh;
          _phaseElapsed = 0.0;
        }
        break;
      case _SantaPhase.stayingInSleigh:
        if (_phaseElapsed >= _stayDur) {
          _phase = _SantaPhase.exitingToSit;
          _phaseElapsed = 0.0;
        }
        break;
      case _SantaPhase.exitingToSit:
        if (_phaseElapsed >= _hopDur) {
          _phase = _SantaPhase.sittingOnSwitcher;
          _phaseElapsed = 0.0;
        }
        break;
      case _SantaPhase.sittingOnSwitcher:
        if (_phaseElapsed >= _sitDur) {
          _phase = _SantaPhase.boardingSleigh;
          _phaseElapsed = 0.0;
        }
        break;
      case _SantaPhase.boardingSleigh:
        if (_phaseElapsed >= _hopDur) {
          _phase = _SantaPhase.flyingOutTop;
          _phaseElapsed = 0.0;
        }
        break;
      case _SantaPhase.flyingOutTop:
        if (_phaseElapsed >= _flyOutDur) {
          _awayDuration = 30.0 + _rng.nextDouble() * 20.0; // 30-50 sec
          _phase = _SantaPhase.away;
          _phaseElapsed = 0.0;
        }
        break;
      case _SantaPhase.away:
        if (_phaseElapsed >= _awayDuration) {
          _phase = _SantaPhase.entering;
          _phaseElapsed = 0.0;
        }
        break;
    }

    _switcherRect = _measureSwitcher();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return const SizedBox.shrink();

    return IgnorePointer(
      child: LayoutBuilder(
        key: _overlayKey,
        builder: (context, constraints) {
          _stageSize = constraints.biggest;
          final rect = _switcherRect;
          if (rect == null ||
              _phase == _SantaPhase.away ||
              rect.top < -40 ||
              rect.top > _stageSize.height) {
            return const SizedBox.shrink();
          }

          final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;
          final sleighW = (_stageSize.width * (isLandscape ? 0.14 : 0.25)).clamp(76.0, 108.0);
          final sleighH = sleighW * (196.0 / 480.0);
          final emptySleighH = sleighW * (176.0 / 480.0);

          // Sleigh parks neatly centered-right on top of the Music | Podcasts capsule
          final parkedX = (rect.left + rect.width * 0.44)
              .clamp(
                8.0,
                max(8.0, _stageSize.width - sleighW - 8.0),
              )
              .toDouble();
          final parkedY = rect.top - sleighH + 5.0;

          // Sitting Santa perches neatly on the left top rim of Music | Podcasts capsule
          final santaH = (sleighH * 0.94).clamp(28.0, 38.0);
          final santaW = santaH * (240.0 / 383.0);
          final sitX = rect.left + rect.width * 0.18;
          final sitY = rect.top - santaH * 0.78;
          final seatX = parkedX + sleighW * 0.22;
          final seatY = parkedY + sleighH * 0.08;

          if (_phase == _SantaPhase.exitingToSit ||
              _phase == _SantaPhase.sittingOnSwitcher ||
              _phase == _SantaPhase.boardingSleigh) {
            final emptyY = rect.top - emptySleighH + 5.0 + sin(_totalTime * 2.4) * 1.2;
            late final double curSantaX;
            late final double curSantaY;
            late final double santaScale;

            if (_phase == _SantaPhase.exitingToSit) {
              final p = Curves.easeOutCubic.transform((_phaseElapsed / _hopDur).clamp(0.0, 1.0));
              curSantaX = seatX + (sitX - seatX) * p;
              curSantaY = seatY + (sitY - seatY) * p - sin(p * pi) * 14.0;
              santaScale = 0.85 + 0.15 * p;
            } else if (_phase == _SantaPhase.boardingSleigh) {
              final p = Curves.easeInOutCubic.transform((_phaseElapsed / _hopDur).clamp(0.0, 1.0));
              curSantaX = sitX + (seatX - sitX) * p;
              curSantaY = sitY + (seatY - sitY) * p - sin(p * pi) * 16.0;
              santaScale = 1.0 - 0.15 * p;
            } else {
              // 10s casually sitting on top of the Music | Podcasts switcher
              curSantaX = sitX;
              curSantaY = sitY + sin(_totalTime * 3.8) * 1.2;
              santaScale = 1.0;
            }

            return Stack(
              clipBehavior: Clip.none,
              children: [
                // Parked empty sleigh + waiting reindeer
                Positioned(
                  left: parkedX,
                  top: emptyY,
                  child: Image.asset(
                    'assets/christmas/sleigh_empty.png',
                    width: sleighW,
                    height: emptySleighH,
                    fit: BoxFit.contain,
                  ),
                ),
                // Sitting Santa dangling boots & waving on Music | Podcasts capsule
                Positioned(
                  left: curSantaX,
                  top: curSantaY,
                  child: Transform.scale(
                    scale: santaScale,
                    child: Image.asset(
                      'assets/christmas/santa_sitting.png',
                      width: santaW,
                      height: santaH,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ],
            );
          }

          // Otherwise: Santa inside the sleigh (entering, 5s staying, or flying up off top of screen)
          late final double curX;
          late final double curY;
          late final double tilt;
          late final double scale;

          if (_phase == _SantaPhase.stayingInSleigh) {
            curX = parkedX;
            curY = parkedY + sin(_totalTime * 2.8) * 1.4;
            tilt = 0.0;
            scale = 1.0;
          } else if (_phase == _SantaPhase.flyingOutTop) {
            final p = Curves.easeInCubic.transform((_phaseElapsed / _flyOutDur).clamp(0.0, 1.0));
            final endX = _stageSize.width + 24.0;
            final endY = -sleighH - 50.0;
            curX = parkedX + (endX - parkedX) * (p * 0.88);
            curY = parkedY + (endY - parkedY) * pow(p, 1.08).toDouble();
            tilt = -0.32 * Curves.easeOut.transform((p * 1.8).clamp(0.0, 1.0));
            scale = 1.0 - p * 0.18;
          } else {
            // _SantaPhase.entering: swoop smoothly down from top sky back onto switcher
            final p = Curves.easeOutCubic.transform((_phaseElapsed / _enterDur).clamp(0.0, 1.0));
            final startX = max(-sleighW, parkedX - _stageSize.width * 0.45);
            final startY = -sleighH - 30.0;
            curX = startX + (parkedX - startX) * p;
            curY = startY + (parkedY - startY) * p;
            tilt = 0.20 * (1.0 - p);
            scale = 0.84 + 0.16 * p;
          }

          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: curX,
                top: curY,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.diagonal3Values(scale, scale, 1.0)..rotateZ(tilt),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (_phase == _SantaPhase.flyingOutTop || _phase == _SantaPhase.entering)
                        Positioned(
                          left: -14,
                          bottom: 4,
                          child: Container(
                            width: 24,
                            height: 10,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              gradient: LinearGradient(
                                colors: [
                                  Colors.transparent,
                                  const Color(0xFFFBBF24).withValues(alpha: 0.55),
                                ],
                              ),
                            ),
                          ),
                        ),
                      Image.asset(
                        'assets/christmas/santa_sleigh.png',
                        width: sleighW,
                        height: sleighH,
                        fit: BoxFit.contain,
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
