import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/app_theme.dart';

/// Tracks which songs have already displayed the one-time first-like celebration
/// so unliking and re-liking the same track never repeats distracting animations.
class LikeCelebrationTracker {
  LikeCelebrationTracker._();
  static const String _prefsKey = 'seeder_like_celebrated_ids_v1';
  static final Set<String> _celebratedIds = <String>{};
  static bool _loaded = false;

  static Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_prefsKey);
      if (list != null) {
        _celebratedIds.addAll(list);
      }
    } catch (_) {}
  }

  static Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Cap persisted set to latest 600 track IDs to keep prefs light
      final items = _celebratedIds.length > 600
          ? _celebratedIds.skip(_celebratedIds.length - 600).toList()
          : _celebratedIds.toList();
      await prefs.setStringList(_prefsKey, items);
    } catch (_) {}
  }

  /// Returns true ONLY the very first time [trackId] is liked cleanly from an unliked state.
  static bool consumeFirstLike(String trackId, {required bool wasLikedBefore}) {
    if (trackId.isEmpty) return false;
    if (wasLikedBefore) {
      // Unliking or toggling an already-liked track disables future animation for it
      if (_celebratedIds.add(trackId)) {
        _persist();
      }
      return false;
    }
    if (_celebratedIds.contains(trackId)) {
      return false;
    }
    _celebratedIds.add(trackId);
    _persist();
    return true;
  }
}

/// Restrained jewel-like heart button shared by both Full-Screen Player (Big mode)
/// and MiniPlayer (Normal mode). Plays a clean spring + micro-sparkle burst ONLY
/// on a track's very first like; never triggers on unlike or re-like.
class AnimatedLikeHeartButton extends StatefulWidget {
  final String trackId;
  final bool isLiked;
  final Future<void> Function() onToggle;
  final double size;
  final Color unlikedColor;
  final Color likedColor;
  final EdgeInsetsGeometry padding;
  final bool compactConstraints;

  const AnimatedLikeHeartButton({
    super.key,
    required this.trackId,
    required this.isLiked,
    required this.onToggle,
    this.size = 26,
    this.unlikedColor = AppTheme.textSecondary,
    this.likedColor = const Color(0xFFEF4444),
    this.padding = const EdgeInsets.all(8),
    this.compactConstraints = false,
  });

  @override
  State<AnimatedLikeHeartButton> createState() => _AnimatedLikeHeartButtonState();
}

class _AnimatedLikeHeartButtonState extends State<AnimatedLikeHeartButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _burstCtrl;

  @override
  void initState() {
    super.initState();
    LikeCelebrationTracker.ensureLoaded();
    _burstCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
  }

  @override
  void dispose() {
    _burstCtrl.dispose();
    super.dispose();
  }

  void _handleTap() {
    final shouldCelebrate = LikeCelebrationTracker.consumeFirstLike(
      widget.trackId,
      wasLikedBefore: widget.isLiked,
    );
    HapticFeedback.lightImpact();
    if (shouldCelebrate) {
      _burstCtrl.forward(from: 0.0);
    }
    widget.onToggle();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _handleTap,
      child: Padding(
        padding: widget.compactConstraints ? EdgeInsets.zero : widget.padding,
        child: SizedBox(
          width: widget.size + (widget.compactConstraints ? 6 : 8),
          height: widget.size + (widget.compactConstraints ? 6 : 8),
          child: AnimatedBuilder(
            animation: _burstCtrl,
            builder: (context, _) {
              final t = _burstCtrl.value;
              double scale = 1.0;
              if (_burstCtrl.isAnimating && t > 0) {
                if (t < 0.30) {
                  scale = 1.0 + 0.34 * Curves.easeOut.transform(t / 0.30);
                } else if (t < 0.62) {
                  scale = 1.34 - 0.40 * Curves.easeInOut.transform((t - 0.30) / 0.32);
                } else {
                  scale = 0.94 + 0.06 * Curves.easeOut.transform((t - 0.62) / 0.38);
                }
              }

              return Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  if (_burstCtrl.isAnimating && t > 0.01)
                    IgnorePointer(
                      child: CustomPaint(
                        size: Size.square(widget.size + 28),
                        painter: _HeartSparkleBurstPainter(
                          progress: t,
                          heartColor: widget.likedColor,
                          sparkColor: AppTheme.accentLight,
                        ),
                      ),
                    ),
                  Transform.scale(
                    scale: scale,
                    child: Icon(
                      widget.isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                      size: widget.size,
                      color: widget.isLiked ? widget.likedColor : widget.unlikedColor,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _HeartSparkleBurstPainter extends CustomPainter {
  final double progress;
  final Color heartColor;
  final Color sparkColor;

  _HeartSparkleBurstPainter({
    required this.progress,
    required this.heartColor,
    required this.sparkColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final maxR = size.width * 0.5;
    final easeOut = Curves.easeOutCubic.transform(progress);
    final alpha = (1.0 - Curves.easeIn.transform(progress)).clamp(0.0, 1.0);

    // Delicate expanding aura ring
    if (progress < 0.72) {
      final ringP = (progress / 0.72).clamp(0.0, 1.0);
      final ringR = maxR * (0.28 + 0.56 * Curves.easeOut.transform(ringP));
      canvas.drawCircle(
        center,
        ringR,
        Paint()
          ..color = heartColor.withValues(alpha: (1.0 - ringP) * 0.48)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8 * (1.0 - ringP * 0.7),
      );
    }

    // 6 clean symmetrical radial micro-sparkles
    const count = 6;
    for (int i = 0; i < count; i++) {
      final angle = -math.pi / 2 + (i * (2 * math.pi / count)) + 0.12;
      final dist = maxR * (0.34 + 0.62 * easeOut);
      final px = center.dx + math.cos(angle) * dist;
      final py = center.dy + math.sin(angle) * dist;
      final dotR = (i.isEven ? 2.1 : 1.5) * (1.0 - progress * 0.55);
      final col = i.isEven ? heartColor : sparkColor;
      canvas.drawCircle(
        Offset(px, py),
        dotR,
        Paint()..color = col.withValues(alpha: alpha * 0.90),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HeartSparkleBurstPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
